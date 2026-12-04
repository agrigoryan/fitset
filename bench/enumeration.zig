//! Compare complete-search continuation with Missing Coast's first-difference restarts.
//! Run: scripts/zig build benchmark-enumeration --release=safe -Dprofile=wfc-count

const std = @import("std");
const fitset = @import("fitset");
const Model = fitset.model.Model;
const Solver = fitset.solver.Solver;
const abi = fitset.solver_abi;
const Restriction = fitset.storage.Restriction;

const side = 5;
const cells = side * side;
const values = 3;
const cap = 96;
const quantum = 4096;
const seed = 0;
const any = (1 << values) - 1;
const Board = [cells]u32;
const Boards = [cap + 1]Board;
const Status = enum { exhausted, capped };
const Method = enum { restart, next };

const Layout = [side][side]u8;
const balanced: Layout = .{ "01201".*, "12012".*, "20120".*, "01201".*, "12012".* };
const varied: Layout = .{ "00012".*, "22101".*, "11022".*, "20120".*, "10210".* };
const striped: Layout = .{ "00111".*, "02011".*, "00012".*, "02111".*, "20222".* };

const Fixture = struct {
    name: []const u8,
    layout: Layout, // Supplies row/column quotas and default pin values.
    pins: []const u8, // Row-major cell indices.
    changed_pin: ?struct { cell: u8, value: u32 } = null,
    solutions: usize, // Reference total, including solutions beyond the cap.

    fn pin(self: Fixture, cell: usize) ?u32 {
        if (std.mem.indexOfScalar(u8, self.pins, @intCast(cell)) == null) return null;
        if (self.changed_pin) |changed| {
            if (cell == changed.cell) return changed.value;
        }
        return self.layout[cell / side][cell % side] - '0';
    }

    fn quotas(self: Fixture, line: usize) [values]u32 {
        var result = [_]u32{0} ** values;
        for (0..side) |offset| {
            const cell = lineCell(line, offset);
            result[self.layout[cell / side][cell % side] - '0'] += 1;
        }
        return result;
    }
};

// Totals counted independently by choosing each row from its allowed permutations
// with pins applied and tracking the remaining column quotas.
const fixtures = [_]Fixture{
    .{ .name = "balanced-3", .layout = balanced, .pins = &.{ 3, 10, 16 }, .solutions = 662 },
    .{ .name = "varied-4", .layout = varied, .pins = &.{ 3, 13, 19, 22 }, .solutions = 43 },
    .{ .name = "varied-5", .layout = varied, .pins = &.{ 3, 4, 7, 15, 20 }, .solutions = 150 },
    .{ .name = "balanced-6", .layout = balanced, .pins = &.{ 0, 7, 14, 15, 18, 24 }, .solutions = 85 },
    .{ .name = "exact-cap-7", .layout = varied, .pins = &.{ 1, 2, 5, 7, 12, 14, 16 }, .solutions = 96 },
    .{
        .name = "unsat-7",
        .layout = balanced,
        .pins = &.{ 3, 4, 8, 10, 12, 15, 17 },
        .changed_pin = .{ .cell = 15, .value = 1 },
        .solutions = 0,
    },
    .{ .name = "balanced-8", .layout = balanced, .pins = &.{ 6, 8, 10, 11, 12, 15, 21, 24 }, .solutions = 6 },
    .{ .name = "unique-12", .layout = striped, .pins = &.{ 4, 5, 6, 7, 9, 10, 13, 14, 16, 18, 19, 23 }, .solutions = 1 },
};

fn lineCell(line: usize, offset: usize) usize {
    return if (line < side) line * side + offset else offset * side + line - side;
}

fn makeModel(allocator: std.mem.Allocator, fixture: Fixture, free: *[cells]u32) !Model {
    var builder = Model.init(allocator);
    defer builder.deinit();
    const universe = try builder.addUniverse(values, null);
    var free_count: usize = 0;
    for (0..cells) |cell| {
        if (fixture.pin(cell)) |value| {
            _ = try builder.addVariable(universe, &.{value});
        } else {
            free[free_count] = try builder.addVariable(universe, null);
            free_count += 1;
        }
    }
    for (0..2 * side) |line| {
        var scope: [side]u32 = undefined;
        for (&scope, 0..) |*cell, offset| cell.* = @intCast(lineCell(line, offset));
        for (fixture.quotas(line), 0..) |target, value| {
            try builder.addCount(universe, &scope, &.{@intCast(value)}, target, target);
        }
    }
    return builder.compile();
}

