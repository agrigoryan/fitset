const std = @import("std");
const Model = @import("model.zig").Model;
const Solver = @import("solver.zig").Solver;
const State = @import("solver.zig").State;
const Options = @import("storage.zig").Options;

test "reset pins, unpinning, cancellation, transactional failure and capacity" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(65, null);
    _ = try builder.addVariable(0, &.{ 0, 64 });
    var compiled = try builder.compile();
    defer compiled.deinit();

    const options = Options{ .restriction_capacity = 1, .value_capacity = 2 };
    const buffer = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(buffer);
    const solver = try Solver.init(buffer, &compiled, options);

    try std.testing.expectEqual(@as(u64, 0), solver.step(0));
    solver.cancel();
    try std.testing.expectEqual(State.cancelled, solver.state);

    try solver.reset(&.{.{ .variable = 0, .values = &.{ 64, 64 } }}, 42);
    while (solver.state == .running) _ = solver.step(1);
    try std.testing.expectEqual(State.solved, solver.state);
    try std.testing.expectEqual(@as(u32, 64), solver.memory.assignment[0]);

    const prior_work = solver.work;
    try std.testing.expectError(
        error.InvalidArgument,
        solver.reset(&.{.{ .variable = 1, .values = &.{0} }}, 0),
    );
    try std.testing.expectEqual(prior_work, solver.work);
    try std.testing.expectEqual(State.solved, solver.state);

    try solver.reset(&.{.{ .variable = 0, .values = &.{} }}, 42);
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(State.unsat, solver.state);

    try solver.reset(&.{}, 42);
    while (solver.state == .running) _ = solver.step(257);
    try std.testing.expectEqual(State.solved, solver.state);
}

test "step reports work exhaustion only when another tick is requested" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(1, null);
    _ = try builder.addVariable(0, null);
    var compiled = try builder.compile();
    defer compiled.deinit();

    const options = Options{ .work_limit = 2 };
    const buffer = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(buffer);
    const solver = try Solver.init(buffer, &compiled, options);
    try std.testing.expectEqual(@as(u64, 2), solver.step(2));
    try std.testing.expectEqual(State.running, solver.state);
    try std.testing.expectEqual(@as(u64, 0), solver.step(0));
    try std.testing.expectEqual(State.running, solver.state);
    try std.testing.expectEqual(@as(u64, 0), solver.step(1));
    try std.testing.expectEqual(State.limit_reached, solver.state);
    try std.testing.expectEqual(@as(u64, 2), solver.work);

    try solver.reset(&.{}, 42);
    solver.options.work_limit = 0;
    solver.work = std.math.maxInt(u64) - 1;
    try std.testing.expectEqual(@as(u64, 1), solver.step(2));
    try std.testing.expectEqual(State.limit_reached, solver.state);
    try std.testing.expectEqual(std.math.maxInt(u64), solver.work);

    try solver.reset(&.{}, 42);
    const required = solver.step(1000);
    try std.testing.expectEqual(State.solved, solver.state);
    try solver.reset(&.{}, 42);
    solver.options.work_limit = required;
    try std.testing.expectEqual(required, solver.step(required + 1));
    try std.testing.expectEqual(State.solved, solver.state);
}

test "count fixed point does not requeue unchanged singleton domains" {
    if (!@import("config").count) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    _ = try builder.addVariable(0, &.{1});
    try builder.addCount(0, &.{0}, &.{1}, 1, 1);
    var compiled = try builder.compile();
    defer compiled.deinit();

    const options = Options{ .work_limit = 1000 };
    const buffer = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(buffer);
    const solver = try Solver.init(buffer, &compiled, options);

    while (solver.state == .running) _ = solver.step(1);
    try std.testing.expectEqual(State.solved, solver.state);
}

