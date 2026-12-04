const std = @import("std");
const Model = @import("model.zig").Model;
const Solver = @import("solver.zig").Solver;
const State = @import("solver.zig").State;
const Options = @import("storage.zig").Options;
const Policy = @import("propagation.zig").Policy;
const Input = @import("reset.zig").Input;
const testing = std.testing;
const allocator = testing.allocator;
const policies = [_]Policy{ .ac3, .cached, .ac4 };
const small_options = Options{
    .trail_capacity = 64,
    .frame_capacity = 32,
    .restriction_capacity = 2,
    .value_capacity = 6,
};

const Workspace = struct {
    bytes: []align(16) u8,
    solver: *Solver,

    fn init(model: *const Model, options: Options) !Workspace {
        const bytes = try allocator.alignedAlloc(u8, .@"16", try Solver.size(model, options));
        errdefer allocator.free(bytes);
        return .{ .bytes = bytes, .solver = try Solver.init(bytes, model, options) };
    }

    fn deinit(self: Workspace) void {
        allocator.free(self.bytes);
    }
};

const Stats = struct {
    work: u64,
    decisions: u64,
    failures: u64,
    restarts: u32,
    limit_reason: u32,

    fn read(solver: *const Solver) Stats {
        return .{
            .work = solver.work,
            .decisions = solver.decisions,
            .failures = solver.failures,
            .restarts = solver.restarts,
            .limit_reason = solver.limit_reason,
        };
    }
};

fn finish(solver: *Solver, quantum: u64) !void {
    while (solver.state == .running) {
        const before = solver.work;
        const used = solver.step(quantum);
        try testing.expect(used <= quantum and (used != 0 or solver.state != .running));
        try testing.expectEqual(before + used, solver.work);
        try testing.expect(solver.work < 20_000_000);
    }
}

fn rejectNext(solver: *Solver) !void {
    const state = solver.state;
    const phase = solver.phase;
    const before = Stats.read(solver);
    try testing.expectError(error.BadState, solver.next());
    try testing.expectEqual(state, solver.state);
    try testing.expectEqual(phase, solver.phase);
    try testing.expectEqual(before, Stats.read(solver));
}

fn advance(solver: *Solver) !void {
    const before = Stats.read(solver);
    const trail = solver.trail_len;
    const frames = solver.frame_len;
    const rng = solver.rng.state;
    try testing.expectEqual(@as(u64, 0), solver.step(1));
    try solver.next();
    try testing.expectEqual(if (frames == 0) State.unsat else State.running, solver.state);
    try testing.expectEqual(before, Stats.read(solver));
    try testing.expectEqual(rng, solver.rng.state);
    try testing.expectEqual(trail, solver.trail_len);
    try testing.expectEqual(frames, solver.frame_len);
    try testing.expectEqual(@as(u64, 0), solver.step(0));
    try testing.expectEqual(if (frames == 0) State.unsat else State.running, solver.state);
    try rejectNext(solver);
}

const Set = std.AutoHashMap(u64, void);
const Leaf = struct { key: u64, stats: Stats };
const Trace = struct {
    leaves: std.ArrayList(Leaf) = .empty,
    exhausted: ?Stats = null,

    fn deinit(self: *Trace) void {
        self.leaves.deinit(allocator);
    }

    fn expectSame(self: Trace, other: Trace) !void {
        try testing.expectEqualDeep(self.leaves.items, other.leaves.items);
        try testing.expectEqual(self.exhausted, other.exhausted);
    }
};

fn pack(values: []const u32, bits: u4) !u64 {
    var key: u64 = 0;
    for (values, 0..) |value, i| {
        try testing.expect(value < @as(u32, 1) << bits);
        key |= @as(u64, value) << @intCast(i * @as(usize, bits));
    }
    return key;
}

