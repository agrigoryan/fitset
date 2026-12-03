//! Resumable variable selection and advisory value preferences.

const std = @import("std");

pub const Hint = extern struct {
    variable: u32,
    value: u32,
};

/// Binary-only weighted degree; count scopes fall back to their resumable scans.
pub const Degree = struct {
    generation: u32 = 0,
    value: u32 = 0,
};

const degree_upper_bound: u32 = 1 << 31;
pub const disabled_generation = degree_upper_bound - 1;

pub const WdegBlock = struct {
    generation: u32 = 0,
    variable: u32 = 0,
    cardinality: u32 = 1,
    degree: u64 = 1,

    pub fn invalidateWinner(self: *WdegBlock) void {
        // A worsened winner is a lower bound for the scores of the remaining candidates.
        self.generation |= degree_upper_bound;
    }
};

pub const MrvBlock = struct {
    // Universe sizes never reach maxInt(u32), so it marks an unknown winner.
    pub const dirty = std.math.maxInt(u32);

    cardinality: u32 = 1,
    // A dirty block uses this slot for a lower bound rather than a variable ID.
    variable: u32 = 0,

    pub fn consider(self: *MrvBlock, variable: u32, cardinality: u32) void {
        if (cardinality != 1 and (self.cardinality == 1 or cardinality < self.cardinality or
            (cardinality == self.cardinality and variable < self.variable)))
        {
            self.* = .{ .cardinality = cardinality, .variable = variable };
        }
    }

    pub fn update(self: *MrvBlock, variable: u32, previous: u32, cardinality: u32) void {
        if (self.cardinality == dirty) {
            if (cardinality != 1) self.variable = @min(self.variable, cardinality);
        } else if (self.cardinality != 1 and variable == self.variable) {
            // A worsening winner requires a rescan. Its old score still bounds all candidates.
            if (cardinality == 1 or cardinality > previous) {
                self.* = .{ .cardinality = dirty, .variable = previous };
            } else {
                self.cardinality = cardinality;
            }
        } else {
            self.consider(variable, cardinality);
        }
    }
};

pub const State = struct {
    weights_ready: bool = false,
    invalidate_neighbors: bool = false,
    became_singleton: bool = false,
    generation: u32 = 1,
    hints_set: bool = false,
    last_conflict: ?u32 = null,
    best_degree: u64 = 1,
    degree: u64 = 0,
    incidence: usize = 0,
    scope_index: usize = 0,
    unassigned: u32 = 0,
    unassigned_xor: u32 = 0,
    block: MrvBlock = .{},
    block_remaining: u64 = 0,
    wdeg_block: WdegBlock = .{},
    wdeg_end: usize = 0,
};

test "dirty MRV block bounds account for later deletions and empty domains" {
    var block: MrvBlock = .{};
    block.consider(0, 3);
    block.consider(1, 3);
    block.update(0, 3, 1);
    try std.testing.expectEqual(MrvBlock.dirty, block.cardinality);
    try std.testing.expectEqual(@as(u32, 3), block.variable);
    block.update(1, 3, 2);
    try std.testing.expectEqual(@as(u32, 2), block.variable);
    block.update(2, 4, 0);
    try std.testing.expectEqual(@as(u32, 0), block.variable);
}

/// Preparation operation: validates before replacing the map. Inputs must not alias workspace.
pub fn setHints(solver: anytype, hints: []const Hint) !void {
    if (!solver.options.value_hints) return error.UnsupportedFeature;
    for (hints, 0..) |hint, index| {
        if (hint.variable >= solver.model.variables.items.len) return error.InvalidArgument;
        const variable = solver.model.variables.items[hint.variable];
        if (hint.value >= solver.model.universes.items[variable.universe].size) {
            return error.InvalidArgument;
        }
        for (hints[0..index]) |prior| {
            if (prior.variable == hint.variable) return error.InvalidArgument;
        }
    }
    @memset(solver.memory.hints, std.math.maxInt(u32));
    for (hints) |hint| solver.memory.hints[hint.variable] = hint.value;
    solver.selection.hints_set = true;
}

