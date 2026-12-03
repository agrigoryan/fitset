//! AC-4 counters over shared forward/reverse relation bitsets.
//! Per-arc snapshots batch deletions; only lost supports decrement counters.

const std = @import("std");
const model = @import("model.zig");

pub inline fn tick(solver: anytype, comptime phase: @import("solver.zig").Phase) void {
    const state = &solver.propagation;
    const memory = &solver.memory.propagation;
    const arc = &memory.arcs[solver.active];
    const source = solver.model.variables.items[solver.x];
    const target = solver.model.variables.items[solver.y];
    const size = solver.model.universes.items[source.universe].size;
    const binary = solver.model.binaries.items[solver.active / 2];
    const relation = solver.model.relations.items[binary.relation];
    const rows = if (solver.active % 2 == 0) relation.forward else relation.reverse;
    const reverse = if (solver.active % 2 == 0) relation.reverse else relation.forward;

    switch (phase) {
        .ac4_snapshot => {
            memory.snapshots[arc.snapshot_offset + solver.word] =
                solver.memory.domains[target.offset + solver.word];
            solver.word += 1;
            if (solver.word == target.words) {
                state.rebuilds +%= 1;
                state.total = 0;
                solver.value = 0;
                solver.word = 0;
                solver.phase = .ac4_count_value;
            }
        },
        .ac4_count_value => {
            if (solver.value == size) {
                arc.generation = state.generation;
                solver.value = 0;
                solver.phase = .ac4_prune;
                return;
            }
            const word = solver.value / 64;
            const bits = solver.memory.domains[source.offset + word];
            const next = model.nextInWord(bits, solver.value, size);
            solver.value = next;
            if (next != size and next / 64 == word) solver.phase = .ac4_count;
        },
        .ac4_count => {
            const allowed = rows[@as(usize, solver.value) * target.words + solver.word];
            const domain = solver.memory.domains[target.offset + solver.word];
            const total = state.total + @popCount(allowed & domain);
            state.support_checks +%= 1;
            solver.word += 1;
            if (solver.word == target.words) {
                memory.supports[arc.offset + solver.value] = total;
                solver.value += 1;
                solver.word = 0;
                state.total = 0;
                solver.phase = .ac4_count_value;
            } else {
                state.total = total;
            }
        },
        .ac4_diff => {
            const old = memory.snapshots[arc.snapshot_offset + solver.word];
            const current = solver.memory.domains[target.offset + solver.word];
            // Any domain expansion must start a new generation before this task runs.
            std.debug.assert(current & ~old == 0);
            state.removed = old & ~current;
            state.removed_word = solver.word;
            memory.snapshots[arc.snapshot_offset + solver.word] = current;
            solver.word += 1;
            if (state.removed != 0) {
                solver.phase = .ac4_removed;
            } else if (solver.word == target.words) {
                solver.value = 0;
                solver.phase = .ac4_prune;
            }
        },
        .ac4_removed => {
            if (state.removed == 0) {
                if (solver.word == target.words) {
                    solver.value = 0;
                    solver.phase = .ac4_prune;
                } else {
                    solver.phase = .ac4_diff;
                }
            } else {
                state.removed_value = state.removed_word * 64 + @ctz(state.removed);
                state.removed &= state.removed - 1;
                state.reverse_word = 0;
                solver.phase = .ac4_reverse;
            }
        },
        .ac4_reverse => {
            if (state.reverse_word == source.words) {
                solver.phase = .ac4_removed;
            } else {
                // The inverse relation is the shared reverse-support index.
                const row_offset = state.removed_value * source.words;
                // Absent values stay absent until undo starts a new counter generation.
                state.support_bits = reverse[row_offset + state.reverse_word] &
                    solver.memory.domains[source.offset + state.reverse_word];
                state.support_word = state.reverse_word;
                state.reverse_word += 1;
                if (state.support_bits != 0) solver.phase = .ac4_decrement;
            }
        },
        .ac4_decrement => {
            const value = state.support_word * 64 + @ctz(state.support_bits);
            state.support_bits &= state.support_bits - 1;
            const counter = &memory.supports[arc.offset + value];
            std.debug.assert(counter.* > 0);
            counter.* -= 1;
            state.counter_updates +%= 1;
            if (state.support_bits == 0) solver.phase = .ac4_reverse;
        },
        .ac4_prune => {
            if (solver.value == size) {
                solver.phase = .next_task;
                return;
            }
            var value = solver.value;
            const word = value / 64;
            const word_index = source.offset + word;
            const old = solver.memory.domains[word_index];
            if (old & model.mask(value) == 0) {
                value = model.nextInWord(old, value, size);
                solver.value = value;
                if (value == size or value / 64 != word) return;
            }
            solver.value = value + 1;
            if (memory.supports[arc.offset + value] == 0) {
                if (solver.change(solver.x, word_index, old & ~model.mask(value))) {
                    solver.schedule(solver.x, .ac4_prune);
                }
            }
        },
        else => unreachable,
    }
}