// A bounded caller probes one more leaf after filling its output, so an exact
// fit can be distinguished from truncation. An unbounded caller proves exhaustion.
fn enumerate(solver: *Solver, expected: *const Set, quantum: u64, bits: u4, cap: ?usize) !Trace {
    var trace: Trace = .{};
    errdefer trace.deinit();
    var seen = Set.init(allocator);
    defer seen.deinit();
    while (true) {
        try finish(solver, quantum);
        if (solver.state == .unsat) {
            try testing.expectEqual(expected.count(), seen.count());
            try testing.expectEqual(@as(u64, 0), solver.step(quantum));
            try rejectNext(solver);
            trace.exhausted = Stats.read(solver);
            return trace;
        }
        try testing.expectEqual(State.solved, solver.state);
        const key = try pack(solver.memory.assignment, bits);
        errdefer std.debug.print("leaf {d}: assignment={any}\n", .{ trace.leaves.items.len, solver.memory.assignment });
        try testing.expect(expected.contains(key));
        try testing.expect(!(try seen.getOrPut(key)).found_existing);
        try trace.leaves.append(allocator, .{ .key = key, .stats = Stats.read(solver) });
        if (cap) |max| {
            if (trace.leaves.items.len > max) return trace;
        }
        try advance(solver);
    }
}

const Grid = struct {
    side: usize,
    domains: [25]u3 = @splat(0b111),
    rows: [5][3]u8 = @splat(@splat(0)),
    cols: [5][3]u8 = @splat(@splat(0)),
    counts_per_value: bool = false,

    fn compile(self: Grid) !Model {
        var builder = Model.init(allocator);
        defer builder.deinit();
        _ = try builder.addUniverse(3, &.{ 1, 3, 2 });
        for (self.domains[0 .. self.side * self.side]) |domain| {
            var values: [3]u32 = undefined;
            var len: usize = 0;
            for (0..3) |v| {
                if (domain & bit(v) == 0) continue;
                values[len] = @intCast(v);
                len += 1;
            }
            _ = try builder.addVariable(0, values[0..len]);
        }
        for (0..self.side) |line| {
            var row: [5]u32 = undefined;
            var col: [5]u32 = undefined;
            for (0..self.side) |pos| {
                row[pos] = @intCast(line * self.side + pos);
                col[pos] = @intCast(pos * self.side + line);
            }
            for ([_][]const u32{ row[0..self.side], col[0..self.side] }, [_][3]u8{ self.rows[line], self.cols[line] }) |scope, quota| {
                if (self.counts_per_value) {
                    for (quota, 0..) |n, value| try builder.addCount(0, scope, &.{@intCast(value)}, n, n);
                } else {
                    // Overlapping member sets also encode the same histogram.
                    try builder.addCount(0, scope, &.{0}, quota[0], quota[0]);
                    try builder.addCount(0, scope, &.{ 0, 1 }, quota[0] + quota[1], quota[0] + quota[1]);
                }
            }
        }
        return builder.compile();
    }

    fn restricted(self: Grid, inputs: []const Input) Grid {
        var result = self;
        for (inputs) |input| {
            var mask: u3 = 0;
            for (input.values) |value| mask |= bit(value);
            result.domains[input.variable] &= mask;
        }
        return result;
    }

    fn bit(value: usize) u3 {
        return @as(u3, 1) << @as(u2, @intCast(value));
    }

    // Enumerate all 3^side words, matching the full three-value histogram.
    // At side 5 a fixed histogram has at most 5!/(2!2!) = 30 permutations.
    const Line = struct { words: [30]u16 = undefined, len: u5 = 0 };

    fn candidates(self: Grid, line: usize, column: bool) Line {
        var result: Line = .{};
        const quota = if (column) self.cols[line] else self.rows[line];
        const num_words = [_]usize{ 1, 3, 9, 27, 81, 243 };
        words: for (0..num_words[self.side]) |word| {
            var digits = word;
            var key: u16 = 0;
            var counts: [3]u8 = @splat(0);
            for (0..self.side) |pos| {
                const v = digits % 3;
                digits /= 3;
                const cell = if (column) pos * self.side + line else line * self.side + pos;
                if (self.domains[cell] & bit(v) == 0) continue :words;
                counts[v] += 1;
                key |= @as(u16, @intCast(v)) << @as(u4, @intCast(2 * pos));
            }
            if (!std.mem.eql(u8, &counts, &quota)) continue;
            result.words[result.len] = key;
            result.len += 1;
        }
        return result;
    }

    const ColumnMasks = [5][5][3]u32;

    fn matchRows(side: usize, rows: []const Line, masks: *const ColumnMasks, possible: [5]u32, row: usize, key: u64, out: *Set) !void {
        if (row == side) {
            try out.put(key, {});
            return;
        }
        words: for (rows[row].words[0..rows[row].len]) |word| {
            var next = possible;
            for (0..side) |col| {
                const value = (word >> @as(u4, @intCast(2 * col))) & 3;
                next[col] &= masks[col][row][value];
                if (next[col] == 0) continue :words;
            }
            try matchRows(side, rows, masks, next, row + 1, key | (@as(u64, word) << @as(u6, @intCast(2 * side * row))), out);
        }
    }

    fn oracle(self: Grid) !Set {
        var expected = Set.init(allocator);
        errdefer expected.deinit();
        var rows: [5]Line = undefined;
        var masks: ColumnMasks = @splat(@splat(@splat(0)));
        var possible: [5]u32 = @splat(0);
        for (0..self.side) |line| {
            rows[line] = self.candidates(line, false);
            const col = self.candidates(line, true);
            if (rows[line].len == 0 or col.len == 0) return expected;
            possible[line] = (@as(u32, 1) << col.len) - 1;
            for (col.words[0..col.len], 0..) |word, index| {
                for (0..self.side) |row| {
                    const value = (word >> @as(u4, @intCast(2 * row))) & 3;
                    masks[line][row][value] |= @as(u32, 1) << @as(u5, @intCast(index));
                }
            }
        }
        try matchRows(self.side, rows[0..self.side], &masks, possible, 0, 0, &expected);
        return expected;
    }
};

