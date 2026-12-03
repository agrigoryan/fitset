const std = @import("std");
const Model = @import("model.zig").Model;
const Solver = @import("solver.zig").Solver;
const Options = @import("storage.zig").Options;

fn untilDecision(solver: *Solver) !void {
    var steps: usize = 0;
    while (solver.state == .running and solver.phase != .decision) : (steps += 1) {
        try std.testing.expect(steps < 100000);
        _ = solver.step(1);
    }
    try std.testing.expectEqual(.decision, solver.phase);
}

test "weighted degree uses active constraints once and last conflict overrides it" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..4) |_| _ = try builder.addVariable(0, null);
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 0 }, .{ 1, 1 } });
    try builder.addBinary(0, 1, 0);
    try builder.addBinary(1, 2, 0);
    try builder.addBinary(1, 3, 0);
    // Self edges do not contribute degree; ordinary edges count at either endpoint.
    try builder.addBinary(1, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{
        .variable_order = .dom_wdeg,
        .last_conflict = true,
        .value_hints = true,
    };
    const bytes = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try solver.setHints(&.{.{ .variable = 1, .value = 1 }});
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 1), solver.best_variable);
    try std.testing.expectEqual(@as(u64, 3), solver.selection.best_degree);
    try std.testing.expectEqual(@as(u32, 1), solver.value);

    // Failed input must preserve the entire hint map, including the old preferred value.
    try std.testing.expectError(error.InvalidArgument, solver.setHints(&.{
        .{ .variable = 1, .value = 0 }, .{ .variable = 9, .value = 1 },
    }));
    try std.testing.expectEqual(@as(u32, 1), solver.memory.hints[1]);
    try std.testing.expectError(error.InvalidArgument, solver.setHints(&.{
        .{ .variable = 1, .value = 0 }, .{ .variable = 1, .value = 1 },
    }));

    try solver.reset(&.{}, 42);
    try std.testing.expect(solver.selection.hints_set);
    solver.selection.last_conflict = 3;
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 3), solver.best_variable);
    try solver.setHints(&.{});
    try std.testing.expectEqual(std.math.maxInt(u32), solver.memory.hints[1]);
}

test "selection skips singleton words without skipping empty domains or ties" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..130) |i| {
        const domain: ?[]const u32 = if (i == 65 or i == 129) null else &.{0};
        _ = try builder.addVariable(0, domain);
    }
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .restriction_capacity = 1, .random_ties = true };
    const bytes = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    while (solver.state == .running and solver.phase != .select) _ = solver.step(1);
    try std.testing.expectEqual(.select, solver.phase);
    _ = solver.step(1);
    try std.testing.expectEqual(@as(usize, 64), solver.cursor);
    _ = solver.step(1);
    try std.testing.expectEqual(@as(usize, 65), solver.cursor);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 65), solver.best_variable);
    try std.testing.expectEqual(@as(u32, 2), solver.tie_count);

    try solver.reset(&.{.{ .variable = 100, .values = &.{} }}, 42);
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(.unsat, solver.state);
    try std.testing.expectEqual(@as(u64, 0), solver.decisions);
}

test "equal weighted values preserve the original draw bound and rank" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(130, &([_]u32{std.math.maxInt(u32)} ** 130));
    const live = [_]u32{ 1, 65, 129 };
    _ = try builder.addVariable(0, &live);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .weighted = true };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    for ([_]u64{ 0, 9, 42, 5601 }) |seed| {
        try solver.reset(&.{}, seed);
        try untilDecision(solver);
        var rng = @import("rng.zig").Rng.init(seed);
        const weight = @as(u64, std.math.maxInt(u32));
        const bound = live.len * weight;
        var sample: u64 = 0;
        while (true) {
            sample = (@as(u64, rng.next()) << 32) | rng.next();
            if (sample >= (0 -% bound) % bound) break;
        }
        try std.testing.expectEqual(live[(sample % bound) / weight], solver.value);
        try std.testing.expectEqual(rng.state, solver.rng.state);
    }
}