/// Record only propagator failures; a stale active task must never receive decision blame.
pub fn failure(solver: anytype) void {
    if (solver.options.last_conflict and solver.frame_len > 0) {
        solver.selection.last_conflict = solver.memory.frames[solver.frame_len - 1].variable;
    }
    if (solver.memory.constraint_weights.len == 0) return;
    const binaries = solver.model.binaries.items.len;
    const constraint: usize = switch (solver.phase) {
        .arc_singleton_prune, .arc_inverse_union, .arc_support, .ac4_prune => solver.active / 2,
        .count_scan, .count_dirty, .count_apply => solver.active - binaries,
        else => return,
    };
    solver.memory.constraint_weights[constraint] +|= 1;
}

fn tie(solver: anytype) void {
    solver.tie_count += 1;
    if (solver.options.random_ties) solver.phase = .tie_draw;
}

fn scoreMrv(solver: anytype, cardinality: u32, variable: u32) void {
    // best_card starts at maxInt(u32), a valid cardinality in its own right.
    if (cardinality < solver.best_card or solver.tie_count == 0) {
        solver.best_card = cardinality;
        solver.best_variable = variable;
        solver.tie_count = 1;
    } else if (cardinality == solver.best_card) {
        tie(solver);
    }
}

pub fn updateNeighbor(solver: anytype, task: u32) void {
    const index = task / 2;
    const binary = solver.model.binaries.items[index];
    const neighbor = if (task % 2 == 0) binary.x else binary.y;
    if (solver.memory.cardinalities[neighbor] <= 1) return;
    const cached = &solver.memory.degrees[neighbor];
    if (cached.generation == solver.selection.generation) {
        // Both endpoints were unassigned when the edge contributed. Leave
        // any already-stale upper bound intact rather than treating it as exact.
        cached.value -= solver.memory.constraint_weights[index];
    }
    invalidateBlock(solver, neighbor);
}

pub fn invalidateDegree(solver: anytype, neighbor: u32) void {
    // Until undo, an invalidated degree is still an upper bound on the live degree.
    solver.memory.degrees[neighbor].generation |= degree_upper_bound;
    invalidateBlock(solver, neighbor);
}

fn invalidateBlock(solver: anytype, neighbor: u32) void {
    if (solver.memory.wdeg_blocks.len != 0) {
        // Losing an active edge can only worsen a score. A different winner stays best.
        const block = &solver.memory.wdeg_blocks[neighbor / 64];
        if (block.variable == neighbor) block.invalidateWinner();
    }
}

fn selectBlockWinner(solver: anytype, block: MrvBlock) void {
    if (block.cardinality > 1) {
        solver.all_assigned = false;
        scoreMrv(solver, block.cardinality, block.variable);
    }
    solver.cursor += 1;
    solver.phase = .select;
}

inline fn scoreOrder(card: u32, degree: u64, prior_card: u32, prior_degree: u64) std.math.Order {
    // Cached degrees fit in 32 bits, and so do most live degree sums. On Wasm
    // a pair of single i64 products avoids emulating the full wide products.
    if (@import("builtin").target.cpu.arch == .wasm32) {
        if ((degree | prior_degree) <= std.math.maxInt(u32)) {
            const narrow: u32 = @truncate(degree);
            const prior_narrow: u32 = @truncate(prior_degree);
            return std.math.order(@as(u64, card) * prior_narrow, @as(u64, prior_card) * narrow);
        }
        return @call(.never_inline, wideScoreOrder, .{ card, degree, prior_card, prior_degree });
    }
    return wideScoreOrder(card, degree, prior_card, prior_degree);
}

fn wideScoreOrder(card: u32, degree: u64, prior_card: u32, prior_degree: u64) std.math.Order {
    return std.math.order(@as(u128, card) * prior_degree, @as(u128, prior_card) * degree);
}

test "weighted degree ratio ordering is exact with wide degrees" {
    const max = std.math.maxInt(u32);
    try std.testing.expectEqual(.eq, scoreOrder(max, max, max - 1, max - 1));
    try std.testing.expectEqual(.lt, scoreOrder(max - 1, max, max, max - 1));
    const wide: u64 = @as(u64, max) * max;
    try std.testing.expectEqual(.eq, scoreOrder(max, wide, 1, max));
    try std.testing.expectEqual(.gt, scoreOrder(max, wide - 1, 1, max));
    try std.testing.expectEqual(.gt, scoreOrder(max, wide - 1, max, wide));
}

