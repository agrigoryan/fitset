//! Binary arc propagation. Cached supports are revalidated; AC-4 counters use epochs on undo.

const std = @import("std");
const model = @import("model.zig");
const enabled = @import("config").advanced_propagation;

pub const Policy = enum {
    ac3,
    cached,
    ac4,
};

const Arc = struct {
    offset: usize,
    snapshot_offset: usize,
    generation: u64 = 0,
};

pub const Storage = struct {
    arcs: []Arc,
    supports: []u32,
    snapshots: []u64,

    /// Preparation query; no allocation. Each directed arc gets its own mutable state.
    pub fn layout(layout_: anytype, compiled: *const model.Model, policy: Policy) !Storage {
        if (!enabled and policy != .ac3) return error.UnsupportedFeature;
        var values: usize = 0;
        var words: usize = 0;
        if (policy != .ac3) {
            for (compiled.binaries.items) |binary| {
                for ([_]u32{ binary.x, binary.y }) |variable_id| {
                    const variable = compiled.variables.items[variable_id];
                    const size = compiled.universes.items[variable.universe].size;
                    values = try std.math.add(usize, values, size);
                    words = try std.math.add(usize, words, variable.words);
                }
            }
        }
        return .{
            .arcs = try layout_.take(
                Arc,
                if (policy == .ac3) 0 else compiled.binaries.items.len * 2,
            ),
            .supports = try layout_.take(u32, values),
            .snapshots = try layout_.take(u64, if (policy == .ac4) words else 0),
        };
    }
};

const Ac4Binding = struct {
    arc: *Arc,
    source: *const model.Variable,
    target: *const model.Variable,
    size: u32,
    rows: []const u64,
    reverse: []const u64,
};

pub const State = struct {
    // Bound when entering an AC4 revision; no cached metadata on singleton or AC3 paths.
    ac4: Ac4Binding = undefined,
    ready: bool = false,
    trust_residues: bool = false,
    generation: u64 = 1,
    arc_index: usize = 0,
    value_offset: usize = 0,
    snapshot_offset: usize = 0,
    total: u32 = 0,
    removed: u64 = 0,
    removed_word: usize = 0,
    removed_value: usize = 0,
    reverse_word: usize = 0,
    support_bits: u64 = 0,
    support_word: usize = 0,
    inverse_values: u64 = 0,
    inverse_supported: u64 = 0,
    inverse_offset: usize = 0,
    inverse_rows: []const u64 = &.{},

    // Each statistic increments at most once per work tick and resets with
    // work. The u64 work budget proves the unchecked increments do not wrap.
    support_checks: u64 = 0,
    cache_hits: u64 = 0,
    counter_updates: u64 = 0,
    rebuilds: u64 = 0,
};

pub fn excludedBound(rows: model.Relation, task: usize) u32 {
    return if (task % 2 == 0) rows.forward_excluded else rows.reverse_excluded;
}

