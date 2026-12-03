const std = @import("std");
const model = @import("model.zig");

pub const saturated_stamp = std.math.maxInt(u32);

pub const Candidate = struct {
    variable: u32,
    stamp: u32,
};

pub const Cache = struct {
    generation: u64 = 0,
    min: u32 = 0,
    max: u32 = 0,
    mixed: u32 = 0,
};

pub fn begin(solver: anytype, index: usize) void {
    const cached = solver.memory.count_cache[index];
    const reuse = cached.generation == solver.propagation.generation;
    if (reuse and cached.mixed == 0) return;
    solver.count_index = 0;
    solver.count_input_len = if (reuse) cached.mixed else solver.model.counts.items[index].scope.len;
    solver.count_candidates_len = 0;
    solver.count_reuses_bounds = reuse;
    solver.count_min = if (reuse) cached.min else 0;
    solver.count_max = if (reuse) cached.max else 0;
    solver.word = 0;
    solver.count_inside = false;
    solver.count_outside = false;
    solver.phase = .count_scan;
}

/// Advances one count-propagation primitive. Minimum counts definite members;
/// maximum counts possible members, including those already definite.
pub inline fn tick(solver: anytype, comptime phase: @import("solver.zig").Phase) void {
    const index = solver.active - solver.model.binaries.items.len * 2;
    const count = solver.model.counts.items[index];
    const candidates = solver.memory.count_candidates[count.cache_offset..][0..count.scope.len];
    switch (phase) {
        .count_scan => {
            if (solver.count_index == solver.count_input_len) {
                if (solver.count_min > count.hi or solver.count_max < count.lo) {
                    solver.contradiction();
                    return;
                }
                solver.memory.count_cache[index] = .{
                    .generation = solver.propagation.generation,
                    .min = solver.count_min,
                    .max = solver.count_max,
                    .mixed = @intCast(solver.count_candidates_len),
                };
                if (solver.count_candidates_len == 0) {
                    solver.phase = .next_task;
                    return;
                }
                // At the upper bound, remove optional members; at the lower bound, require them.
                solver.count_mode = if (solver.count_min == count.hi)
                    1
                else if (solver.count_max == count.lo)
                    2
                else
                    0;
                if (solver.count_mode == 0) {
                    solver.phase = .next_task;
                    return;
                }
                solver.count_index = 0;
                solver.word = 0;
                solver.phase = .count_apply;
                return;
            }

            const variable_id = if (solver.count_reuses_bounds)
                candidates[solver.count_index].variable
            else
                count.scope[solver.count_index];
            const stamp = solver.memory.count_domain_stamps[variable_id];
            if (solver.count_reuses_bounds and stamp != saturated_stamp and
                candidates[solver.count_index].stamp == stamp)
            {
                candidates[solver.count_candidates_len] = .{ .variable = variable_id, .stamp = stamp };
                solver.count_candidates_len += 1;
                solver.count_index += 1;
                return;
            }
            const variable = solver.model.variables.items[variable_id];
            if (solver.memory.cardinalities[variable_id] == 0) {
                solver.contradiction();
                return;
            }
            const bits = solver.memory.domains[variable.offset + solver.word];
            const members = count.members[solver.word];
            solver.count_inside = solver.count_inside or bits & members != 0;
            solver.count_outside = solver.count_outside or bits & ~members != 0;
            solver.word += 1;
            if (solver.word == variable.words or (solver.count_inside and solver.count_outside)) {
                // Pure domains cannot become mixed without undo. A cached scan compacts
                // just its old mixed entries in ascending scope order, never ahead of the read.
                if (solver.count_reuses_bounds) {
                    if (!solver.count_inside) solver.count_max -= 1;
                } else if (solver.count_inside) {
                    solver.count_max += 1;
                }
                if (solver.count_inside) {
                    if (solver.count_outside) {
                        candidates[solver.count_candidates_len] = .{ .variable = variable_id, .stamp = stamp };
                        solver.count_candidates_len += 1;
                    } else {
                        solver.count_min += 1;
                    }
                }
                solver.count_index += 1;
                solver.word = 0;
                solver.count_inside = false;
                solver.count_outside = false;
                const unseen = if (solver.count_reuses_bounds) 0 else solver.count_input_len - solver.count_index;
                if (solver.count_min > count.hi or @as(usize, solver.count_max) + unseen < count.lo) {
                    solver.contradiction();
                }
            }
        },
        .count_apply => {
            if (solver.count_index == solver.count_candidates_len) {
                const exact = if (solver.count_mode == 1) solver.count_min else solver.count_max;
                solver.memory.count_cache[index] = .{
                    .generation = solver.propagation.generation,
                    .min = exact,
                    .max = exact,
                };
                solver.phase = .next_task;
                return;
            }
            // No other task modifies the scope during this scan; only mixed domains need pruning.
            const variable_id = candidates[solver.count_index].variable;
            const variable = solver.model.variables.items[variable_id];
            if (solver.word == variable.words) {
                solver.count_index += 1;
                solver.word = 0;
                return;
            }
            const word_index = variable.offset + solver.word;
            const members = count.members[solver.word];
            solver.word += 1;
            const bits = solver.memory.domains[word_index] &
                (if (solver.count_mode == 1) ~members else members);
            // Unchanged words must not reschedule this constraint indefinitely.
            if (bits != solver.memory.domains[word_index] and
                solver.change(variable_id, word_index, bits))
            {
                solver.schedule(variable_id, .count_apply);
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
