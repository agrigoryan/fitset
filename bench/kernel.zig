//! Native solver timing with a reused workspace; phase counts are collected separately.

const std = @import("std");
const fitset = @import("fitset");
const Model = fitset.model.Model;
const Solver = fitset.solver.Solver;
const Options = fitset.storage.Options;
const Phase = fitset.solver.Phase;

const Fixture = struct {
    name: []const u8,
    size: u32,
    width: u32,
    height: u32,
    kind: enum { different, all, equality, clique },
};

const fixtures = [_]Fixture{
    .{ .name = "checkerboard-16", .size = 2, .width = 16, .height = 16, .kind = .different },
    .{ .name = "dense-65-grid5", .size = 65, .width = 5, .height = 5, .kind = .different },
    .{ .name = "equality-130-chain32", .size = 130, .width = 32, .height = 1, .kind = .equality },
    .{ .name = "unsat-clique5", .size = 4, .width = 5, .height = 1, .kind = .clique },
    .{ .name = "open-8-grid16", .size = 8, .width = 16, .height = 16, .kind = .all },
    .{ .name = "open-8-grid32", .size = 8, .width = 32, .height = 32, .kind = .all },
    .{ .name = "color-8-grid32", .size = 8, .width = 32, .height = 32, .kind = .different },
};

fn makeModel(allocator: std.mem.Allocator, fixture: Fixture) !Model {
    var builder = Model.init(allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(fixture.size, null);
    const count = fixture.width * fixture.height;
    for (0..count) |_| _ = try builder.addVariable(0, null);
    var pairs: std.ArrayList([2]u32) = .empty;
    defer pairs.deinit(allocator);
    for (0..fixture.size) |a| {
        for (0..fixture.size) |b| {
            const allowed = switch (fixture.kind) {
                .all => true,
                .different, .clique => a != b,
                .equality => a == b,
            };
            if (allowed) try pairs.append(allocator, .{ @intCast(a), @intCast(b) });
        }
    }
    const relation = try builder.addRelation(0, 0, pairs.items);
    for (0..count) |i| {
        const cell: u32 = @intCast(i);
        if (fixture.kind == .clique) {
            for (i + 1..count) |j| try builder.addBinary(cell, @intCast(j), relation);
        } else {
            if (cell % fixture.width + 1 < fixture.width) try builder.addBinary(cell, cell + 1, relation);
            if (cell + fixture.width < count) try builder.addBinary(cell, cell + fixture.width, relation);
        }
    }
    return builder.compile();
}

fn finish(solver: *Solver, quantum: u64, expected: fitset.solver.State) !void {
    while (solver.state == .running) _ = solver.step(quantum);
    if (solver.state != expected) return error.UnexpectedResult;
}

fn measure(io: std.Io, allocator: std.mem.Allocator, fixture: Fixture, model: *const Model, options: Options) !void {
    const bytes = try Solver.size(model, options);
    const workspace = try allocator.alignedAlloc(u8, .@"16", bytes);
    defer allocator.free(workspace);
    const solver = try Solver.init(workspace, model, options);
    const expected: fitset.solver.State = if (fixture.kind == .clique) .unsat else .solved;
    try finish(solver, 4096, expected);
    const reference_work = solver.work;
    const reference_decisions = solver.decisions;
    const reference_failures = solver.failures;
    const warm_start = std.Io.Clock.awake.now(io);
    for (0..8) |_| {
        try solver.reset(&.{}, 42);
        try finish(solver, 4096, expected);
    }
    const warm_ns = warm_start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const batch: usize = @intCast(@max(1, @min(128, @divTrunc(16_000_000, @max(1, warm_ns)))));
    var durations: [11]i96 = undefined;
    for (&durations) |*duration| {
        // No model preparation, workspace allocation, callbacks or output copying in this interval.
        const start = std.Io.Clock.awake.now(io);
        for (0..batch) |_| {
            try solver.reset(&.{}, 42);
            try finish(solver, 4096, expected);
        }
        duration.* = @divTrunc(start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds, batch);
        if (solver.work != reference_work) return error.NonDeterministicWork;
    }
    std.mem.sort(i96, &durations, {}, std.sort.asc(i96));
    var phases = [_]u64{0} ** @typeInfo(Phase).@"enum".fields.len;
    var absent_values: u64 = 0;
    var assigned_visits: u64 = 0;
    try solver.reset(&.{}, 42);
    while (solver.state == .running) {
        phases[@intFromEnum(solver.phase)] += 1;
        if (solver.phase == .arc_value) {
            const variable = model.variables.items[solver.x];
            if (solver.value < model.universes.items[variable.universe].size and
                !fitset.model.has(solver.memory.domains[variable.offset..][0..variable.words], solver.value))
            {
                absent_values += 1;
            }
        }
        if (solver.phase == .select and solver.cursor < model.variables.items.len and
            solver.memory.cardinalities[solver.cursor] == 1) assigned_visits += 1;
        _ = solver.step(1);
    }
    if (solver.work != reference_work or solver.decisions != reference_decisions or
        solver.failures != reference_failures or solver.state != expected) return error.QuantumDependentResult;
    std.debug.print(
        "{{\"fixture\":\"{s}\",\"propagation\":\"{s}\",\"heuristic\":\"{s}\",\"workspace_bytes\":{d}," ++
            "\"median_us\":{d:.3},\"min_us\":{d:.3},\"max_us\":{d:.3},\"work\":{d}," ++
            "\"decisions\":{d},\"failures\":{d},\"absent_value_visits\":{d},\"assigned_variable_visits\":{d},\"phases\":{{",
        .{
            fixture.name,                                 @tagName(options.propagation),                @tagName(options.variable_order),              bytes,
            @as(f64, @floatFromInt(durations[5])) / 1000, @as(f64, @floatFromInt(durations[0])) / 1000, @as(f64, @floatFromInt(durations[10])) / 1000, solver.work,
            solver.decisions,                             solver.failures,                              absent_values,                                 assigned_visits,
        },
    );
    var comma = false;
    inline for (@typeInfo(Phase).@"enum".fields, 0..) |field, i| {
        if (phases[i] != 0) {
            std.debug.print("{s}\"{s}\":{d}", .{ if (comma) "," else "", field.name, phases[i] });
            comma = true;
        }
    }
    std.debug.print("}}}}\n", .{});
}

pub fn main(init: std.process.Init) !void {
    const allocator = std.heap.page_allocator;
    for (fixtures) |fixture| {
        var model = try makeModel(allocator, fixture);
        defer model.deinit();
        for ([_]fitset.storage.Options{ .{}, .{ .variable_order = .dom_wdeg, .last_conflict = true } }) |base| {
            for ([_]@TypeOf(base.propagation){ .ac3, .cached, .ac4 }) |policy| {
                const capabilities = fitset.abi.fitset_capabilities();
                if (policy == .cached and capabilities & 8 == 0) continue;
                if (policy == .ac4 and capabilities & 16 == 0) continue;
                var options = base;
                options.propagation = policy;
                options.frame_capacity = 2048;
                options.trail_capacity = 65536;
                options.work_limit = 100_000_000;
                try measure(init.io, allocator, fixture, &model, options);
            }
        }
    }
}
