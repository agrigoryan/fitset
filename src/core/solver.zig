const std = @import("std");
const md = @import("model.zig");
const st = @import("storage.zig");
const Rng = @import("rng.zig").Rng;
pub const State = enum(u32) { running, stable, solved, unsat, attempt_failed, limit_reached, resource_limit, cancelled, internal_error };
pub const Phase = enum { init_cards, init_domains, clear_queue, seed_queue, next_task, arc_value, arc_support, schedule, select, validate_values, validate_binary, tie_draw, value_sum, random_high, random_low, value_pick, decision, apply_decision, restore, restrict_start, restrict_scan, restrict_apply, count_scan, count_prune_scan, count_apply, validate_count };
pub const Solver = struct {
    model: *const md.Model,
    options: st.Options,
    memory: st.Storage,
    state: State = .running,
    phase: Phase = .init_cards,
    count_index: usize = 0,
    count_min: u32 = 0,
    count_max: u32 = 0,
    count_inside: bool = false,
    count_outside: bool = false,
    count_mode: u32 = 0,
    clear_next: Phase = .seed_queue,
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
    pub fn size(m: *const md.Model, o: st.Options) !usize {
        var l = st.Layout{};
        _ = try l.take(Solver, 1);
        _ = try st.Storage.layout(&l, m, o);
        return l.offset;
    }
    pub fn init(buffer: []align(16) u8, m: *const md.Model, o: st.Options) !*Solver {
        if (buffer.len < try size(m, o)) return error.BufferTooSmall;
        var l = st.Layout{ .buffer = buffer };
        const self = &(try l.take(Solver, 1))[0];
        const memory = try st.Storage.layout(&l, m, o);
        self.* = .{ .model = m, .options = o, .memory = memory, .rng = Rng.init(o.seed) };
        return self;
    }
    pub fn step(s: *Solver, quantum: u64) u64 {
        var used: u64 = 0;
        while (used < quantum and s.state == .running) {
            if (s.work == std.math.maxInt(u64) or (s.options.work_limit != 0 and s.work >= s.options.work_limit)) {
                s.state = .limit_reached;
                s.limit_reason = 1;
                break;
            }
            s.tick();
            s.work += 1;
            used += 1;
        }
        return used;
    }
    pub fn reset(s: *Solver, inputs: []const @import("reset.zig").Input, seed: u64) !void {
        return @import("reset.zig").reset(s, inputs, seed);
    }
    pub fn cancel(s: *Solver) void {
        if (s.state == .running) s.state = .cancelled;
    }
    fn enqueue(s: *Solver, t: u32) void {
        if (s.memory.queued[t] != 0) return;
        std.debug.assert(s.qlen < s.memory.queue.len);
        s.memory.queue[(s.qhead + s.qlen) % s.memory.queue.len] = t;
        s.qlen += 1;
        s.memory.queued[t] = 1;
    }
    pub fn schedule(s: *Solver, v: u32, resume_phase: Phase) void {
        s.resume_phase = resume_phase;
        s.cursor = s.model.offsets[v];
        s.schedule_end = s.model.offsets[v + 1];
        s.phase = .schedule;
    }
    pub fn change(s: *Solver, v: u32, w: usize, bits: u64) bool {
        const old = s.memory.domains[w];
        if (old == bits) return true;
        if (s.frame_len > 0 and s.options.mode == .complete) {
            if (s.trail_len == s.memory.trail.len) {
                s.state = .resource_limit;
                s.limit_reason = 4;
                return false;
            }
            s.memory.trail[s.trail_len] = .{ .word = w, .old = old, .variable = v };
            s.trail_len += 1;
            s.trail_peak = @max(s.trail_peak, s.trail_len);
        }
        s.memory.domains[w] = bits;
        s.memory.cardinalities[v] -= @popCount(old) - @popCount(bits);
        if (s.memory.cardinalities[v] == 0) {
            s.contradiction();
            return false;
        }
        return true;
    }
    pub fn contradiction(s: *Solver) void {
        if (s.frame_len == 0) {
            s.state = .unsat;
            return;
        }
        s.failures += 1;
        if (s.options.mode == .greedy) {
            if (s.restarts == s.options.restarts) {
                s.state = if (s.options.restarts == 0) .attempt_failed else .limit_reached;
                s.limit_reason = 3;
                return;
            }
            s.restarts += 1;
            s.frame_len = 0;
            s.trail_len = 0;
            s.cursor = 0;
            s.variable = 0;
            s.domains_ready = false;
            s.clear_next = .seed_queue;
            s.phase = .init_cards;
            return;
        }
        s.cursor = 0;
        s.clear_next = .restore;
        s.phase = .clear_queue;
    }
    fn tick(s: *Solver) void {
        const m = s.model;
        switch (s.phase) {
            .count_scan, .count_prune_scan, .count_apply => if (@import("config").count) @import("count.zig").tick(s) else unreachable,
            .validate_count => if (@import("config").count) @import("count.zig").validate(s) else {
                s.state = .solved;
            },
            .tie_draw, .value_sum, .random_high, .random_low, .value_pick, .decision, .apply_decision, .restore => @import("search.zig").tick(s),
            .restrict_start, .restrict_scan, .restrict_apply => @import("reset.zig").tick(s),
            .init_cards => {
                if (s.cursor < m.variables.items.len) {
                    s.memory.cardinalities[s.cursor] = 0;
                    s.cursor += 1;
                } else {
                    s.cursor = 0;
                    s.variable = 0;
                    s.phase = .init_domains;
                }
            },
            .init_domains => {
                if (s.cursor < m.domains.items.len) {
                    const v = m.variables.items[s.variable];
                    if (s.cursor == v.offset + v.words) {
                        s.variable += 1;
                        return;
                    }
                    const bits = m.domains.items[s.cursor];
                    s.memory.domains[s.cursor] = bits;
                    s.memory.cardinalities[s.variable] += @popCount(bits);
                    s.cursor += 1;
                } else {
                    s.cursor = 0;
                    s.phase = .restrict_start;
                }
            },
            .clear_queue => {
                if (s.cursor < s.memory.queued.len) {
                    s.memory.queued[s.cursor] = 0;
                    s.cursor += 1;
                } else {
                    s.qhead = 0;
                    s.qlen = 0;
                    s.cursor = 0;
                    s.phase = s.clear_next;
                }
            },
            .seed_queue => {
                if (s.cursor < m.tasks()) {
                    s.enqueue(@intCast(s.cursor));
                    s.cursor += 1;
                } else s.phase = .next_task;
            },
            .next_task => {
                if (s.qlen == 0) {
                    s.cursor = 0;
                    s.all_assigned = true;
                    s.best_card = std.math.maxInt(u32);
                    s.tie_count = 0;
                    s.phase = .select;
                    return;
                }
                s.active = s.memory.queue[s.qhead];
                s.qhead = (s.qhead + 1) % s.memory.queue.len;
                s.qlen -= 1;
                s.memory.queued[s.active] = 0;
                if (s.active >= m.binaries.items.len * 2) {
                    s.count_index = 0;
                    s.count_min = 0;
                    s.count_max = 0;
                    s.word = 0;
                    s.count_inside = false;
                    s.count_outside = false;
                    s.phase = .count_scan;
                    return;
                }
                const b = m.binaries.items[s.active / 2];
                s.x = if (s.active % 2 == 0) b.x else b.y;
                s.y = if (s.active % 2 == 0) b.y else b.x;
                s.value = 0;
                s.phase = .arc_value;
            },
            .arc_value => {
                const v = m.variables.items[s.x];
                if (s.value >= m.universes.items[v.universe].size) {
                    s.phase = .next_task;
                    return;
                }
                if (s.memory.domains[v.offset + s.value / 64] & md.mask(s.value) == 0) {
                    s.value += 1;
                    return;
                }
                s.word = 0;
                s.phase = .arc_support;
            },
            .arc_support => {
                const y = m.variables.items[s.y];
                const r = m.relations.items[m.binaries.items[s.active / 2].relation];
                const row = if (s.active % 2 == 0) r.forward else r.reverse;
                if (s.word < y.words) {
                    const supported = row[@as(usize, s.value) * y.words + s.word] & s.memory.domains[y.offset + s.word] != 0;
                    s.word += 1;
                    if (supported) {
                        s.value += 1;
                        s.phase = .arc_value;
                    }
                } else {
                    const x = m.variables.items[s.x];
                    const w = x.offset + s.value / 64;
                    const bits = s.memory.domains[w] & ~md.mask(s.value);
                    s.value += 1;
                    if (s.change(s.x, w, bits)) s.schedule(s.x, .arc_value);
                }
            },
            .schedule => {
                if (s.cursor < s.schedule_end) {
                    s.enqueue(m.incidence[s.cursor]);
                    s.cursor += 1;
                } else s.phase = s.resume_phase;
            },
            .select => {
                if (s.cursor < m.variables.items.len) {
                    const card = s.memory.cardinalities[s.cursor];
                    s.cursor += 1;
                    if (card == 0) {
                        s.contradiction();
                        return;
                    }
                    if (card != 1) {
                        s.all_assigned = false;
                        if (card < s.best_card) {
                            s.best_card = card;
                            s.best_variable = @intCast(s.cursor - 1);
                            s.tie_count = 1;
                        } else if (card == s.best_card) {
                            s.tie_count += 1;
                            if (s.options.random_ties) s.phase = .tie_draw;
                        }
                    }
                } else if (!s.all_assigned) {
                    if (s.options.mode == .propagate) s.state = .stable else {
                        s.value = 0;
                        s.weight_sum = 0;
                        s.phase = .value_sum;
                    }
                } else {
                    s.variable = 0;
                    s.word = 0;
                    s.phase = .validate_values;
                }
            },
            .validate_values => {
                if (s.variable == m.variables.items.len) {
                    s.cursor = 0;
                    s.phase = .validate_binary;
                    return;
                }
                const v = m.variables.items[s.variable];
                const bits = s.memory.domains[v.offset + s.word];
                if (bits != 0) {
                    s.memory.assignment[s.variable] = @intCast(s.word * 64 + @ctz(bits));
                    s.variable += 1;
                    s.word = 0;
                } else s.word += 1;
            },
            .validate_binary => {
                if (s.cursor == m.binaries.items.len) {
                    s.cursor = 0;
                    s.count_index = 0;
                    s.count_min = 0;
                    s.phase = .validate_count;
                    return;
                }
                const b = m.binaries.items[s.cursor];
                const r = m.relations.items[b.relation];
                const x = s.memory.assignment[b.x];
                const y = s.memory.assignment[b.y];
                const rowwords = md.words(m.universes.items[r.y].size);
                if (r.forward[@as(usize, x) * rowwords + y / 64] & md.mask(y) == 0) s.state = .internal_error;
                s.cursor += 1;
            },
        }
    }
};
test "resumable asymmetric propagation and honest fixed points" {
    var b = md.Model.init(std.testing.allocator);
    defer b.deinit();
    _ = try b.addUniverse(65, null);
    _ = try b.addVariable(0, &.{ 0, 64 });
    _ = try b.addVariable(0, &.{64});
    _ = try b.addRelation(0, 0, &.{.{ 0, 64 }});
    try b.addBinary(0, 1, 0);
    var m = try b.compile();
    defer m.deinit();
    var total: u64 = 0;
    for ([_]u64{ 1, 7, 10000 }) |q| {
        const o = st.Options{ .mode = .propagate };
        const buf = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&m, o));
        defer std.testing.allocator.free(buf);
        const s = try Solver.init(buf, &m, o);
        while (s.state == .running) _ = s.step(q);
        try std.testing.expectEqual(State.solved, s.state);
        try std.testing.expectEqualSlices(u32, &.{ 0, 64 }, s.memory.assignment);
        if (total == 0) total = s.work else try std.testing.expectEqual(total, s.work);
        try std.testing.expectEqual(@as(u64, 0), s.step(1));
    }
}
