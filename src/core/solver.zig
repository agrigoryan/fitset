const std = @import("std");
const model = @import("model.zig");
const storage = @import("storage.zig");
const Rng = @import("rng.zig").Rng;

/// Stable is a propagation fixed point, not proof of a solution. Resource and
/// attempt limits likewise do not prove unsatisfiability. Values match the C ABI.
pub const State = enum(u32) {
    running,
    stable,
    solved,
    unsat,
    attempt_failed,
    limit_reached,
    resource_limit,
    cancelled,
    internal_error,
};

pub const Phase = enum {
    init_domains,
    clear_queue,
    seed_weights,
    seed_empty_queue,
    seed_queue,
    next_task,
    arc_singleton_find,
    arc_singleton_prune,
    arc_single_source,
    arc_inverse_union,
    arc_value,
    arc_support,
    schedule,
    select,
    select_mrv_block,
    select_wdeg_block,
    select_wdeg_candidate,
    validate_values,
    validate_binary,
    tie_draw,
    value_sum,
    random_high,
    random_low,
    value_pick,
    decision,
    apply_decision,
    restore,
    restrict_start,
    restrict_scan,
    restrict_apply,
    count_scan,
    count_dirty,
    count_apply,
    validate_count,
    select_degree,
    select_scope,
    init_propagation,
    ac4_snapshot,
    ac4_count_value,
    ac4_count,
    ac4_diff,
    ac4_removed,
    ac4_reverse,
    ac4_decrement,
    ac4_prune,
};