pub fn beginArc(solver: anytype, relation: u32) void {
    // A target too large to fit in any row's excluded set supports every value.
    const rows = solver.model.relations.items[relation];
    const cardinality = solver.memory.cardinalities[solver.y];
    if (cardinality > excludedBound(rows, solver.active)) return;
    solver.value = 0;
    solver.word = 0;
    if (cardinality > 1 and solver.x != solver.y) {
        const target = solver.model.variables.items[solver.y];
        const source = solver.model.variables.items[solver.x];
        const ac4 = enabled and solver.options.propagation == .ac4;
        if (target.words == 1 and solver.memory.cardinalities[solver.x] == 1 and
            (!ac4 or !solver.propagation.ready or
                solver.memory.propagation.arcs[solver.active].generation != solver.propagation.generation))
        {
            const witness = solver.memory.assignment[solver.x];
            if (witness != std.math.maxInt(u32)) {
                solver.value = witness;
                solver.phase = .arc_single_source;
                return;
            }
        }
        if (target.words == 1 and source.words == 1) {
            // Ordinary revision visits at least one support row per live source
            // value. For a cold AC4 arc, bypass a counter build only when the
            // inverse side clearly has fewer live rows (or the target is a pair).
            const use_inverse = cardinality == 2 or blk: {
                const source_card = solver.memory.cardinalities[solver.x];
                break :blk if (ac4)
                    cardinality <= source_card / 2 and (!solver.propagation.ready or
                        solver.memory.propagation.arcs[solver.active].generation != solver.propagation.generation)
                else
                    cardinality <= source_card;
            };
            if (use_inverse) {
                // A pair can only shrink to a singleton; undo invalidates
                // any counters before a target expands again.
                if (ac4 and cardinality == 2 and solver.propagation.ready) solver.memory.propagation.arcs[solver.active].generation = 0;
                solver.propagation.inverse_values = solver.memory.domains[target.offset];
                solver.propagation.inverse_supported = 0;
                solver.propagation.inverse_offset = source.offset;
                solver.propagation.inverse_rows = if (solver.active % 2 == 0) rows.reverse else rows.forward;
                solver.phase = .arc_inverse_union;
                return;
            }
        }
    }
    if (enabled and solver.options.propagation != .ac3 and !solver.propagation.ready) {
        // Bounds and singleton rows may solve the model without counter or residue metadata.
        if (cardinality == 1) beginSingleton(solver) else solver.phase = .init_propagation;
        return;
    }
    if (enabled and solver.options.propagation == .ac4) {
        const arc = &solver.memory.propagation.arcs[solver.active];
        const current = arc.generation == solver.propagation.generation;
        // A cold singleton arc needs no counters: its target cannot shrink again
        // without failing, and undo invalidates counters before the target grows.
        if (cardinality == 1 and !current) {
            beginSingleton(solver);
            return;
        }
        const source = &solver.model.variables.items[solver.x];
        const forward = solver.active % 2 == 0;
        solver.propagation.ac4 = .{
            .arc = arc,
            .source = source,
            .target = &solver.model.variables.items[solver.y],
            .size = solver.model.universes.items[source.universe].size,
            .rows = if (forward) rows.forward else rows.reverse,
            .reverse = if (forward) rows.reverse else rows.forward,
        };
        solver.phase = if (current) .ac4_diff else .ac4_snapshot;
    } else if (cardinality == 1) {
        beginSingleton(solver);
    } else {
        solver.propagation.trust_residues = enabled and solver.options.propagation == .cached and
            solver.memory.propagation.arcs[solver.active].generation == solver.propagation.generation;
        solver.phase = .arc_value;
    }
}

fn beginSingleton(solver: anytype) void {
    const witness = solver.memory.assignment[solver.y];
    if (witness == std.math.maxInt(u32)) {
        solver.phase = .arc_singleton_find;
    } else {
        solver.value = witness;
        solver.phase = .arc_singleton_prune;
    }
}