const Result = struct {
    found: usize = 0,
    status: Status = .exhausted,
    resets: usize = 0,
    work: u64 = 0,
    decisions: u64 = 0,
    failures: u64 = 0,

    fn record(self: *Result, boards: *Boards, solver: *const Solver) !bool {
        var required: u64 = 0;
        if (abi.fitset_read_values(solver, 0, cells, &boards[self.found], cells, &required) != 0) return error.ReadValuesFailed;
        self.found += 1;
        return self.found > cap;
    }

    fn addCounters(self: *Result, solver: *const Solver) void {
        self.work += solver.work;
        self.decisions += solver.decisions;
        self.failures += solver.failures;
    }
};

fn finish(solver: *Solver) !fitset.solver.State {
    while (solver.state == .running) _ = solver.step(quantum);
    return switch (solver.state) {
        .solved, .unsat => solver.state,
        else => error.IncompleteSearch,
    };
}

fn enumerateNext(solver: *Solver, boards: *Boards) !Result {
    var result = Result{ .resets = 1 };
    if (abi.fitset_reset(solver, null, 0, null, 0, seed) != 0) return error.ResetFailed;
    while (try finish(solver) == .solved) {
        if (try result.record(boards, solver)) {
            result.status = .capped;
            break;
        }
        if (abi.fitset_next(solver) != 0) return error.NextFailed;
    }
    result.addCounters(solver); // next() carries counters forward across solutions.
    return result;
}

fn valueBit(value: u32) u8 {
    return @as(u8, 1) << @intCast(value);
}

const Restart = struct {
    solver: *Solver,
    free: []const u32,
    boards: *Boards,
    result: Result = .{},

    fn solve(self: *Restart, masks: *const [cells]u8) !fitset.solver.State {
        var restrictions: [cells]Restriction = undefined;
        var storage: [cells * values]u32 = undefined;
        var count: usize = 0;
        var size: u32 = 0;
        for (self.free) |cell| {
            if (masks[cell] == any) continue;
            const start = size;
            for (0..values) |value| {
                if (masks[cell] & valueBit(@intCast(value)) == 0) continue;
                storage[size] = @intCast(value);
                size += 1;
            }
            restrictions[count] = .{ .variable = cell, .offset = start, .len = size - start };
            count += 1;
        }
        if (abi.fitset_reset(self.solver, &restrictions, count, &storage, size, seed) != 0) return error.ResetFailed;
        self.result.resets += 1;
        const state = try finish(self.solver);
        self.result.addCounters(self.solver); // reset() clears counters on every branch.
        return state;
    }

    // Partition all other answers by their first difference from this one. Recurse
    // from the same index, since the alternative domain can still have two values.
    fn visit(self: *Restart, masks: [cells]u8, start: usize) !Status {
        if (try self.solve(&masks) == .unsat) return .exhausted;
        const answer = &self.boards[self.result.found];
        if (try self.result.record(self.boards, self.solver)) return .capped;

        var prefix = masks;
        for (start..self.free.len) |index| {
            const cell = self.free[index];
            const chosen = valueBit(answer[cell]);
            const alternatives = prefix[cell] & ~chosen;
            if (alternatives != 0) {
                var branch = prefix;
                branch[cell] = alternatives;
                if (try self.visit(branch, index) == .capped) return .capped;
            }
            prefix[cell] = chosen;
        }
        return .exhausted;
    }
};

fn enumerate(method: Method, solver: *Solver, free: []const u32, boards: *Boards) !Result {
    if (method == .next) return enumerateNext(solver, boards);
    var restart = Restart{ .solver = solver, .free = free, .boards = boards };
    restart.result.status = try restart.visit(@splat(any), 0);
    return restart.result;
}

fn boardLessThan(_: void, a: Board, b: Board) bool {
    return std.mem.order(u32, &a, &b) == .lt;
}