fn randomGrid(side: usize, variant: usize, random: std.Random, witness: *[25]u32) Grid {
    var grid = Grid{ .side = side };
    for (grid.domains[0 .. side * side], 0..) |*domain, i| {
        const value = random.intRangeLessThan(u32, 0, 3);
        witness[i] = value;
        grid.rows[i / side][value] += 1;
        grid.cols[i % side][value] += 1;
        // Give a mix of pinned, two-value and unrestricted cells.
        domain.* = switch (random.intRangeLessThan(u8, 0, 8)) {
            0 => Grid.bit(value),
            1, 2 => Grid.bit(value) | Grid.bit((value + 1) % 3),
            3 => Grid.bit(value) | Grid.bit((value + 2) % 3),
            else => 0b111,
        };
    }
    const col = random.uintLessThan(usize, side);
    switch (variant) {
        0, 1 => {}, // The witness remains valid.
        2 => { // Perturb one line; its histogram still sums to the width.
            const v = witness[col];
            grid.cols[col][v] -= 1;
            grid.cols[col][(v + 1) % 3] += 1;
        },
        3 => { // Preserve global colour totals, but not necessarily feasibility.
            const other = (col + random.intRangeLessThan(usize, 1, side)) % side;
            std.mem.swap([3]u8, &grid.cols[col], &grid.cols[other]);
        },
        else => unreachable,
    }
    return grid;
}

