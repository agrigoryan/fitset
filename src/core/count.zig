const std = @import("std");
const model = @import("model.zig");
const Phase = @import("solver.zig").Phase;

pub const Cache = struct {
    generation: u64 = 0,
    min: u32 = 0,
    max: u32 = 0,
    // Count propagation and weighted-degree selection may initialize independently.
    unassigned_epoch: u32 = 0,
    unassigned: u32 = 0,
    unassigned_xor: u32 = 0,
    dirty_first: u32 = std.math.maxInt(u32),
    dirty_end: u32 = 0,
    dirty_count: u32 = 0,
};

pub const ScopeWord = struct {
    mixed: u64 = 0,
    dirty: u64 = 0,
};

/// Return whether this incidence can change a quota. Pure domains stay pure until undo.
pub inline fn markDirty(solver: anytype, task: u32, position: u32) bool {
    const index = task - solver.model.binaries.items.len * 2;
    const count = solver.model.counts.items[index];
    const entry = &solver.memory.count_cache[index];
    if (solver.selection.became_singleton and entry.unassigned_epoch == solver.selection.generation) {
        entry.unassigned -= 1;
        entry.unassigned_xor ^= count.scope[position];
        if (entry.unassigned == 1) {
            // The constraint just stopped contributing degree to its last candidate.
            @import("selection.zig").dropDegreeWeight(solver, entry.unassigned_xor, task - solver.model.binaries.items.len);
        }
    }
    if (solver.resume_phase == .count_apply and solver.active == task) return false;
    const cached = entry.*;
    if (cached.generation != solver.propagation.generation) return true;
    if (cached.min == cached.max) return false;
    const word = position / 64;
    const slot = &solver.memory.count_masks[count.cache_offset + word];
    const bit = model.mask(position);
    if (slot.mixed & bit == 0) return false;
    if (slot.dirty & bit == 0) {
        slot.dirty |= bit;
        entry.dirty_first = @min(entry.dirty_first, word);
        entry.dirty_end = @max(entry.dirty_end, word + 1);
        entry.dirty_count += 1;
    }
    return true;
}

fn resetCursor(solver: anytype) void {
    solver.count_index = 0;
    solver.count_mask_word = 0;
    solver.count_mask = 0;
    solver.count_position_ready = false;
    solver.word = 0;
    solver.count_inside = false;
    solver.count_outside = false;
}

pub inline fn begin(solver: anytype, index: usize) void {
    const entry = &solver.memory.count_cache[index];
    const cached = entry.*;
    const reuse = cached.generation == solver.propagation.generation;
    if (reuse) {
        if (cached.min == cached.max or cached.dirty_count == 0) return;
        const count = solver.model.counts.items[index];
        const slack = @min(count.hi - cached.min, cached.max - count.lo);
        // A dirty mixed variable can change either bound by at most one.
        // Keep its bit pending if even all changes cannot make a bound tight.
        if (cached.dirty_count < slack) return;
    }
    resetCursor(solver);
    if (reuse) {
        solver.count_mask_word = cached.dirty_first;
        solver.count_mask_end = cached.dirty_end;
    }
    entry.dirty_first = std.math.maxInt(u32);
    entry.dirty_end = 0;
    entry.dirty_count = 0;
    solver.count_min = if (reuse) cached.min else 0;
    solver.count_max = if (reuse) cached.max else 0;
    solver.selection.unassigned = 0;
    solver.selection.unassigned_xor = 0;
    solver.phase = if (reuse) .count_dirty else .count_scan;
}

const Membership = enum { inside, outside, mixed };

fn classify(solver: anytype, count: model.Count, variable_id: u32) ?Membership {
    if (solver.memory.cardinalities[variable_id] == 0) {
        solver.contradiction();
        return null;
    }
    const variable = solver.model.variables.items[variable_id];
    const bits = solver.memory.domains[variable.offset + solver.word];
    const members = count.members[solver.word];
    solver.count_inside = solver.count_inside or bits & members != 0;
    solver.count_outside = solver.count_outside or bits & ~members != 0;
    solver.word += 1;
    if (solver.word != variable.words and !(solver.count_inside and solver.count_outside)) return null;
    const class: Membership = if (!solver.count_inside) .outside else if (solver.count_outside) .mixed else .inside;
    solver.word = 0;
    solver.count_inside = false;
    solver.count_outside = false;
    return class;
}

fn nextPosition(solver: anytype, masks: []ScopeWord, comptime dirty: bool) enum { ready, loaded, done } {
    if (solver.count_position_ready) return .ready;
    if (solver.count_mask != 0) {
        solver.count_index = (solver.count_mask_word - 1) * 64 + @ctz(solver.count_mask);
        solver.count_mask &= solver.count_mask - 1;
        solver.count_position_ready = true;
        return .ready;
    }
    if (solver.count_mask_word == (if (dirty) solver.count_mask_end else masks.len)) return .done;
    const masks_word = &masks[solver.count_mask_word];
    if (dirty) {
        solver.count_mask = masks_word.dirty;
        masks_word.dirty = 0;
    } else {
        solver.count_mask = masks_word.mixed;
    }
    solver.count_mask_word += 1;
    return .loaded;
}

