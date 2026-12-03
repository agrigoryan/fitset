const std = @import("std");
const model = @import("model.zig");

/// Select the zero-based rank among set bits in one word, in ascending order.
fn selectBit(bits: u64, rank: u32) u32 {
    var remaining = bits;
    var index: u32 = 0;
    var target = rank;
    inline for ([_]comptime_int{ 32, 16, 8, 4, 2, 1 }) |width| {
        if (target == 0) return index + @as(u32, @ctz(remaining));
        const lower = remaining & ((@as(u64, 1) << width) - 1);
        const count = @popCount(lower);
        if (target < count) {
            remaining = lower;
        } else {
            target -= count;
            index += width;
            remaining >>= width;
        }
    }
    return index;
}

test "word rank agrees with scalar ascending order" {
    for ([_]u64{ 1, 1 << 63, 0x1234_5678_9abc_def0, 0x8100_0000_0000_0001, std.math.maxInt(u64) }) |bits| {
        var rank: u32 = 0;
        for (0..64) |index| {
            if (bits & model.mask(@intCast(index)) == 0) continue;
            try std.testing.expectEqual(@as(u32, @intCast(index)), selectBit(bits, rank));
            rank += 1;
        }
    }
}

/// Each call performs one bounded search primitive; all cursors live in Solver.
pub inline fn tick(solver: anytype, comptime phase: @import("solver.zig").Phase) void {
    switch (phase) {
        .tie_draw => {
            const tie_count = solver.tie_count;
            const draw = solver.rng.next();
            const threshold = (0 -% tie_count) % tie_count;
            if (draw < threshold) return;
            if (draw % tie_count == 0) solver.best_variable = @intCast(solver.cursor - 1);
            solver.phase = .select;
        },
        .value_sum => {
            if (!solver.options.weighted) {
                solver.weight_sum = solver.memory.cardinalities[solver.best_variable];
                solver.phase = .random_high;
                return;
            }
            const variable = solver.model.variables.items[solver.best_variable];
            const universe = solver.model.universes.items[variable.universe];
            if (solver.value < universe.size) {
                const bits = solver.memory.domains[variable.offset + solver.value / 64];
                if (bits & model.mask(solver.value) != 0) {
                    solver.weight_sum += universe.weights[solver.value];
                }
                solver.value += 1;
            } else {
                std.debug.assert(solver.weight_sum > 0);
                solver.phase = .random_high;
            }
        },
        .random_high => {
            // Draw order is part of the cross-platform reproducibility contract.
            solver.random_value = @as(u64, solver.rng.next()) << 32;
            solver.phase = .random_low;
        },
        .random_low => {
            solver.random_value |= solver.rng.next();
            if (solver.random_value < (0 -% solver.weight_sum) % solver.weight_sum) {
                solver.phase = .random_high;
                return;
            }
            solver.random_value %= solver.weight_sum;
            solver.value = 0;
            solver.phase = .value_pick;
        },
        .value_pick => {
            const variable = solver.model.variables.items[solver.best_variable];
            const bits = solver.memory.domains[variable.offset + solver.value / 64];
            if (!solver.options.weighted) {
                const count = @popCount(bits);
                if (solver.random_value < count) {
                    solver.value += selectBit(bits, @intCast(solver.random_value));
                    solver.phase = .decision;
                } else {
                    solver.random_value -= count;
                    solver.value += 64;
                }
                return;
            }
            if (bits & model.mask(solver.value) != 0) {
                const weight = solver.model.universes.items[variable.universe].weights[solver.value];
                if (solver.random_value < weight) {
                    solver.phase = .decision;
                    return;
                }
                solver.random_value -= weight;
            }
            solver.value += 1;
        },
        .decision => {
            if (solver.decisions == std.math.maxInt(u64) or
                (solver.options.decision_limit != 0 and
                    solver.decisions >= solver.options.decision_limit))
            {
                solver.state = .limit_reached;
                solver.limit_reason = 2;
                return;
            }
            if (solver.options.mode == .greedy) solver.frame_len = 0;
            if (solver.frame_len == solver.memory.frames.len) {
                solver.state = .resource_limit;
                solver.limit_reason = 5;
                return;
            }
            solver.memory.frames[solver.frame_len] = .{
                .variable = solver.best_variable,
                .value = solver.value,
                .marker = solver.trail_len,
                .alternative = false,
            };
            solver.frame_len += 1;
            solver.decisions += 1;
            solver.word = 0;
            solver.phase = .apply_decision;
        },
        .apply_decision => {
            const frame = solver.memory.frames[solver.frame_len - 1];
            const variable = solver.model.variables.items[frame.variable];
            if (solver.word == variable.words) {
                solver.phase = .next_task;
                return;
            }
            const word_index = variable.offset + solver.word;
            const chosen = if (solver.word == frame.value / 64)
                model.mask(frame.value)
            else
                @as(u64, 0);
            const old = solver.memory.domains[word_index];
            const bits = old & (if (frame.alternative) ~chosen else chosen);
            solver.word += 1;
            if (bits != old and solver.change(frame.variable, word_index, bits)) {
                solver.schedule(frame.variable, .apply_decision);
            }
        },
        .restore => {
            if (solver.frame_len == 0) {
                solver.state = .unsat;
                return;
            }
            const frame = &solver.memory.frames[solver.frame_len - 1];
            if (solver.trail_len > frame.marker) {
                solver.trail_len -= 1;
                const entry = solver.memory.trail[solver.trail_len];
                const current = solver.memory.domains[entry.word];
                solver.memory.domains[entry.word] = entry.old;
                const cardinality = solver.memory.cardinalities[entry.variable];
                solver.setCardinality(entry.variable, cardinality + @popCount(entry.old & ~current));
            } else if (!frame.alternative) {
                frame.alternative = true;
                solver.word = 0;
                solver.phase = .apply_decision;
            } else {
                solver.frame_len -= 1;
            }
        },
        else => unreachable,
    }
}