test "enumeration matches independent row and column candidates on 2048 ternary grids" {
    if (!@import("config").count) return error.SkipZigTest;
    var prng = std.Random.DefaultPrng.init(0xc5f2_6a43_8b19_d0e7);
    const random = prng.random();
    for ([_]usize{ 3, 4 }) |side| {
        var balanced_unsat: usize = 0;
        var multiple: usize = 0;
        var changed_by_reset: usize = 0;
        for (0..1024) |case| {
            const variant = case % 4;
            var witness: [25]u32 = undefined;
            const grid = randomGrid(side, variant, random, &witness);
            const seed = random.int(u64);
            errdefer std.debug.print("enumeration: side={d} case={d} seed={x} grid={any}\n", .{ side, case, seed, grid });
            var compiled = try grid.compile();
            defer compiled.deinit();
            var expected = try grid.oracle();
            defer expected.deinit();
            if (variant < 2) try testing.expect(expected.count() != 0);
            if (variant == 2) try testing.expectEqual(@as(usize, 0), expected.count());
            if (variant == 3 and expected.count() == 0) balanced_unsat += 1;
            if (expected.count() > 1) multiple += 1;

            const pos = random.uintLessThan(u32, @intCast(side * side));
            const other = (pos + 1) % @as(u32, @intCast(side * side));
            const pin = [_]u32{(witness[pos] + @intFromBool(variant != 0)) % 3};
            const allowed = [_]u32{ witness[other], (witness[other] + 1) % 3 };
            const pins = [_]Input{ .{ .variable = pos, .values = &pin }, .{ .variable = other, .values = &allowed } };
            const check_reset = case % 8 < 2;
            var restricted = if (check_reset) try grid.restricted(&pins).oracle() else Set.init(allocator);
            defer restricted.deinit();
            if (check_reset and restricted.count() != expected.count()) changed_by_reset += 1;

            for (policies) |policy| {
                if (!@import("config").advanced_propagation and policy != .ac3) continue;
                errdefer std.debug.print("propagation policy: {s}\n", .{@tagName(policy)});
                var options = small_options;
                options.propagation = policy;
                options.seed = seed;
                options.random_ties = case & 4 != 0;
                options.weighted = case & 8 != 0;
                options.variable_order = if (case & 16 == 0) .mrv else .dom_wdeg;
                options.last_conflict = options.variable_order == .dom_wdeg;
                const workspace = try Workspace.init(&compiled, options);
                defer workspace.deinit();
                const solver = workspace.solver;
                var baseline = try enumerate(solver, &expected, 257, 2, null);
                defer baseline.deinit();

                if (check_reset) {
                    try solver.reset(&pins, seed);
                    var pinned = try enumerate(solver, &restricted, 23, 2, null);
                    defer pinned.deinit();
                }
                if (case % 17 == 0) {
                    // Reset drops any pins; a one-tick quantum must preserve the
                    // ordered leaves and cumulative counters, not just the set.
                    try solver.reset(&.{}, seed);
                    var sliced = try enumerate(solver, &expected, 1, 2, null);
                    defer sliced.deinit();
                    try baseline.expectSame(sliced);
                }
            }
        }
        try testing.expect(balanced_unsat >= 32);
        try testing.expect(multiple >= 32);
        try testing.expect(changed_by_reset >= 32);
    }
}

fn tidepool(rows: [5][]const u8) Grid {
    var grid: Grid = .{ .side = 5, .rows = @splat(.{ 1, 1, 3 }), .cols = @splat(.{ 1, 1, 3 }) };
    for (rows, 0..) |row, r| {
        std.debug.assert(row.len == 5);
        for (row, 0..) |cell, c| {
            grid.domains[r * 5 + c] = switch (cell) {
                '.' => 0b111,
                '0'...'2' => Grid.bit(cell - '0'),
                'a'...'c' => ~Grid.bit(cell - 'a'),
                else => unreachable,
            };
        }
    }
    return grid;
}