fn checkBounds(solver: anytype, count: model.Count, unseen: usize) bool {
    if (solver.count_min > count.hi or @as(usize, solver.count_max) + unseen < count.lo) {
        solver.contradiction();
        return false;
    }
    return true;
}

fn finishScan(solver: anytype, count: model.Count, index: usize) void {
    if (!checkBounds(solver, count, 0)) return;
    const entry = &solver.memory.count_cache[index];
    entry.generation = solver.propagation.generation;
    entry.min = solver.count_min;
    entry.max = solver.count_max;
    if (solver.phase == .count_scan and solver.options.variable_order == .dom_wdeg and
        solver.selection.generation != @import("selection.zig").disabled_generation)
    {
        entry.unassigned_epoch = solver.selection.generation;
        entry.unassigned = solver.selection.unassigned;
        entry.unassigned_xor = solver.selection.unassigned_xor;
    }
    // At the upper bound, remove optional members; at the lower bound, require them.
    if (solver.count_min != solver.count_max and
        (solver.count_min == count.hi or solver.count_max == count.lo))
    {
        solver.count_mode = if (solver.count_min == count.hi) 1 else 2;
        resetCursor(solver);
        solver.phase = .count_apply;
    } else {
        solver.phase = .next_task;
    }
}

/// Advances a quota scope scan or pruning operation by at most one domain word.
pub inline fn tick(solver: anytype, comptime phase: Phase) void {
    const index = solver.active - solver.model.binaries.items.len * 2;
    const count = solver.model.counts.items[index];
    const masks = solver.memory.count_masks[count.cache_offset..][0..count.cache_words];
    switch (phase) {
        .count_scan => {
            const position = solver.count_index;
            if (position == count.scope.len) {
                finishScan(solver, count, index);
                return;
            }
            if (position % 64 == 0 and solver.word == 0) masks[position / 64] = .{};
            const class = classify(solver, count, count.scope[position]) orelse return;
            switch (class) {
                .inside => {
                    solver.count_min += 1;
                    solver.count_max += 1;
                },
                .mixed => {
                    solver.count_max += 1;
                    masks[position / 64].mixed |= model.mask(@intCast(position));
                },
                .outside => {},
            }
            const variable_id = count.scope[position];
            if (solver.options.variable_order == .dom_wdeg and solver.memory.cardinalities[variable_id] > 1) {
                solver.selection.unassigned += 1;
                solver.selection.unassigned_xor ^= variable_id;
            }
            solver.count_index += 1;
            _ = checkBounds(solver, count, count.scope.len - solver.count_index);
        },
        .count_dirty => {
            switch (nextPosition(solver, masks, true)) {
                .done => finishScan(solver, count, index),
                .loaded => {},
                .ready => {
                    const position = solver.count_index;
                    const class = classify(solver, count, count.scope[position]) orelse return;
                    solver.count_position_ready = false;
                    switch (class) {
                        .inside => solver.count_min += 1,
                        .outside => solver.count_max -= 1,
                        .mixed => return,
                    }
                    masks[position / 64].mixed &= ~model.mask(@intCast(position));
                    _ = checkBounds(solver, count, 0);
                },
            }
        },
        .count_apply => {
            switch (nextPosition(solver, masks, false)) {
                .done => {
                    const exact = if (solver.count_mode == 1) solver.count_min else solver.count_max;
                    solver.memory.count_cache[index].min = exact;
                    solver.memory.count_cache[index].max = exact;
                    solver.phase = .next_task;
                },
                .loaded => {},
                .ready => {
                    const variable_id = count.scope[solver.count_index];
                    const variable = solver.model.variables.items[variable_id];
                    const word_index = variable.offset + solver.word;
                    const members = count.members[solver.word];
                    const keep = if (solver.count_mode == 1) ~members else members;
                    solver.word += 1;
                    if (solver.word == variable.words) {
                        solver.word = 0;
                        solver.count_position_ready = false;
                    }
                    if (keep == ~@as(u64, 0)) return;
                    const old = solver.memory.domains[word_index];
                    const bits = old & keep;
                    if (bits != old and solver.change(variable_id, word_index, old, bits)) {
                        solver.schedule(variable_id, .count_apply);
                    }
                },
            }
        },
        else => unreachable,
    }
}

/// Checks completed assignments independently of the propagator's cached bounds.
pub fn validate(solver: anytype) void {
    if (solver.cursor == solver.model.counts.items.len) {
        solver.state = .solved;
        return;
    }
    const count = solver.model.counts.items[solver.cursor];
    if (solver.count_index < count.scope.len) {
        const value = solver.memory.assignment[count.scope[solver.count_index]];
        if (model.has(count.members, value)) solver.count_min += 1;
        solver.count_index += 1;
    } else {
        if (solver.count_min < count.lo or solver.count_min > count.hi) {
            solver.state = .internal_error;
        }
        solver.cursor += 1;
        solver.count_index = 0;
        solver.count_min = 0;
    }
}