fn validate(fixture: Fixture, result: Result, answers: []Board) !void {
    const expected_status: Status = if (fixture.solutions > cap) .capped else .exhausted;
    if (result.status != expected_status or result.found != @min(cap + 1, fixture.solutions)) {
        return error.UnexpectedEnumeration;
    }
    for (answers) |board| {
        for (board, 0..) |value, cell| {
            if (value >= values or value != (fixture.pin(cell) orelse value)) return error.InvalidSolution;
        }
        for (0..2 * side) |line| {
            var quotas = [_]u32{0} ** values;
            for (0..side) |offset| quotas[board[lineCell(line, offset)]] += 1;
            if (!std.mem.eql(u32, &quotas, &fixture.quotas(line))) return error.InvalidSolution;
        }
    }
    std.mem.sort(Board, answers, {}, boardLessThan);
    for (answers, 0..) |*board, index| {
        if (index != 0 and std.mem.eql(u32, &answers[index - 1], board)) return error.DuplicateSolution;
    }
}

const trials = 11;
const methods = [_]Method{ .restart, .next };

fn benchmarkFixture(io: std.Io, allocator: std.mem.Allocator, fixture: Fixture) !void {
    var free_cells: [cells]u32 = undefined;
    var model = try makeModel(allocator, fixture, &free_cells);
    defer model.deinit();
    const free = free_cells[0 .. cells - fixture.pins.len];
    const options: fitset.storage.Options = .{
        .mode = .complete,
        .frame_capacity = 256,
        .restriction_capacity = cells,
        .value_capacity = cells * values,
    };
    const workspace = try allocator.alignedAlloc(u8, .@"16", try Solver.size(&model, options));
    defer allocator.free(workspace);
    const solver = try Solver.init(workspace, &model, options);

    var boards: [methods.len]Boards = undefined;
    var reference: [methods.len]Result = undefined;
    var batch: [methods.len]usize = undefined;
    for (methods, 0..) |method, index| {
        const start = std.Io.Clock.awake.now(io);
        const result = try enumerate(method, solver, free, &boards[index]);
        const ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
        batch[index] = @intCast(@max(1, @min(1024, @divTrunc(10_000_000, @max(1, ns)))));
        reference[index] = result;
        try validate(fixture, result, boards[index][0..result.found]);
    }
    // Both runs passed the expected count/status check. Only exhausted sets must
    // match board-for-board; capped jobs may have stopped at different leaves.
    if (reference[0].status == .exhausted) {
        for (boards[0][0..reference[0].found], boards[1][0..reference[1].found]) |a, b| {
            if (!std.mem.eql(u32, &a, &b)) return error.SolutionSetMismatch;
        }
    }

    var samples: [methods.len][trials]f64 = undefined;
    for (0..trials) |trial| {
        for (0..methods.len) |offset| {
            const index = (trial + offset) % methods.len;
            var result: Result = undefined;
            // Time only reset + enumeration, including capturing each board and
            // the cap lookahead or proof of exhaustion, not comparing outputs.
            const start = std.Io.Clock.awake.now(io);
            for (0..batch[index]) |_| {
                result = try enumerate(methods[index], solver, free, &boards[index]);
                std.mem.doNotOptimizeAway(&boards[index]);
            }
            const ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
            samples[index][trial] = @as(f64, @floatFromInt(ns)) / @as(f64, @floatFromInt(batch[index]));
            if (!std.meta.eql(reference[index], result)) return error.NonDeterministicEnumeration;
        }
    }
    for (methods, samples, reference) |method, durations, result| {
        var sorted = durations;
        std.mem.sort(f64, &sorted, {}, std.sort.asc(f64));
        const ns = sorted[trials / 2];
        // Throughput includes the one lookahead solution when capped.
        const sols_per_sec = @as(f64, @floatFromInt(result.found)) * std.time.ns_per_s / ns;
        std.debug.print(
            "{{\"fixture\":\"{s}\",\"pins\":{d},\"method\":\"{s}\",\"status\":\"{s}\",\"found\":{d}," ++
                "\"median_us_per_enumeration\":{d:.3},\"solutions_per_sec\":{d:.1}," ++
                "\"resets\":{d},\"work\":{d},\"decisions\":{d},\"failures\":{d}}}\n",
            .{ fixture.name, fixture.pins.len, @tagName(method), @tagName(result.status), result.found, ns / std.time.ns_per_us, sols_per_sec, result.resets, result.work, result.decisions, result.failures },
        );
    }
}

pub fn main(init: std.process.Init) !void {
    for (fixtures) |fixture| {
        benchmarkFixture(init.io, std.heap.page_allocator, fixture) catch |err| {
            std.debug.print("enumeration benchmark failed for {s}: {s}\n", .{ fixture.name, @errorName(err) });
            return err;
        };
    }
}