test "5x5 enumeration distinguishes exhaustion from capped output with reset pins" {
    if (!@import("config").count) return error.SkipZigTest;
    const fixtures = [_]struct { rows: [5][]const u8, count: usize, cap: usize, hist: [3]u8 = .{ 1, 1, 3 } }{
        .{ .rows = .{ "2..1.", "..b0.", "22..a", "2...0", "..b.." }, .count = 1, .cap = 96 },
        .{ .rows = .{ ".1...", "..12a", "....2", "..a..", "b...2" }, .count = 5, .cap = 96 },
        .{ .rows = .{ ".....", "..a..", "....c", "c..0.", "b...." }, .count = 96, .cap = 96 },
        .{ .rows = .{ "c..2.", "....a", "b....", "aa20.", ".b..a" }, .count = 97, .cap = 96 },
        .{ .rows = .{ ".....", "a....", "1b...", "..bb.", ".2..." }, .count = 258, .cap = 256 },
        .{ .rows = @splat("....."), .count = 25920, .cap = 4096, .hist = .{ 2, 2, 1 } },
    };
    for (fixtures) |fixture| {
        errdefer std.debug.print("5x5 fixture: {any}\n", .{fixture.rows});
        var grid = tidepool(fixture.rows);
        grid.rows = @splat(fixture.hist);
        grid.cols = @splat(fixture.hist);
        grid.counts_per_value = true;
        var expected = try grid.oracle();
        defer expected.deinit();
        try testing.expectEqual(fixture.count, expected.count());

        // Pass the clue subsets via reset, leaving the compiled domains full.
        var inputs: [25]Input = undefined;
        var values: [25][3]u32 = undefined;
        var input_count: usize = 0;
        for (&grid.domains, 0..) |*domain, i| {
            if (domain.* == 0b111) continue;
            var len: usize = 0;
            for (0..3) |v| {
                if (domain.* & Grid.bit(v) == 0) continue;
                values[input_count][len] = @intCast(v);
                len += 1;
            }
            inputs[input_count] = .{ .variable = @intCast(i), .values = values[input_count][0..len] };
            input_count += 1;
            domain.* = 0b111;
        }
        const pins = inputs[0..input_count];
        var compiled = try grid.compile();
        defer compiled.deinit();
        for (policies) |policy| {
            if (!@import("config").advanced_propagation and policy != .ac3) continue;
            var options = small_options;
            options.propagation = policy;
            options.variable_order = .dom_wdeg;
            options.last_conflict = true;
            options.restriction_capacity = @intCast(pins.len);
            options.value_capacity = @intCast(3 * pins.len);
            const workspace = try Workspace.init(&compiled, options);
            defer workspace.deinit();
            const solver = workspace.solver;
            try solver.reset(pins, options.seed);
            var paged = try enumerate(solver, &expected, 31, 2, fixture.cap);
            defer paged.deinit();
            try testing.expectEqual(@min(fixture.count, fixture.cap + 1), paged.leaves.items.len);
            try testing.expectEqual(fixture.count <= fixture.cap, paged.exhausted != null);
            try solver.reset(pins, options.seed);
            const other_cap: ?usize = if (fixture.cap == 4096) fixture.cap else null;
            var full = try enumerate(solver, &expected, 4096, 2, other_cap);
            defer full.deinit();
            try testing.expectEqual(other_cap == null, full.exhausted != null);
            try testing.expectEqualDeep(full.leaves.items[0..paged.leaves.items.len], paged.leaves.items);
            if (paged.exhausted != null) try testing.expectEqual(full.exhausted, paged.exhausted);
        }
    }
}