/// Borrows an immutable compiled model and a caller-owned workspace. Every cursor
/// needed to resume a primitive lives here; step performs no allocation or callbacks.
pub const Solver = struct {
    model: *const model.Model,
    options: storage.Options,
    memory: storage.Storage,
    state: State = .running,
    phase: Phase = .init_domains,
    selection: @import("selection.zig").State = .{},
    propagation: @import("propagation.zig").State = .{},

    // Count propagation scans classify one variable before pruning its domain.
    count_index: usize = 0,
    count_mask_word: usize = 0,
    count_mask_end: usize = 0,
    count_mask: u64 = 0,
    count_position_ready: bool = false,
    count_min: u32 = 0,
    count_max: u32 = 0,
    count_inside: bool = false,
    count_outside: bool = false,
    count_mode: u32 = 0,

    // MRV selection and weighted rejection sampling remain resumable across steps.
    best_variable: u32 = 0,
    best_card: u32 = std.math.maxInt(u32),
    tie_count: u32 = 0,
    weight_sum: u64 = 0,
    draw_value_weight: u32 = 1,
    random_value: u64 = 0,

    restriction_len: usize = 0,
    restrict_index: usize = 0,
    restrict_bits: u64 = 0,
    resume_phase: Phase = .arc_value,
    rng: Rng,

    work: u64 = 0,
    decisions: u64 = 0,
    failures: u64 = 0,
    restarts: u32 = 0,
    limit_reason: u32 = 0,

    // Shared cursors are interpreted by phase; x/y identify the active directed arc.
    cursor: usize = 0,
    variable: u32 = 0,
    word: usize = 0,
    qhead: usize = 0,
    qtail: usize = 0,
    active: u32 = 0,
    x: u32 = 0,
    y: u32 = 0,
    value: u32 = 0,
    schedule_end: usize = 0,

    trail_len: usize = 0,
    frame_len: usize = 0,
    trail_peak: usize = 0,
    all_assigned: bool = true,
    domains_ready: bool = false,
    root_all_supported: bool = true,

    /// Exact workspace size, including the solver header and all fixed capacities.
    pub fn size(compiled: *const model.Model, options: storage.Options) !usize {
        var layout = storage.Layout{};
        _ = try layout.take(Solver, 1);
        _ = try storage.Storage.layout(&layout, compiled, options);
        return layout.offset;
    }

    /// Places the solver in buffer. Both buffer and compiled must outlive it;
    /// domain initialization is deferred to step and charged to its work budget.
    pub fn init(
        buffer: []align(16) u8,
        compiled: *const model.Model,
        options: storage.Options,
    ) !*Solver {
        if (buffer.len < try size(compiled, options)) return error.BufferTooSmall;
        var layout = storage.Layout{ .buffer = buffer };
        const self = &(try layout.take(Solver, 1))[0];
        const memory = try storage.Storage.layout(&layout, compiled, options);
        self.* = .{
            .model = compiled,
            .options = options,
            .memory = memory,
            .rng = Rng.init(options.seed),
        };
        return self;
    }

    /// Runs at most quantum bounded primitives and returns the number consumed.
    /// Terminal states and a zero quantum are no-ops.
    pub fn step(self: *Solver, quantum: u64) u64 {
        const limit = if (self.options.work_limit == 0)
            std.math.maxInt(u64)
        else
            self.options.work_limit;
        const budget = @min(quantum, limit -| self.work);
        var used: u64 = 0;
        if (@import("builtin").target.cpu.arch == .wasm32) {
            // Keep the hot work counter in an i32 local. Wide public budgets
            // are consumed in chunks without changing what constitutes a tick.
            while (used < budget and self.state == .running) {
                const chunk: u32 = @intCast(@min(budget - used, std.math.maxInt(u32)));
                var left = chunk;
                while (left != 0 and self.state == .running) : (left -= 1) {
                    self.tick();
                }
                used += chunk - left;
            }
        } else {
            while (used < budget and self.state == .running) : (used += 1) {
                self.tick();
            }
        }
        self.work += used;
        // Report the limit only if another tick was requested and the solver is still running.
        if (used < quantum and self.state == .running) {
            self.state = .limit_reached;
            self.limit_reason = 1;
        }
        return used;
    }

    /// After a complete-mode solution, continue the same search with step.
    /// The previous assignment is no longer readable, and budgets and history
    /// are cumulative. With no decisions to undo, exhaustion is immediate.
    pub fn next(self: *Solver) error{BadState}!void {
        if (self.state != .solved or self.options.mode != .complete) return error.BadState;
        if (self.frame_len == 0) {
            self.state = .unsat;
            return;
        }
        // A validated leaf has an empty queue. Retire caches before restoring
        // its parent, without teaching the search that this leaf was a failure.
        std.debug.assert(self.qhead == self.qtail);
        self.invalidateForUndo();
        self.phase = .restore;
        self.state = .running;
    }

    /// Replaces root restrictions and restarts search. Inputs must not alias the workspace;
    /// invalid input or insufficient capacity leaves this solver unchanged.
    pub fn reset(self: *Solver, inputs: []const @import("reset.zig").Input, seed: u64) !void {
        return @import("reset.zig").reset(self, inputs, seed);
    }

    /// Replaces advisory values without restricting domains. Hints survive reset.
    pub fn setHints(self: *Solver, hints: []const @import("selection.zig").Hint) !void {
        return @import("selection.zig").setHints(self, hints);
    }

    /// Call between steps on the owning thread. Reset is required to run again.
    pub fn cancel(self: *Solver) void {
        if (self.state == .running) self.state = .cancelled;
    }

    fn enqueue(self: *Solver, task: u32) void {
        const flags = &self.memory.queued[task / 64];
        const bit = model.mask(task);
        if (flags.* & bit != 0) return;
        const tail = self.qtail;
        const next_tail = tail + 1;
        self.qtail = if (next_tail == self.memory.queue.len) 0 else next_tail;
        std.debug.assert(self.qtail != self.qhead);
        self.memory.queue[tail] = task;
        flags.* |= bit;
    }

    inline fn dequeue(self: *Solver) u32 {
        const task = self.memory.queue[self.qhead];
        const next_head = self.qhead + 1;
        self.qhead = if (next_head == self.memory.queue.len) 0 else next_head;
        self.memory.queued[task / 64] &= ~model.mask(task);
        return task;
    }

    /// Internal propagator hook: schedule incidence entries one per subsequent tick.
    pub fn schedule(self: *Solver, variable: u32, resume_phase: Phase) void {
        const safe_above = self.model.variables.items[variable].safe_above;
        if (!self.selection.invalidate_neighbors and self.memory.cardinalities[variable] > safe_above) {
            // No affected arc can prune and there are no count tasks to visit.
            self.phase = resume_phase;
            return;
        }
        const start = self.model.offsets[variable];
        const end = self.model.offsets[variable + 1];
        if (start == end) {
            self.phase = resume_phase;
            return;
        }
        self.resume_phase = resume_phase;
        self.cursor = start;
        self.schedule_end = end;
        self.phase = .schedule;
    }

    /// Keep cardinality and selection state in sync after a monotone word change.
    pub fn updateCardinality(self: *Solver, variable: u32, word_index: usize, old: u64, bits: u64, comptime restoring: bool) u32 {
        const card = &self.memory.cardinalities[variable];
        const previous = card.*;
        const delta = @popCount(old ^ bits);
        const cardinality = if (restoring) previous + delta else previous - delta;
        card.* = cardinality;
        if (delta != 0) {
            if (self.memory.mrv_blocks.len != 0) {
                self.memory.mrv_blocks[variable / 64].update(variable, previous, cardinality);
            }
            if (self.memory.wdeg_blocks.len != 0) {
                const block = &self.memory.wdeg_blocks[variable / 64];
                if (cardinality != 1) {
                    // A shrinking candidate may now beat the previous block winner;
                    // zero could also indicate an empty domain that must be detected.
                    block.generation = 0;
                } else if (block.variable == variable) {
                    block.invalidateWinner();
                }
            }
        }
        if ((previous == 1) != (cardinality == 1)) {
            self.memory.candidates[variable / 64] ^= model.mask(variable);
            if (cardinality == 1) {
                const offset = self.model.variables.items[variable].offset;
                self.memory.assignment[variable] = if (bits == 0) std.math.maxInt(u32) else @intCast((word_index - offset) * 64 + @ctz(bits));
            }
        }
        return cardinality;
    }

    /// Internal pruning hook: bits must be a strict subset of the loaded word.
    /// Reserves undo capacity before mutation; false means search changed state/phase.
    pub fn change(self: *Solver, variable: u32, word_index: usize, old: u64, bits: u64) bool {
        if (self.frame_len > 0 and self.options.mode == .complete) {
            if (self.trail_len == self.memory.trail.len) {
                self.state = .resource_limit;
                self.limit_reason = 4;
                return false;
            }
            self.memory.trail[self.trail_len] = .{
                .word = word_index,
                .old = old,
                .variable = variable,
            };
            self.trail_len += 1;
            self.trail_peak = @max(self.trail_peak, self.trail_len);
        }
        self.memory.domains[word_index] = bits;
        const cardinality = self.updateCardinality(variable, word_index, old, bits, false);
        self.selection.became_singleton = cardinality == 1;
        self.selection.invalidate_neighbors = self.memory.degrees.len != 0 and self.selection.became_singleton;
        if (cardinality == 0) {
            self.contradiction();
            return false;
        }
        return true;
    }

    /// Internal propagator hook: backtrack, restart a greedy attempt, or report root UNSAT.
    pub fn contradiction(self: *Solver) void {
        @import("selection.zig").failure(self);
        if (self.frame_len == 0) {
            self.state = .unsat;
            return;
        }
        self.failures += 1;
        self.invalidateForUndo();
        if (self.options.mode == .greedy) {
            if (self.restarts == self.options.restarts) {
                self.state = if (self.options.restarts == 0) .attempt_failed else .limit_reached;
                self.limit_reason = 3;
                return;
            }
            self.restarts += 1;
            self.frame_len = 0;
            self.trail_len = 0;
            self.cursor = 0;
            self.variable = 0;
            self.domains_ready = false;
            self.root_all_supported = true;
            self.phase = .init_domains;
            return;
        }
        self.phase = .clear_queue;
    }

    inline fn invalidateForUndo(self: *Solver) void {
        // Each invalidation follows a distinct failure or solution-validation
        // tick, after initialization. The u64 work ceiling bounds the epoch.
        if (self.options.propagation != .ac3 or self.memory.count_cache.len != 0) {
            self.propagation.generation += 1;
        }
        // Stop caching degrees instead of wrapping the compact epoch.
        if (self.memory.degrees.len != 0 or self.memory.count_cache.len != 0) {
            self.selection.generation = @min(self.selection.generation + 1, @import("selection.zig").disabled_generation);
        }
    }

    inline fn tick(self: *Solver) void {
        const compiled = self.model;
        switch (self.phase) {
            inline .arc_singleton_find,
            .arc_singleton_prune,
            .arc_single_source,
            .arc_inverse_union,
            .arc_value,
            .arc_support,
            .init_propagation,
            .ac4_snapshot,
            .ac4_count_value,
            .ac4_count,
            .ac4_diff,
            .ac4_removed,
            .ac4_reverse,
            .ac4_decrement,
            .ac4_prune,
            => |phase| @import("propagation.zig").tick(self, phase),
            inline .select,
            .select_mrv_block,
            .select_wdeg_block,
            .select_wdeg_candidate,
            .select_degree,
            .select_scope,
            => |phase| {
                @import("selection.zig").tick(self, phase);
            },
            inline .count_scan, .count_dirty, .count_apply => |phase| {
                if (@import("config").count) {
                    @import("count.zig").tick(self, phase);
                } else {
                    unreachable;
                }
            },
            .validate_count => {
                if (@import("config").count) {
                    @import("count.zig").validate(self);
                } else {
                    self.state = .solved;
                }
            },
            inline .tie_draw,
            .value_sum,
            .random_high,
            .random_low,
            .value_pick,
            .decision,
            .apply_decision,
            .restore,
            => |phase| @import("search.zig").tick(self, phase),
            inline .restrict_start, .restrict_scan, .restrict_apply => |phase| {
                @import("reset.zig").tick(self, phase);
            },
            .init_domains => {
                if (self.cursor < compiled.domains.items.len) {
                    const variable = compiled.variables.items[self.variable];
                    const bits = compiled.domains.items[self.cursor];
                    self.memory.domains[self.cursor] = bits;
                    const first = self.cursor == variable.offset;
                    const previous = if (first) 0 else self.memory.cardinalities[self.variable];
                    const cardinality = previous + @popCount(bits);
                    self.memory.cardinalities[self.variable] = cardinality;
                    if (previous == 0 and cardinality == 1) {
                        self.memory.assignment[self.variable] = @intCast((self.cursor - variable.offset) * 64 + @ctz(bits));
                    }
                    self.cursor += 1;
                    if (first and self.variable % 64 == 0) {
                        const block = self.variable / 64;
                        self.memory.candidates[block] = std.math.maxInt(u64);
                        if (self.memory.mrv_blocks.len != 0) self.memory.mrv_blocks[block] = .{};
                        if (self.memory.wdeg_blocks.len != 0) self.memory.wdeg_blocks[block] = .{};
                    }
                    if (self.cursor == variable.offset + variable.words) {
                        self.root_all_supported = self.root_all_supported and cardinality > variable.safe_above;
                        if (self.memory.degrees.len != 0) self.memory.degrees[self.variable] = .{};
                        if (self.memory.mrv_blocks.len != 0) {
                            self.memory.mrv_blocks[self.variable / 64].consider(self.variable, cardinality);
                        }
                        if (cardinality == 1) {
                            self.memory.candidates[self.variable / 64] ^= model.mask(self.variable);
                        }
                        self.variable += 1;
                    }
                } else {
                    self.cursor = 0;
                    self.phase = .restrict_start;
                }
            },
            .clear_queue => {
                if (self.qhead == self.qtail) {
                    self.qhead = 0;
                    self.qtail = 0;
                    self.cursor = 0;
                    self.phase = .restore;
                } else {
                    _ = self.dequeue();
                }
            },
            .seed_weights => {
                if (self.cursor < self.memory.constraint_weights.len) {
                    self.memory.constraint_weights[self.cursor] = 1;
                    self.cursor += 1;
                } else {
                    self.selection.weights_ready = true;
                    self.cursor = 0;
                    self.phase = .seed_empty_queue;
                }
            },
            .seed_empty_queue => {
                if (self.cursor < self.memory.queued.len) {
                    self.memory.queued[self.cursor] = 0;
                    self.cursor += 1;
                } else {
                    self.phase = .next_task;
                }
            },
            .seed_queue => {
                // The FIFO has exactly one spare slot beyond the task count.
                if (self.cursor < self.memory.queue.len - 1) {
                    const task: u32 = @intCast(self.cursor);
                    const pair = task / 2;
                    self.cursor += 1;
                    if (task % 64 == 0) self.memory.queued[task / 64] = 0;
                    if (!@import("config").count or pair < compiled.binaries.items.len) {
                        if (self.memory.constraint_weights.len != 0 and !self.selection.weights_ready and task % 2 == 0) {
                            self.memory.constraint_weights[pair] = 1;
                        }
                        const binary = compiled.binaries.items[pair];
                        const target = if (task % 2 == 0) binary.y else binary.x;
                        const relation = compiled.relations.items[binary.relation];
                        const excluded = @import("propagation.zig").excludedBound(relation, task);
                        if (self.memory.cardinalities[target] > excluded) return;
                    } else {
                        self.memory.count_cache[task - compiled.binaries.items.len * 2] = .{};
                        if (self.memory.constraint_weights.len != 0 and !self.selection.weights_ready) {
                            self.memory.constraint_weights[task - compiled.binaries.items.len] = 1;
                        }
                    }
                    // Root seeding overwrites every flag, regardless of prior runs.
                    self.memory.queue[self.qtail] = task;
                    self.memory.queued[task / 64] |= model.mask(task);
                    self.qtail += 1;
                } else {
                    self.selection.weights_ready = true;
                    self.phase = .next_task;
                }
            },
            .next_task => {
                if (self.qhead == self.qtail) {
                    self.cursor = 0;
                    self.all_assigned = true;
                    self.best_card = std.math.maxInt(u32);
                    self.tie_count = 0;
                    self.phase = if (self.memory.wdeg_blocks.len != 0) .select_wdeg_block else .select;
                    return;
                }
                self.active = self.dequeue();
                const pair = self.active / 2;
                if (@import("config").count and pair >= compiled.binaries.items.len) {
                    @import("count.zig").begin(self, self.active - compiled.binaries.items.len * 2);
                    return;
                }

                const binary = compiled.binaries.items[pair];
                self.x = if (self.active % 2 == 0) binary.x else binary.y;
                self.y = if (self.active % 2 == 0) binary.y else binary.x;
                @import("propagation.zig").beginArc(self, binary.relation);
            },
            .schedule => {
                const incidence = self.cursor;
                const task = compiled.incidence[incidence];
                self.cursor += 1;
                if (self.cursor == self.schedule_end) self.phase = self.resume_phase;
                if (@import("config").count and task / 2 >= compiled.binaries.items.len) {
                    if (!@import("count.zig").markDirty(self, task, compiled.count_positions[incidence])) return;
                } else if (self.selection.invalidate_neighbors) {
                    @import("selection.zig").updateNeighbor(self, task);
                }
                self.enqueue(task);
            },
            .validate_values => {
                if (self.variable == compiled.variables.items.len) {
                    self.cursor = 0;
                    self.phase = .validate_binary;
                    return;
                }
                const variable = compiled.variables.items[self.variable];
                const bits = self.memory.domains[variable.offset + self.word];
                if (bits != 0) {
                    self.memory.assignment[self.variable] = @intCast(self.word * 64 + @ctz(bits));
                    self.variable += 1;
                    self.word = 0;
                } else {
                    self.word += 1;
                }
            },
            .validate_binary => {
                if (self.cursor == compiled.binaries.items.len) {
                    self.cursor = 0;
                    self.count_index = 0;
                    self.count_min = 0;
                    self.phase = .validate_count;
                    return;
                }
                const binary = compiled.binaries.items[self.cursor];
                const relation = compiled.relations.items[binary.relation];
                const x = self.memory.assignment[binary.x];
                const y = self.memory.assignment[binary.y];
                const row_words = compiled.variables.items[binary.y].words;
                if (relation.forward[@as(usize, x) * row_words + y / 64] & model.mask(y) == 0) {
                    self.state = .internal_error;
                }
                self.cursor += 1;
            },
        }
    }
};

test "resumable asymmetric propagation and honest fixed points" {
    var builder = model.Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(65, null);
    _ = try builder.addVariable(0, &.{ 0, 64 });
    _ = try builder.addVariable(0, &.{64});
    _ = try builder.addRelation(0, 0, &.{.{ 0, 64 }});
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();

    var total: u64 = 0;
    const quanta = [_]u64{
        1,
        7,
        10000,
    };
    for (quanta) |quantum| {
        const options = storage.Options{ .mode = .propagate };
        const buffer = try std.testing.allocator.alignedAlloc(
            u8,
            .@"16",
            try Solver.size(&compiled, options),
        );
        defer std.testing.allocator.free(buffer);
        const solver = try Solver.init(buffer, &compiled, options);
        while (solver.state == .running) _ = solver.step(quantum);

        try std.testing.expectEqual(State.solved, solver.state);
        try std.testing.expectEqualSlices(u32, &.{ 0, 64 }, solver.memory.assignment);
        if (total == 0) {
            total = solver.work;
        } else {
            try std.testing.expectEqual(total, solver.work);
        }
        try std.testing.expectEqual(@as(u64, 0), solver.step(1));
    }
}