/// One bounded word examination or value deletion; empty domain words take one tick each.
pub inline fn tick(solver: anytype, comptime phase: @import("solver.zig").Phase) void {
    switch (phase) {
        .init_propagation => {
            const state = &solver.propagation;
            if (state.arc_index < solver.memory.propagation.arcs.len) {
                const binary = solver.model.binaries.items[state.arc_index / 2];
                const forward = state.arc_index % 2 == 0;
                const source = solver.model.variables.items[if (forward) binary.x else binary.y];
                const target = solver.model.variables.items[if (forward) binary.y else binary.x];
                solver.memory.propagation.arcs[state.arc_index] = .{
                    .offset = state.value_offset,
                    .snapshot_offset = state.snapshot_offset,
                };
                state.value_offset += solver.model.universes.items[source.universe].size;
                state.snapshot_offset += target.words;
                state.arc_index += 1;
            } else {
                state.ready = true;
                const binary = solver.model.binaries.items[solver.active / 2];
                beginArc(solver, binary.relation);
            }
        },
        .arc_singleton_find => {
            const target = solver.model.variables.items[solver.y];
            const bits = solver.memory.domains[target.offset + solver.word];
            if (bits == 0) {
                solver.word += 1;
            } else {
                solver.value = @intCast(solver.word * 64 + @ctz(bits));
                solver.memory.assignment[solver.y] = solver.value;
                solver.word = 0;
                solver.phase = .arc_singleton_prune;
            }
        },
        .arc_singleton_prune => {
            const source = solver.model.variables.items[solver.x];
            const word = solver.word;
            const word_index = source.offset + word;
            const old = solver.memory.domains[word_index];
            solver.word += 1;
            const next: @import("solver.zig").Phase = if (solver.word == source.words)
                .next_task
            else
                .arc_singleton_prune;
            if (old == 0) {
                solver.phase = next;
                return;
            }
            // With exactly one target value, its inverse row is the support mask.
            const binary = solver.model.binaries.items[solver.active / 2];
            const relation = solver.model.relations.items[binary.relation];
            const rows = if (solver.active % 2 == 0) relation.reverse else relation.forward;
            const bits = old & rows[@as(usize, solver.value) * source.words + word];
            if (bits == old) {
                solver.phase = next;
            } else if (solver.change(solver.x, word_index, old, bits)) {
                solver.schedule(solver.x, next);
            }
        },
        .arc_single_source => {
            const target = solver.model.variables.items[solver.y];
            const binary = solver.model.binaries.items[solver.active / 2];
            const relation = solver.model.relations.items[binary.relation];
            const rows = if (solver.active % 2 == 0) relation.forward else relation.reverse;
            const bits = solver.memory.domains[target.offset];
            solver.propagation.support_checks +%= 1;
            if (rows[solver.value] & bits != 0) {
                solver.phase = .next_task;
            } else {
                // The only target word was exhausted; the next tick deletes
                // the unsupported source value through the ordinary path.
                solver.word = 1;
                solver.phase = .arc_support;
            }
        },
        .arc_inverse_union => {
            const state = &solver.propagation;
            const offset = state.inverse_offset;
            const old = solver.memory.domains[offset];
            if (old == 0) {
                solver.phase = .next_task;
                return;
            }
            const pending = state.inverse_values;
            const bits = state.inverse_supported | (old & state.inverse_rows[@ctz(pending)]);
            state.support_checks +%= 1;
            const remaining = pending & (pending - 1);
            if (bits == old) {
                solver.phase = .next_task;
            } else if (remaining != 0) {
                state.inverse_values = remaining;
                state.inverse_supported = bits;
            } else if (solver.change(solver.x, offset, old, bits)) {
                solver.schedule(solver.x, .next_task);
            }
        },
        .arc_value => {
            const variable = solver.model.variables.items[solver.x];
            const size = solver.model.universes.items[variable.universe].size;
            if (solver.value >= size) {
                if (enabled and solver.options.propagation == .cached and !solver.propagation.trust_residues) {
                    // Every surviving value was checked and has an initialized residue.
                    solver.memory.propagation.arcs[solver.active].generation = solver.propagation.generation;
                }
                solver.phase = .next_task;
                return;
            }
            const bits = solver.memory.domains[variable.offset + solver.value / 64];
            if (bits & model.mask(solver.value) == 0) {
                // Present values and two-value domains keep the cheap scalar path.
                if (size <= 2) {
                    solver.value += 1;
                    return;
                }
                const shift: u6 = @truncate(solver.value);
                const remaining = bits & (@as(u64, std.math.maxInt(u64)) << shift);
                const word_start = solver.value / 64 * 64;
                if (remaining == 0) {
                    // Widen before advancing the last word of a u32-sized universe.
                    solver.value = @intCast(@min(@as(u64, word_start) + 64, size));
                    return;
                }
                solver.value = word_start + @as(u32, @ctz(remaining));
            }
            if (enabled and solver.propagation.trust_residues) {
                const arc = solver.memory.propagation.arcs[solver.active];
                const support = solver.memory.propagation.supports[arc.offset + solver.value];
                const target = solver.model.variables.items[solver.y];
                if (model.has(solver.memory.domains[target.offset..][0..target.words], support)) {
                    solver.propagation.cache_hits +%= 1;
                    solver.value += 1;
                    return;
                }
            }
            solver.word = 0;
            solver.phase = .arc_support;
        },
        .arc_support => {
            const target = solver.model.variables.items[solver.y];
            const binary = solver.model.binaries.items[solver.active / 2];
            const relation = solver.model.relations.items[binary.relation];
            const rows = if (solver.active % 2 == 0) relation.forward else relation.reverse;
            if (solver.word < target.words) {
                const allowed = rows[@as(usize, solver.value) * target.words + solver.word];
                const supports = allowed & solver.memory.domains[target.offset + solver.word];
                solver.propagation.support_checks +%= 1;
                if (enabled and supports != 0 and solver.options.propagation == .cached) {
                    const arc = solver.memory.propagation.arcs[solver.active];
                    solver.memory.propagation.supports[arc.offset + solver.value] =
                        @intCast(solver.word * 64 + @ctz(supports));
                }
                solver.word += 1;
                if (supports != 0) {
                    solver.value += 1;
                    solver.phase = .arc_value;
                }
            } else {
                const source = solver.model.variables.items[solver.x];
                const word_index = source.offset + solver.value / 64;
                const old = solver.memory.domains[word_index];
                const bits = old & ~model.mask(solver.value);
                solver.value += 1;
                if (solver.change(solver.x, word_index, old, bits)) {
                    solver.schedule(solver.x, .arc_value);
                }
            }
        },
        .ac4_snapshot,
        .ac4_count_value,
        .ac4_count,
        .ac4_diff,
        .ac4_removed,
        .ac4_reverse,
        .ac4_decrement,
        .ac4_prune,
        => {
            if (enabled) @import("ac4.zig").tick(solver, phase) else unreachable;
        },
        else => unreachable,
    }
}