test "enumeration restores multiword binary domains under every propagation policy" {
    const live = [_]u32{ 0, 1, 64, 65, 128, 129 };
    var builder = Model.init(allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(130, null);
    for (0..3) |_| _ = try builder.addVariable(0, &live);
    var pairs: std.ArrayList([2]u32) = .empty;
    defer pairs.deinit(allocator);
    for (live) |x| for (live) |y| {
        if (x / 64 != y / 64) try pairs.append(allocator, .{ x, y });
    };
    const relation = try builder.addRelation(0, 0, pairs.items);
    try builder.addBinary(0, 1, relation);
    try builder.addBinary(0, 2, relation);
    try builder.addBinary(1, 2, relation);
    var compiled = try builder.compile();
    defer compiled.deinit();

    // Independently choose a permutation of the three words, then one bit
    // from each. Each partial choice can be extended, so no failures are real.
    var expected = Set.init(allocator);
    defer expected.deinit();
    const permutations = [_][3]u32{ .{ 0, 64, 128 }, .{ 0, 128, 64 }, .{ 64, 0, 128 }, .{ 64, 128, 0 }, .{ 128, 0, 64 }, .{ 128, 64, 0 } };
    for (permutations) |p| {
        for (0..8) |bits| {
            const values = [3]u32{ p[0] + @as(u32, @intCast(bits & 1)), p[1] + @as(u32, @intCast((bits >> 1) & 1)), p[2] + @as(u32, @intCast(bits >> 2)) };
            try expected.put(try pack(&values, 8), {});
        }
    }
    for (policies) |policy| {
        if (!@import("config").advanced_propagation and policy != .ac3) continue;
        var options = small_options;
        options.propagation = policy;
        options.variable_order = .dom_wdeg;
        options.last_conflict = true;
        const workspace = try Workspace.init(&compiled, options);
        defer workspace.deinit();
        const solver = workspace.solver;
        var baseline = try enumerate(solver, &expected, 257, 8, null);
        defer baseline.deinit();
        try testing.expectEqual(@as(usize, 48), baseline.leaves.items.len);
        try testing.expectEqual(@as(u64, 0), baseline.exhausted.?.failures);
        try testing.expectEqualSlices(u32, &.{ 1, 1, 1 }, solver.memory.constraint_weights);
        if (policy == .ac4) try testing.expect(solver.propagation.rebuilds > 0);
        try solver.reset(&.{}, options.seed);
        var sliced = try enumerate(solver, &expected, 1, 8, null);
        defer sliced.deinit();
        try baseline.expectSame(sliced);
    }
}

fn pairModel(compiled_allocator: std.mem.Allocator) !Model {
    var builder = Model.init(allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(3, null);
    for (0..2) |_| _ = try builder.addVariable(0, null);
    return builder.compileWithAllocator(compiled_allocator);
}

fn expectReset(solver: *Solver, inputs: []const Input) !void {
    try solver.reset(inputs, solver.options.seed);
    try testing.expectEqual(Stats{ .work = 0, .decisions = 0, .failures = 0, .restarts = 0, .limit_reason = 0 }, Stats.read(solver));
    try testing.expectEqual(State.running, solver.state);
    try testing.expectEqual(@as(usize, 0), solver.frame_len);
    try testing.expectEqual(@as(usize, 0), solver.trail_len);
    try rejectNext(solver);
}

test "enumeration can reset a partial restore, replace pins, and exhaust a frameless leaf" {
    var failing = testing.FailingAllocator.init(allocator, .{});
    var compiled = try pairModel(failing.allocator());
    defer compiled.deinit();
    const workspace = try Workspace.init(&compiled, small_options);
    defer workspace.deinit();
    const solver = workspace.solver;
    failing.fail_index = failing.alloc_index;
    failing.resize_fail_index = failing.resize_index;

    try expectReset(solver, &.{.{ .variable = 0, .values = &.{ 0, 1 } }});
    try finish(solver, 257);
    try testing.expectEqual(State.solved, solver.state);
    try testing.expect(solver.memory.assignment[0] != 2);
    try advance(solver);
    const before = solver.work;
    try testing.expectEqual(@as(u64, 1), solver.step(1));
    try testing.expectEqual(before + 1, solver.work);
    try testing.expectEqual(State.running, solver.state);

    // The new restriction replaces the first one, even when resetting during undo.
    try expectReset(solver, &.{.{ .variable = 1, .values = &.{2} }});
    var expected = Set.init(allocator);
    defer expected.deinit();
    for (0..3) |x| try expected.put(@as(u64, @intCast(x)) | (2 << 2), {});
    var pinned = try enumerate(solver, &expected, 7, 2, null);
    defer pinned.deinit();

    try expectReset(solver, &.{});
    for (0..3) |y| for (0..3) |x| {
        try expected.put(@intCast(x | (y << 2)), {});
    };
    var cleared = try enumerate(solver, &expected, 257, 2, null);
    defer cleared.deinit();
    try testing.expectEqual(@as(usize, 9), cleared.leaves.items.len);

    try expectReset(solver, &.{ .{ .variable = 0, .values = &.{1} }, .{ .variable = 1, .values = &.{2} } });
    try finish(solver, 1);
    try testing.expectEqual(State.solved, solver.state);
    try testing.expectEqualSlices(u32, &.{ 1, 2 }, solver.memory.assignment);
    try testing.expectEqual(@as(usize, 0), solver.frame_len);
    try advance(solver); // No decisions: reaches UNSAT without even one more tick.
    try testing.expectEqual(@as(u64, 0), solver.step(257));
    try testing.expect(!failing.has_induced_failure);
    try testing.expectEqual(failing.fail_index, failing.alloc_index);
    try testing.expectEqual(failing.resize_fail_index, failing.resize_index);
}

test "enumeration charges cumulative work and decision limits without counting a leaf as a failure" {
    var compiled = try pairModel(allocator);
    defer compiled.deinit();
    const reference = try Workspace.init(&compiled, small_options);
    defer reference.deinit();
    const baseline = reference.solver;
    try finish(baseline, 257);
    try testing.expectEqual(State.solved, baseline.state);
    const first = Stats.read(baseline);
    try advance(baseline);
    try finish(baseline, 257);
    try testing.expectEqual(State.solved, baseline.state);
    const second = Stats.read(baseline);
    try testing.expect(second.work > first.work + 1 and second.decisions > first.decisions);
    try testing.expectEqual(@as(u64, 0), second.failures);

    for ([_]u64{ first.work, first.work + 1, second.work }) |limit| {
        var options = small_options;
        options.work_limit = limit;
        const workspace = try Workspace.init(&compiled, options);
        defer workspace.deinit();
        const solver = workspace.solver;
        try finish(solver, 257);
        try testing.expectEqual(State.solved, solver.state);
        try testing.expectEqual(first, Stats.read(solver));
        try advance(solver);
        if (limit == second.work) {
            try finish(solver, 257);
            try testing.expectEqual(State.solved, solver.state);
            try testing.expectEqual(second, Stats.read(solver));
            try testing.expectEqualSlices(u32, baseline.memory.assignment, solver.memory.assignment);
            try advance(solver);
        } else {
            // A tick that exactly spends the final unit of budget doesn't
            // report a limit until another tick is requested.
            try testing.expectEqual(limit - first.work, solver.step(limit - first.work));
            try testing.expectEqual(State.running, solver.state);
            try testing.expectEqual(limit, solver.work);
            try testing.expectEqual(first.decisions, solver.decisions);
        }
        try testing.expectEqual(@as(u64, 0), solver.step(1));
        try testing.expectEqual(State.limit_reached, solver.state);
        try testing.expectEqual(@as(u32, 1), solver.limit_reason);
        try testing.expectEqual(limit, solver.work);
        try testing.expectEqual(@as(u64, 0), solver.failures);
        try rejectNext(solver);
        try expectReset(solver, &.{});
        try finish(solver, 1);
        try testing.expectEqual(State.solved, solver.state);
        try testing.expectEqual(first, Stats.read(solver));
    }

    var options = small_options;
    options.decision_limit = first.decisions;
    const workspace = try Workspace.init(&compiled, options);
    defer workspace.deinit();
    const solver = workspace.solver;
    try finish(solver, 257);
    try testing.expectEqual(State.solved, solver.state);
    try advance(solver);
    try finish(solver, 257);
    try testing.expectEqual(State.limit_reached, solver.state);
    try testing.expectEqual(@as(u32, 2), solver.limit_reason);
    try testing.expectEqual(first.decisions, solver.decisions);
    try testing.expect(solver.work > first.work);
    try testing.expectEqual(@as(u64, 0), solver.failures);
    try rejectNext(solver);
}

test "enumeration rejects non-complete modes and other terminal states" {
    var compiled = try pairModel(allocator);
    defer compiled.deinit();
    var options = small_options;
    options.mode = .propagate;
    const propagation = try Workspace.init(&compiled, options);
    defer propagation.deinit();
    try finish(propagation.solver, 19);
    try testing.expectEqual(State.stable, propagation.solver.state);
    try rejectNext(propagation.solver);
    try expectReset(propagation.solver, &.{ .{ .variable = 0, .values = &.{0} }, .{ .variable = 1, .values = &.{0} } });
    try finish(propagation.solver, 19);
    try testing.expectEqual(State.solved, propagation.solver.state);
    try rejectNext(propagation.solver);

    options.mode = .greedy;
    const greedy = try Workspace.init(&compiled, options);
    defer greedy.deinit();
    try finish(greedy.solver, 19);
    try testing.expectEqual(State.solved, greedy.solver.state);
    try rejectNext(greedy.solver);

    options.mode = .complete;
    options.frame_capacity = 1;
    const limited = try Workspace.init(&compiled, options);
    defer limited.deinit();
    try rejectNext(limited.solver);
    limited.solver.cancel();
    try testing.expectEqual(State.cancelled, limited.solver.state);
    try rejectNext(limited.solver);
    try expectReset(limited.solver, &.{});
    try finish(limited.solver, 19);
    try testing.expectEqual(State.resource_limit, limited.solver.state);
    try rejectNext(limited.solver);
}