test "deterministic MRV reuses unmodified blocks and rechecks dirty blocks" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(3, null);
    for (0..130) |i| {
        const domain: []const u32 = switch (i) {
            0, 64, 65 => &.{ 0, 1 },
            129 => &.{ 0, 1, 2 },
            else => &.{0},
        };
        _ = try builder.addVariable(0, domain);
    }
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .restriction_capacity = 1 };
    const bytes = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 0), solver.best_variable);
    _ = solver.step(1);
    while (solver.state == .running and solver.phase != .select) _ = solver.step(1);
    try std.testing.expectEqual(.select, solver.phase);
    try std.testing.expectEqual(@import("selection.zig").MrvBlock.dirty, solver.memory.mrv_blocks[0].cardinality);
    try std.testing.expectEqual(@as(u32, 2), solver.memory.mrv_blocks[1].cardinality);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 64), solver.best_variable);

    try solver.reset(&.{.{ .variable = 129, .values = &.{} }}, 42);
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(.unsat, solver.state);
    try std.testing.expectEqual(@as(u64, 0), solver.decisions);
}

test "weighted-degree block winners are invalidated across block boundaries" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..131) |i| {
        const domain: ?[]const u32 = switch (i) {
            0, 64, 65, 66, 128, 129, 130 => null,
            else => &.{0},
        };
        _ = try builder.addVariable(0, domain);
    }
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 0 }, .{ 1, 1 } });
    for (0..3) |_| try builder.addBinary(0, 64, 0);
    try builder.addBinary(0, 65, 0);
    try builder.addBinary(0, 66, 0);
    try builder.addBinary(128, 129, 0);
    try builder.addBinary(128, 130, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();

    const options = Options{ .variable_order = .dom_wdeg };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 0), solver.best_variable);
    try std.testing.expectEqual(@as(u64, 3), solver.memory.wdeg_blocks[1].degree);
    _ = solver.step(1);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 128), solver.best_variable);
    try std.testing.expectEqual(@as(u64, 1), solver.memory.wdeg_blocks[1].degree);
    try std.testing.expectEqual(@as(u64, 2), solver.memory.wdeg_blocks[2].degree);
}

test "binary degree cache updates neighbors of a newly assigned variable during scheduling" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..7) |_| _ = try builder.addVariable(0, null);
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 0 }, .{ 1, 1 } });
    for (1..5) |neighbor| try builder.addBinary(0, @intCast(neighbor), 0);
    try builder.addBinary(1, 2, 0);
    try builder.addBinary(5, 6, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .variable_order = .dom_wdeg };
    const bytes = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 0), solver.best_variable);
    try std.testing.expectEqual(@as(u64, 2), solver.memory.degrees[1].value);
    while (solver.state == .running and solver.phase != .schedule) _ = solver.step(1);
    try std.testing.expectEqual(.schedule, solver.phase);
    _ = solver.step(1);
    try std.testing.expectEqual(solver.selection.generation, solver.memory.degrees[1].generation);
    try std.testing.expectEqual(@as(u64, 1), solver.memory.degrees[1].value);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 1), solver.best_variable);
    try std.testing.expectEqual(@as(u64, 1), solver.memory.degrees[1].value);
    try std.testing.expectEqual(@as(u32, 0), solver.memory.degrees[3].value);
    try std.testing.expectEqual(@as(u32, 1), solver.memory.degrees[5].value);

    try solver.reset(&.{}, 42);
    while (solver.state == .running and solver.phase != .select) _ = solver.step(1);
    try std.testing.expectEqual(.select, solver.phase);
    @memset(solver.memory.constraint_weights, std.math.maxInt(u32));
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 0), solver.best_variable);
    try std.testing.expectEqual(4 * @as(u64, std.math.maxInt(u32)), solver.selection.best_degree);
    try std.testing.expectEqual(@as(u32, 0), solver.memory.degrees[0].generation);

    try solver.reset(&.{}, 42);
    solver.selection.generation = @import("selection.zig").disabled_generation;
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u64, 4), solver.selection.best_degree);
    try std.testing.expectEqual(@as(u32, 0), solver.memory.degrees[0].generation);
}