test "word boundaries, shared model, canaries and every-unit invariants" {
    const universe_sizes = [_]u32{
        1,
        63,
        64,
        65,
        255,
        256,
        257,
    };
    for (universe_sizes) |universe_size| {
        var builder = Model.init(std.testing.allocator);
        defer builder.deinit();
        _ = try builder.addUniverse(universe_size, null);
        for (0..3) |_| _ = try builder.addVariable(0, &.{ 0, universe_size - 1 });
        _ = try builder.addRelation(0, 0, &.{
            .{ 0, universe_size - 1 },
            .{ universe_size - 1, 0 },
        });
        try builder.addBinary(0, 1, 0);
        try builder.addBinary(1, 2, 0);
        try builder.addBinary(2, 0, 0);
        var compiled = try builder.compile();
        defer compiled.deinit();

        const options = Options{ .trail_capacity = 100, .frame_capacity = 8 };
        const size = try Solver.size(&compiled, options);
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", size + 32);
        defer std.testing.allocator.free(bytes);
        @memset(bytes, 0xa5);
        const solver = try Solver.init(@alignCast(bytes[16 .. 16 + size]), &compiled, options);
        const other = try std.testing.allocator.alignedAlloc(u8, .@"16", size);
        defer std.testing.allocator.free(other);
        const batched = try Solver.init(other, &compiled, options);

        while (solver.state == .running or batched.state == .running) {
            if (solver.state == .running) {
                const work = solver.work;
                const phase = solver.phase;
                solver.cancel();
                try std.testing.expectEqual(State.cancelled, solver.state);
                try std.testing.expectEqual(@as(u64, 0), solver.step(1));
                try std.testing.expectEqual(work, solver.work);
                try std.testing.expectEqual(phase, solver.phase);
                // Test-only resume of the same checkpoint; public callers use reset.
                solver.state = .running;
            }
            _ = solver.step(1);
            if (solver.work % 7 == 0 or solver.state != .running) {
                _ = batched.step(solver.work - batched.work);
                try std.testing.expectEqual(solver.work, batched.work);
                try std.testing.expectEqual(solver.phase, batched.phase);
                try std.testing.expectEqual(solver.rng.state, batched.rng.state);
                try std.testing.expectEqual(solver.trail_len, batched.trail_len);
                try std.testing.expectEqual(solver.frame_len, batched.frame_len);
                if (solver.domains_ready) {
                    try std.testing.expectEqualSlices(
                        u64,
                        solver.memory.domains,
                        batched.memory.domains,
                    );
                    try std.testing.expectEqualSlices(
                        u32,
                        solver.memory.cardinalities,
                        batched.memory.cardinalities,
                    );
                }
            }

            if (solver.domains_ready) {
                for (compiled.variables.items, 0..) |variable, index| {
                    var cardinality: u32 = 0;
                    for (solver.memory.domains[variable.offset..][0..variable.words]) |word| {
                        cardinality += @popCount(word);
                    }
                    try std.testing.expectEqual(cardinality, solver.memory.cardinalities[index]);
                    try std.testing.expectEqual(
                        cardinality != 1,
                        @import("model.zig").has(solver.memory.candidates, @intCast(index)),
                    );
                    if (cardinality == 1) {
                        const witness = solver.memory.assignment[index];
                        if (witness != std.math.maxInt(u32)) {
                            const domain = solver.memory.domains[variable.offset..][0..variable.words];
                            try std.testing.expect(@import("model.zig").has(domain, witness));
                        }
                    }
                    if (universe_size % 64 != 0) {
                        const last_index = variable.offset + variable.words - 1;
                        const last_word = solver.memory.domains[last_index];
                        const high_bits = last_word >> @as(u6, @intCast(universe_size % 64));
                        try std.testing.expectEqual(@as(u64, 0), high_bits);
                    }
                }
            }
            if (solver.domains_ready and solver.phase != .seed_queue and
                solver.phase != .seed_empty_queue and solver.phase != .seed_weights)
            {
                var queued: usize = 0;
                for (0..compiled.tasks()) |task| {
                    const flag = @import("model.zig").has(solver.memory.queued, @intCast(task));
                    var occurrences: usize = 0;
                    for (0..solver.qlen) |index| {
                        const queued_task = solver.memory.queue[
                            (solver.qhead + index) % solver.memory.queue.len
                        ];
                        if (queued_task == task) occurrences += 1;
                    }
                    try std.testing.expectEqual(@as(usize, @intFromBool(flag)), occurrences);
                    queued += @intFromBool(flag);
                }
                try std.testing.expectEqual(solver.qlen, queued);
            }
            try std.testing.expect(solver.work < 100000);
        }

        const expected = if (universe_size == 1) State.solved else State.unsat;
        try std.testing.expectEqual(expected, solver.state);
        try std.testing.expectEqual(solver.state, batched.state);
        try std.testing.expectEqual(solver.work, batched.work);
        try std.testing.expectEqual(solver.rng.state, batched.rng.state);
        try std.testing.expectEqualSlices(u8, &(.{0xa5} ** 16), bytes[0..16]);
        try std.testing.expectEqualSlices(u8, &(.{0xa5} ** 16), bytes[16 + size ..]);
    }
}
