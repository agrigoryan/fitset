const std = @import("std");
const md = @import("model.zig");
/// Each call performs one bounded search primitive; all cursors live in Solver.
pub fn tick(s: anytype) void {
    const m = s.model;
    switch (s.phase) {
        .tie_draw => {
            const n = s.tie_count;
            const draw = s.rng.next();
            const threshold = (0 -% n) % n;
            if (draw < threshold) return;
            if (draw % n == 0) s.best_variable = @intCast(s.cursor - 1);
            s.phase = .select;
        },
        .value_sum => {
            const v = m.variables.items[s.best_variable];
            const u = m.universes.items[v.universe];
            if (s.value < u.size) {
                if (s.memory.domains[v.offset + s.value / 64] & md.mask(s.value) != 0)
                    s.weight_sum += if (s.options.weighted) @as(u64, u.weights[s.value]) else 1;
                s.value += 1;
            } else {
                std.debug.assert(s.weight_sum > 0);
                s.phase = .random_high;
            }
        },
        .random_high => {
            s.random_value = @as(u64, s.rng.next()) << 32;
            s.phase = .random_low;
        },
        .random_low => {
            s.random_value |= s.rng.next();
            if (s.random_value < (0 -% s.weight_sum) % s.weight_sum) {
                s.phase = .random_high;
                return;
            }
            s.random_value %= s.weight_sum;
            s.value = 0;
            s.phase = .value_pick;
        },
        .value_pick => {
            const v = m.variables.items[s.best_variable];
            const u = m.universes.items[v.universe];
            if (s.memory.domains[v.offset + s.value / 64] & md.mask(s.value) != 0) {
                const weight: u64 = if (s.options.weighted) u.weights[s.value] else 1;
                if (s.random_value < weight) {
                    s.phase = .decision;
                    return;
                }
                s.random_value -= weight;
            }
            s.value += 1;
        },
        .decision => {
            if (s.decisions == std.math.maxInt(u64) or (s.options.decision_limit != 0 and s.decisions >= s.options.decision_limit)) {
                s.state = .limit_reached;
                s.limit_reason = 2;
                return;
            }
            if (s.options.mode == .greedy) s.frame_len = 0;
            if (s.frame_len == s.memory.frames.len) {
                s.state = .resource_limit;
                s.limit_reason = 5;
                return;
            }
            s.memory.frames[s.frame_len] = .{ .variable = s.best_variable, .value = s.value, .marker = s.trail_len, .alternative = false };
            s.frame_len += 1;
            s.decisions += 1;
            s.word = 0;
            s.phase = .apply_decision;
        },
        .apply_decision => {
            const frame = s.memory.frames[s.frame_len - 1];
            const v = m.variables.items[frame.variable];
            if (s.word == v.words) {
                s.phase = .next_task;
                return;
            }
            const w = v.offset + s.word;
            const chosen = if (s.word == frame.value / 64) md.mask(frame.value) else @as(u64, 0);
            const bits = s.memory.domains[w] & (if (frame.alternative) ~chosen else chosen);
            s.word += 1;
            if (s.change(frame.variable, w, bits)) s.schedule(frame.variable, .apply_decision);
        },
        .restore => {
            if (s.frame_len == 0) {
                s.state = .unsat;
                return;
            }
            const frame = &s.memory.frames[s.frame_len - 1];
            if (s.trail_len > frame.marker) {
                s.trail_len -= 1;
                const t = s.memory.trail[s.trail_len];
                const current = s.memory.domains[t.word];
                s.memory.domains[t.word] = t.old;
                s.memory.cardinalities[t.variable] += @popCount(t.old) - @popCount(current);
            } else if (!frame.alternative) {
                frame.alternative = true;
                s.word = 0;
                s.phase = .apply_decision;
            } else s.frame_len -= 1;
        },
        else => unreachable,
    }
}
