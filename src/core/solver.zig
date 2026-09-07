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
    init_cards,
    init_domains,
    clear_queue,
    seed_queue,
    next_task,
    arc_value,
    arc_support,
    schedule,
    select,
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
    count_prune_scan,
    count_apply,
    validate_count,
};

/// Borrows an immutable compiled model and a caller-owned workspace. Every cursor
/// needed to resume a primitive lives here; step performs no allocation or callbacks.
pub const Solver = struct {
    model: *const model.Model,
    options: storage.Options,
    memory: storage.Storage,
    state: State = .running,
    phase: Phase = .init_cards,

    // Count propagation scans classify one variable before pruning its domain.
    count_index: usize = 0,
    count_min: u32 = 0,
    count_max: u32 = 0,
    count_inside: bool = false,
    count_outside: bool = false,
    count_mode: u32 = 0,
    clear_next: Phase = .seed_queue,

    // MRV selection and weighted rejection sampling remain resumable across steps.
    best_variable: u32 = 0,
    best_card: u32 = std.math.maxInt(u32),
    tie_count: u32 = 0,
    weight_sum: u64 = 0,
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
    qlen: usize = 0,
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
        var used: u64 = 0;
        while (used < quantum and self.state == .running) {
            if (self.work == std.math.maxInt(u64) or
                (self.options.work_limit != 0 and self.work >= self.options.work_limit))
            {
                self.state = .limit_reached;
                self.limit_reason = 1;
                break;
            }
            self.tick();
            self.work += 1;
            used += 1;
        }
        return used;
    }

    /// Replaces root restrictions and restarts search. Inputs must not alias the workspace;
    /// invalid input or insufficient capacity leaves this solver unchanged.
    pub fn reset(self: *Solver, inputs: []const @import("reset.zig").Input, seed: u64) !void {
        return @import("reset.zig").reset(self, inputs, seed);
    }

    /// Call between steps on the owning thread. Reset is required to run again.
    pub fn cancel(self: *Solver) void {
        if (self.state == .running) self.state = .cancelled;
    }

    fn enqueue(self: *Solver, task: u32) void {
        if (self.memory.queued[task] != 0) return;
        std.debug.assert(self.qlen < self.memory.queue.len);
        self.memory.queue[(self.qhead + self.qlen) % self.memory.queue.len] = task;
        self.qlen += 1;
        self.memory.queued[task] = 1;
    }

    /// Internal propagator hook: schedule incidence entries one per subsequent tick.
    pub fn schedule(self: *Solver, variable: u32, resume_phase: Phase) void {
        self.resume_phase = resume_phase;
        self.cursor = self.model.offsets[variable];
        self.schedule_end = self.model.offsets[variable + 1];
        self.phase = .schedule;
    }

    /// Internal pruning hook: bits must be a subset of the current domain word.
    /// Reserves undo capacity before mutation; false means search changed state/phase.
    pub fn change(self: *Solver, variable: u32, word_index: usize, bits: u64) bool {
        const old = self.memory.domains[word_index];
        if (old == bits) return true;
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
        self.memory.cardinalities[variable] -= @popCount(old) - @popCount(bits);
        if (self.memory.cardinalities[variable] == 0) {
            self.contradiction();
            return false;
        }
        return true;
    }

    /// Internal propagator hook: backtrack, restart a greedy attempt, or report root UNSAT.
    pub fn contradiction(self: *Solver) void {
        if (self.frame_len == 0) {
            self.state = .unsat;
            return;
        }
        self.failures += 1;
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
            self.clear_next = .seed_queue;
            self.phase = .init_cards;
            return;
        }
        self.cursor = 0;
        self.clear_next = .restore;
        self.phase = .clear_queue;
    }
    fn tick(self: *Solver) void {
        const compiled = self.model;
        switch (self.phase) {
            .count_scan, .count_prune_scan, .count_apply => {
                if (@import("config").count) {
                    @import("count.zig").tick(self);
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
            .tie_draw,
            .value_sum,
            .random_high,
            .random_low,
            .value_pick,
            .decision,
            .apply_decision,
            .restore,
            => @import("search.zig").tick(self),
            .restrict_start, .restrict_scan, .restrict_apply => @import("reset.zig").tick(self),
            .init_cards => {
                if (self.cursor < compiled.variables.items.len) {
                    self.memory.cardinalities[self.cursor] = 0;
                    self.cursor += 1;
                } else {
                    self.cursor = 0;
                    self.variable = 0;
                    self.phase = .init_domains;
                }
            },
            .init_domains => {
                if (self.cursor < compiled.domains.items.len) {
                    const variable = compiled.variables.items[self.variable];
                    if (self.cursor == variable.offset + variable.words) {
                        self.variable += 1;
                        return;
                    }
                    const bits = compiled.domains.items[self.cursor];
                    self.memory.domains[self.cursor] = bits;
                    self.memory.cardinalities[self.variable] += @popCount(bits);
                    self.cursor += 1;
                } else {
                    self.cursor = 0;
                    self.phase = .restrict_start;
                }
            },
            .clear_queue => {
                if (self.cursor < self.memory.queued.len) {
                    self.memory.queued[self.cursor] = 0;
                    self.cursor += 1;
                } else {
                    self.qhead = 0;
                    self.qlen = 0;
                    self.cursor = 0;
                    self.phase = self.clear_next;
                }
            },
            .seed_queue => {
                if (self.cursor < compiled.tasks()) {
                    self.enqueue(@intCast(self.cursor));
                    self.cursor += 1;
                } else {
                    self.phase = .next_task;
                }
            },
            .next_task => {
                if (self.qlen == 0) {
                    self.cursor = 0;
                    self.all_assigned = true;
                    self.best_card = std.math.maxInt(u32);
                    self.tie_count = 0;
                    self.phase = .select;
                    return;
                }
                self.active = self.memory.queue[self.qhead];
                self.qhead = (self.qhead + 1) % self.memory.queue.len;
                self.qlen -= 1;
                self.memory.queued[self.active] = 0;
                if (self.active >= compiled.binaries.items.len * 2) {
                    self.count_index = 0;
                    self.count_min = 0;
                    self.count_max = 0;
                    self.word = 0;
                    self.count_inside = false;
                    self.count_outside = false;
                    self.phase = .count_scan;
                    return;
                }

                const binary = compiled.binaries.items[self.active / 2];
                self.x = if (self.active % 2 == 0) binary.x else binary.y;
                self.y = if (self.active % 2 == 0) binary.y else binary.x;
                self.value = 0;
                self.phase = .arc_value;
            },
            .arc_value => {
                const variable = compiled.variables.items[self.x];
                if (self.value >= compiled.universes.items[variable.universe].size) {
                    self.phase = .next_task;
                    return;
                }
                const bits = self.memory.domains[variable.offset + self.value / 64];
                if (bits & model.mask(self.value) == 0) {
                    self.value += 1;
                    return;
                }
                self.word = 0;
                self.phase = .arc_support;
            },
            .arc_support => {
                const target = compiled.variables.items[self.y];
                const relation = compiled.relations.items[
                    compiled.binaries.items[self.active / 2].relation
                ];
                const rows = if (self.active % 2 == 0) relation.forward else relation.reverse;
                if (self.word < target.words) {
                    const allowed = rows[@as(usize, self.value) * target.words + self.word];
                    const supported = allowed & self.memory.domains[target.offset + self.word] != 0;
                    self.word += 1;
                    if (supported) {
                        self.value += 1;
                        self.phase = .arc_value;
                    }
                } else {
                    const source = compiled.variables.items[self.x];
                    const word_index = source.offset + self.value / 64;
                    const bits = self.memory.domains[word_index] & ~model.mask(self.value);
                    self.value += 1;
                    if (self.change(self.x, word_index, bits)) self.schedule(self.x, .arc_value);
                }
            },
            .schedule => {
                if (self.cursor < self.schedule_end) {
                    self.enqueue(compiled.incidence[self.cursor]);
                    self.cursor += 1;
                } else {
                    self.phase = self.resume_phase;
                }
            },
            .select => {
                if (self.cursor < compiled.variables.items.len) {
                    const cardinality = self.memory.cardinalities[self.cursor];
                    self.cursor += 1;
                    if (cardinality == 0) {
                        self.contradiction();
                        return;
                    }
                    if (cardinality != 1) {
                        self.all_assigned = false;
                        if (cardinality < self.best_card) {
                            self.best_card = cardinality;
                            self.best_variable = @intCast(self.cursor - 1);
                            self.tie_count = 1;
                        } else if (cardinality == self.best_card) {
                            self.tie_count += 1;
                            if (self.options.random_ties) self.phase = .tie_draw;
                        }
                    }
                } else if (!self.all_assigned) {
                    if (self.options.mode == .propagate) {
                        self.state = .stable;
                    } else {
                        self.value = 0;
                        self.weight_sum = 0;
                        self.phase = .value_sum;
                    }
                } else {
                    self.variable = 0;
                    self.word = 0;
                    self.phase = .validate_values;
                }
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
                const row_words = model.words(compiled.universes.items[relation.y].size);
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