test "an unchanged decision word does not reschedule incidence" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(130, null);
    for (0..2) |_| _ = try builder.addVariable(0, &.{ 0, 1 });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 1, 1 } });
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{};
    const bytes = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try untilDecision(solver);
    while (solver.state == .running and
        (solver.phase != .apply_decision or solver.word != 1)) _ = solver.step(1);
    try std.testing.expectEqual(.apply_decision, solver.phase);
    _ = solver.step(1);
    try std.testing.expectEqual(.apply_decision, solver.phase);
    try std.testing.expectEqual(@as(usize, 2), solver.word);
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(.solved, solver.state);
    try std.testing.expectEqual(solver.memory.assignment[0], solver.memory.assignment[1]);
}

test "cached and linear variable scans choose the same search branches across undo" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..139) |_| _ = try builder.addVariable(0, null);
    const different = try builder.addRelation(0, 0, &.{ .{ 0, 1 }, .{ 1, 0 } });
    // Two-color paths solve, but a triangle spanning blocks forces both branches to fail.
    for (1..64) |i| {
        if (i % 7 != 0) try builder.addBinary(@intCast(i - 1), @intCast(i), different);
    }
    try builder.addBinary(63, 64, different);
    try builder.addBinary(64, 138, different);
    try builder.addBinary(138, 63, different);
    var compiled = try builder.compile();
    defer compiled.deinit();

    for ([_]Options{ .{}, .{ .variable_order = .dom_wdeg } }) |options| {
        const size = try Solver.size(&compiled, options);
        const cached_bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", size);
        defer std.testing.allocator.free(cached_bytes);
        const linear_bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", size);
        defer std.testing.allocator.free(linear_bytes);
        const cached = try Solver.init(cached_bytes, &compiled, options);
        const linear = try Solver.init(linear_bytes, &compiled, options);
        linear.memory.mrv_blocks.len = 0;
        linear.memory.wdeg_blocks.len = 0;
        for ([_]u64{ 0, 42, 3099 }) |seed| {
            try cached.reset(&.{}, seed);
            try linear.reset(&.{}, seed);
            while (cached.state == .running and linear.state == .running) {
                for ([_]*Solver{ cached, linear }) |solver| {
                    while (solver.state == .running and solver.phase != .decision) {
                        _ = solver.step(1);
                    }
                }
                try std.testing.expectEqual(linear.state, cached.state);
                if (cached.state != .running) break;
                try std.testing.expectEqual(linear.best_variable, cached.best_variable);
                try std.testing.expectEqual(linear.value, cached.value);
                try std.testing.expectEqual(linear.rng.state, cached.rng.state);
                _ = cached.step(1);
                _ = linear.step(1);
            }
            try std.testing.expectEqual(.unsat, cached.state);
            try std.testing.expectEqual(linear.failures, cached.failures);
            try std.testing.expect(cached.failures > 0);
        }
    }
}

test "wide quota slack defers reclassification until the dirty bound is tight" {
    if (!@import("config").count) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..4) |_| _ = try builder.addVariable(0, null);
    try builder.addCount(0, &.{ 0, 1, 2, 3 }, &.{1}, 2, 2);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .value_hints = true };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try solver.setHints(&.{ .{ .variable = 0, .value = 1 }, .{ .variable = 1, .value = 1 } });
    try untilDecision(solver);
    _ = solver.step(1);
    try untilDecision(solver);
    const cache = solver.memory.count_cache[0];
    try std.testing.expectEqual(@as(u32, 1), cache.dirty_count);
    try std.testing.expectEqual(@as(u32, 0), cache.min);
    try std.testing.expectEqual(@as(u32, 4), cache.max);
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(@as(u64, 2), solver.decisions);
    try std.testing.expectEqual(.solved, solver.state);
    try std.testing.expectEqualSlices(u32, &.{ 1, 1, 0, 0 }, solver.memory.assignment);
}