fn scoreWeightedDegree(solver: anytype, variable: u32, cardinality: u32, sum: u64) void {
    const degree = @max(1, sum);
    if (solver.memory.wdeg_blocks.len != 0) {
        const best = &solver.selection.wdeg_block;
        if (best.cardinality == 1 or scoreOrder(cardinality, degree, best.cardinality, best.degree) == .lt) {
            best.* = .{
                .generation = solver.selection.generation,
                .variable = variable,
                .cardinality = cardinality,
                .degree = degree,
            };
            const prior = solver.memory.wdeg_blocks[variable / 64];
            if (prior.generation == (solver.selection.generation | degree_upper_bound) and
                prior.cardinality > 1 and scoreOrder(cardinality, degree, prior.cardinality, prior.degree) == .eq)
            {
                // Ascending traversal found the first candidate meeting the bound.
                solver.selection.block_remaining = 0;
            }
        }
    } else {
        compareWeightedDegree(solver, variable, cardinality, degree);
    }
}

fn beginDegree(solver: anytype, variable: u32, cardinality: u32) void {
    if (solver.memory.degrees.len != 0) {
        const cached = solver.memory.degrees[variable];
        if (cached.generation == solver.selection.generation) {
            scoreWeightedDegree(solver, variable, cardinality, cached.value);
            return;
        }
        if (solver.memory.wdeg_blocks.len != 0 and
            cached.generation == (solver.selection.generation | degree_upper_bound))
        {
            const best = solver.selection.wdeg_block;
            const upper = @max(1, cached.value);
            if (best.cardinality > 1 and scoreOrder(cardinality, upper, best.cardinality, best.degree) != .lt) {
                return;
            }
        }
    }
    solver.selection.degree = 0;
    solver.selection.incidence = solver.model.offsets[variable];
    solver.phase = .select_degree;
}

fn cacheDegree(solver: anytype) void {
    if (solver.memory.degrees.len != 0 and solver.selection.generation != disabled_generation and
        solver.selection.degree <= std.math.maxInt(u32))
    {
        solver.memory.degrees[solver.cursor - 1] = .{
            .generation = solver.selection.generation,
            .value = @intCast(solver.selection.degree),
        };
    }
}

fn compareWeightedDegree(solver: anytype, variable: u32, cardinality: u32, degree: u64) void {
    const order = scoreOrder(cardinality, degree, solver.best_card, solver.selection.best_degree);
    if (solver.tie_count == 0 or order == .lt) {
        solver.best_card = cardinality;
        solver.selection.best_degree = degree;
        solver.best_variable = variable;
        solver.tie_count = 1;
    } else if (order == .eq) {
        tie(solver);
    }
}

fn finish(solver: anytype) void {
    if (solver.all_assigned) {
        solver.variable = 0;
        solver.word = 0;
        solver.phase = .validate_values;
    } else if (solver.options.mode == .propagate) {
        solver.state = .stable;
    } else {
        if (solver.options.last_conflict) {
            if (solver.selection.last_conflict) |variable| {
                if (solver.memory.cardinalities[variable] > 1) solver.best_variable = variable;
            }
        }
        solver.value = 0;
        solver.draw_value_weight = 1;
        if (solver.options.weighted) {
            const variable = solver.model.variables.items[solver.best_variable];
            solver.draw_value_weight = solver.model.universes.items[variable.universe].uniform_weight;
        }
        if (solver.draw_value_weight == 0) {
            solver.weight_sum = 0;
            solver.phase = .value_sum;
        } else {
            const cardinality = solver.memory.cardinalities[solver.best_variable];
            solver.weight_sum = @as(u64, cardinality) * solver.draw_value_weight;
            solver.phase = .random_high;
        }
        if (solver.selection.hints_set) {
            const hint = solver.memory.hints[solver.best_variable];
            const variable = solver.model.variables.items[solver.best_variable];
            const domain = solver.memory.domains[variable.offset..][0..variable.words];
            if (hint != std.math.maxInt(u32) and
                @import("model.zig").has(domain, hint))
            {
                solver.value = hint;
                solver.phase = .decision;
            }
        }
    }
}

pub inline fn tick(solver: anytype, comptime phase: @import("solver.zig").Phase) void {
    switch (phase) {
        .select_wdeg_block => {
            if (solver.cursor == solver.model.variables.items.len) {
                finish(solver);
                return;
            }
            const index = solver.cursor / 64;
            const end = solver.cursor + @min(64, solver.model.variables.items.len - solver.cursor);
            const cached = solver.memory.wdeg_blocks[index];
            if (cached.generation == solver.selection.generation) {
                if (cached.cardinality > 1) {
                    solver.all_assigned = false;
                    compareWeightedDegree(solver, cached.variable, cached.cardinality, cached.degree);
                }
                solver.cursor = end;
            } else if (cached.generation == (solver.selection.generation | degree_upper_bound) and
                cached.cardinality > 1 and solver.tie_count != 0 and
                scoreOrder(cached.cardinality, cached.degree, solver.best_card, solver.selection.best_degree) != .lt)
            {
                // A candidate in this later block cannot improve the global winner.
                solver.cursor = end;
            } else {
                const count = end - solver.cursor;
                const mask = @as(u64, std.math.maxInt(u64)) >> @as(u6, @intCast(64 - count));
                solver.selection.block_remaining = solver.memory.candidates[index] & mask;
                solver.selection.wdeg_block = .{ .generation = solver.selection.generation };
                solver.selection.wdeg_end = end;
                solver.phase = .select_wdeg_candidate;
            }
        },
        .select_wdeg_candidate => {
            const remaining = solver.selection.block_remaining;
            const index = (solver.selection.wdeg_end - 1) / 64;
            if (remaining == 0) {
                const block = solver.selection.wdeg_block;
                if (block.generation != disabled_generation) solver.memory.wdeg_blocks[index] = block;
                if (block.cardinality > 1) {
                    compareWeightedDegree(solver, block.variable, block.cardinality, block.degree);
                }
                solver.cursor = solver.selection.wdeg_end;
                solver.phase = .select_wdeg_block;
                return;
            }
            const variable = index * 64 + @ctz(remaining);
            solver.selection.block_remaining = remaining & (remaining - 1);
            solver.cursor = variable + 1;
            const cardinality = solver.memory.cardinalities[variable];
            if (cardinality == 0) {
                solver.contradiction();
                return;
            }
            solver.all_assigned = false;
            beginDegree(solver, @intCast(variable), cardinality);
        },
        .select => {
            if (solver.memory.mrv_blocks.len != 0) {
                if (solver.cursor == solver.memory.mrv_blocks.len) {
                    finish(solver);
                    return;
                }
                const cached = solver.memory.mrv_blocks[solver.cursor];
                if (cached.cardinality == 0) {
                    solver.contradiction();
                } else if (cached.cardinality != MrvBlock.dirty) {
                    selectBlockWinner(solver, cached);
                } else {
                    const first = solver.cursor * 64;
                    const count = @min(64, solver.model.variables.items.len - first);
                    const mask = @as(u64, std.math.maxInt(u64)) >> @as(u6, @intCast(64 - count));
                    const remaining = solver.memory.candidates[solver.cursor] & mask;
                    if (remaining == 0) {
                        solver.memory.mrv_blocks[solver.cursor] = .{};
                        solver.cursor += 1;
                    } else {
                        solver.selection.block_remaining = remaining;
                        solver.selection.block = .{};
                        solver.phase = .select_mrv_block;
                    }
                }
                return;
            }
            if (solver.cursor == solver.model.variables.items.len) {
                finish(solver);
                return;
            }
            const cardinality = solver.memory.cardinalities[solver.cursor];
            if (cardinality == 1) {
                const offset: u6 = @truncate(solver.cursor);
                const remaining = solver.memory.candidates[solver.cursor / 64] >> offset;
                // Consume at most the rest of this word; padding is not a variable.
                solver.cursor += @min(
                    @as(usize, @ctz(remaining)),
                    @min(@as(usize, 64) - offset, solver.model.variables.items.len - solver.cursor),
                );
                return;
            }
            solver.cursor += 1;
            if (cardinality == 0) {
                solver.contradiction();
                return;
            }
            solver.all_assigned = false;
            if (solver.options.variable_order == .dom_wdeg) {
                beginDegree(solver, @intCast(solver.cursor - 1), cardinality);
            } else {
                scoreMrv(solver, cardinality, @intCast(solver.cursor - 1));
            }
        },
        .select_mrv_block => {
            const remaining = solver.selection.block_remaining;
            const variable = solver.cursor * 64 + @ctz(remaining);
            const cardinality = solver.memory.cardinalities[variable];
            if (cardinality == 0) {
                solver.contradiction();
                return;
            }
            const best = &solver.selection.block;
            if (best.cardinality == 1 or cardinality < best.cardinality) {
                best.* = .{ .cardinality = cardinality, .variable = @intCast(variable) };
            }
            const pending = remaining & (remaining - 1);
            const lower_bound = solver.memory.mrv_blocks[solver.cursor].variable;
            if (pending == 0 or cardinality == lower_bound) {
                solver.memory.mrv_blocks[solver.cursor] = best.*;
                selectBlockWinner(solver, best.*);
            } else {
                solver.selection.block_remaining = pending;
            }
        },
        .select_degree => {
            if (solver.selection.incidence == solver.model.offsets[solver.cursor]) {
                cacheDegree(solver);
                solver.phase = if (solver.memory.wdeg_blocks.len == 0) .select else .select_wdeg_candidate;
                const variable: u32 = @intCast(solver.cursor - 1);
                scoreWeightedDegree(solver, variable, solver.memory.cardinalities[variable], solver.selection.degree);
                return;
            }
            const task = solver.model.incidence[solver.selection.incidence];
            const binaries = solver.model.binaries.items.len;
            if (task < binaries * 2) {
                solver.selection.incidence += 1;
                const binary = solver.model.binaries.items[task / 2];
                // Incidence stores the arc pointing to this variable, already known unassigned.
                const neighbor = if (task % 2 == 0) binary.x else binary.y;
                if (neighbor != solver.cursor - 1 and solver.memory.cardinalities[neighbor] > 1) {
                    solver.selection.degree += solver.memory.constraint_weights[task / 2];
                }
            } else {
                const index = task - binaries * 2;
                const cached = solver.memory.count_cache[index];
                if (cached.unassigned_epoch == solver.selection.generation) {
                    if (cached.unassigned >= 2) solver.selection.degree += solver.memory.constraint_weights[task - binaries];
                    solver.selection.incidence += 1;
                } else {
                    solver.selection.scope_index = 0;
                    solver.selection.unassigned = 0;
                    solver.selection.unassigned_xor = 0;
                    solver.phase = .select_scope;
                }
            }
        },
        .select_scope => {
            const task = solver.model.incidence[solver.selection.incidence];
            const binaries = solver.model.binaries.items.len;
            const count = solver.model.counts.items[task - binaries * 2];
            if (solver.selection.scope_index < count.scope.len and
                (solver.selection.generation != disabled_generation or solver.selection.unassigned < 2))
            {
                const variable = count.scope[solver.selection.scope_index];
                if (solver.memory.cardinalities[variable] > 1) {
                    solver.selection.unassigned += 1;
                    solver.selection.unassigned_xor ^= variable;
                }
                solver.selection.scope_index += 1;
            } else {
                if (solver.selection.generation != disabled_generation) {
                    const cache = &solver.memory.count_cache[task - binaries * 2];
                    cache.unassigned_epoch = solver.selection.generation;
                    cache.unassigned = solver.selection.unassigned;
                    cache.unassigned_xor = solver.selection.unassigned_xor;
                }
                if (solver.selection.unassigned >= 2) solver.selection.degree += solver.memory.constraint_weights[task - binaries];
                solver.selection.incidence += 1;
                solver.phase = .select_degree;
            }
        },
        else => unreachable,
    }
}