test "an inactive quota invalidates its last candidate's weighted block winner" {
    if (!@import("config").count) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(3, null);
    for (0..130) |i| {
        const domain: []const u32 = switch (i) {
            0, 64, 65, 129 => &.{ 0, 1 },
            else => &.{0},
        };
        _ = try builder.addVariable(0, domain);
    }
    try builder.addCount(0, &.{ 0, 64 }, &.{ 0, 1 }, 2, 2);
    try builder.addCount(0, &.{ 65, 129 }, &.{ 0, 1 }, 2, 2);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .variable_order = .dom_wdeg };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    while (solver.state == .running and solver.phase != .select_wdeg_block) _ = solver.step(1);
    try std.testing.expectEqual(.select_wdeg_block, solver.phase);
    solver.memory.constraint_weights[0] = 3;
    solver.memory.constraint_weights[1] = 2;
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 0), solver.best_variable);
    try std.testing.expectEqual(@as(u32, 64), solver.memory.wdeg_blocks[1].variable);
    try std.testing.expectEqual(@as(u32, 3), solver.memory.degrees[64].value);
    while (solver.state == .running and solver.phase != .schedule) _ = solver.step(1);
    try std.testing.expectEqual(.schedule, solver.phase);
    _ = solver.step(1);
    try std.testing.expectEqual(solver.selection.generation, solver.memory.degrees[64].generation);
    try std.testing.expectEqual(@as(u32, 0), solver.memory.degrees[64].value);
    try untilDecision(solver);
    try std.testing.expectEqual(@as(u32, 65), solver.best_variable);
    try std.testing.expectEqual(@as(u32, 64), solver.memory.count_cache[0].unassigned_xor);
}

test "weighted count activity changes even when quota membership remains pure" {
    if (!@import("config").count) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(3, null);
    for (0..3) |_| _ = try builder.addVariable(0, &.{ 0, 1 });
    try builder.addCount(0, &.{ 0, 1, 2 }, &.{ 0, 1 }, 3, 3);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .variable_order = .dom_wdeg };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    while (solver.state == .running and solver.phase != .select) _ = solver.step(1);
    try std.testing.expectEqual(.select, solver.phase);
    solver.memory.constraint_weights[0] = 3;
    for ([_]u32{ 3, 2, 1 }) |remaining| {
        try untilDecision(solver);
        const cache = solver.memory.count_cache[0];
        try std.testing.expectEqual(solver.selection.generation, cache.unassigned_epoch);
        try std.testing.expectEqual(remaining, cache.unassigned);
        const degree = solver.memory.degrees[solver.best_variable];
        try std.testing.expectEqual(solver.selection.generation, degree.generation);
        try std.testing.expectEqual(@as(u32, if (remaining > 1) 3 else 0), degree.value);
        try std.testing.expectEqual(@as(u32, 3), cache.min);
        try std.testing.expectEqual(@as(u32, 3), cache.max);
        _ = solver.step(1);
    }
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(.solved, solver.state);
}

test "failed hints remain advisory and failures update persistent history" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..3) |_| _ = try builder.addVariable(0, null);
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 } });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 1 }, .{ 1, 0 }, .{ 1, 1 } });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 1, 1 } });
    try builder.addBinary(0, 1, 0);
    try builder.addBinary(0, 2, 1);
    try builder.addBinary(1, 2, 2);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{
        .variable_order = .dom_wdeg,
        .last_conflict = true,
        .value_hints = true,
    };
    const bytes = try std.testing.allocator.alignedAlloc(
        u8,
        .@"16",
        try Solver.size(&compiled, options),
    );
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try solver.setHints(&.{.{ .variable = 0, .value = 0 }});
    while (solver.state == .running) _ = solver.step(7);
    try std.testing.expectEqual(.solved, solver.state);
    try std.testing.expectEqual(@as(u32, 1), solver.memory.assignment[0]);
    try std.testing.expect(solver.failures > 0);
    try std.testing.expectEqual(@as(?u32, 0), solver.selection.last_conflict);
    var sum: u64 = 0;
    for (solver.memory.constraint_weights) |weight| sum += weight;
    try std.testing.expect(sum > 3);
    try solver.reset(&.{}, 42);
    try std.testing.expectEqual(@as(?u32, null), solver.selection.last_conflict);
    try untilDecision(solver);
    try std.testing.expectEqualSlices(u32, &.{ 1, 1, 1 }, solver.memory.constraint_weights);
}
