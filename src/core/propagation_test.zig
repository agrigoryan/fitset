const std = @import("std");
const Model = @import("model.zig").Model;
const Phase = @import("solver.zig").Phase;
const Solver = @import("solver.zig").Solver;
const Options = @import("storage.zig").Options;
const Policy = @import("propagation.zig").Policy;

fn finish(solver: *Solver, quantum: u64) !void {
    while (solver.state == .running) {
        _ = solver.step(quantum);
        try std.testing.expect(solver.work < 1000000);
    }
}

test "asymmetric chains propagate in both directions after reset with self edges" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..4) |_| _ = try builder.addVariable(0, null);
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 } });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 } });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 0 } });
    try builder.addBinary(0, 1, 0); // A <= B
    try builder.addBinary(2, 1, 1); // C >= B, with the endpoints reversed
    try builder.addBinary(3, 3, 2); // Only zero is on the diagonal.
    var compiled = try builder.compile();
    defer compiled.deinit();
    // One entry per ordinary endpoint, two for the self edge; no duplicate scheduling.
    try std.testing.expectEqual(@as(usize, 6), compiled.incidence.len);
    for ([_]Policy{ .ac3, .cached, .ac4 }) |policy| {
        if (!@import("config").advanced_propagation and policy != .ac3) continue;
        const options = Options{
            .mode = .propagate,
            .propagation = policy,
            .restriction_capacity = 1,
            .value_capacity = 1,
        };
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        var baseline_work: u64 = 0;
        for ([_]u64{ 1, 7, 4096 }) |quantum| {
            try solver.reset(&.{.{ .variable = 2, .values = &.{0} }}, 42);
            try finish(solver, quantum);
            try std.testing.expectEqual(.solved, solver.state);
            try std.testing.expectEqualSlices(u64, &.{ 1, 1, 1, 1 }, solver.memory.domains);
            if (baseline_work == 0) baseline_work = solver.work;
            try std.testing.expectEqual(baseline_work, solver.work);

            try solver.reset(&.{.{ .variable = 0, .values = &.{1} }}, 42);
            try finish(solver, quantum);
            try std.testing.expectEqual(.solved, solver.state);
            try std.testing.expectEqualSlices(u64, &.{ 2, 2, 2, 1 }, solver.memory.domains);
        }
    }
}

test "two target values revise one-word domains without residues in both directions" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(4, null);
    _ = try builder.addVariable(0, null);
    _ = try builder.addVariable(0, null);
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 3 }, .{ 1, 0 }, .{ 2, 2 }, .{ 3, 1 } });
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    for ([_]Policy{ .ac3, .cached, .ac4 }) |policy| {
        if (!@import("config").advanced_propagation and policy != .ac3) continue;
        const options = Options{ .mode = .propagate, .propagation = policy, .restriction_capacity = 1, .value_capacity = 2 };
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        for ([_]u32{ 0, 1 }) |variable| {
            const restriction: []const @import("reset.zig").Input = &.{.{ .variable = variable, .values = &.{ 0, 2 } }};
            const expected: []const u64 = if (variable == 0) &.{ 5, 12 } else &.{ 6, 5 };
            try solver.reset(restriction, 42);
            while (solver.state == .running and solver.phase != .arc_inverse_union) _ = solver.step(1);
            try std.testing.expectEqual(.arc_inverse_union, solver.phase);
            const checks = solver.propagation.support_checks;
            _ = solver.step(1);
            try std.testing.expectEqual(.arc_inverse_union, solver.phase);
            try std.testing.expectEqual(checks + 1, solver.propagation.support_checks);
            try std.testing.expectEqual(@as(u64, 15), solver.memory.domains[1 - variable]);
            try finish(solver, 1);
            try std.testing.expectEqual(.stable, solver.state);
            try std.testing.expect(!solver.propagation.ready);
            try std.testing.expectEqualSlices(u64, expected, solver.memory.domains);
            const work = solver.work;
            try solver.reset(restriction, 42);
            try finish(solver, std.math.maxInt(u64));
            try std.testing.expectEqual(.stable, solver.state);
            try std.testing.expectEqual(work, solver.work);
            try std.testing.expectEqualSlices(u64, expected, solver.memory.domains);
        }
    }
}

test "a high singleton witness can check a one-word target without a source scan" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(65, null);
    _ = try builder.addUniverse(8, null);
    _ = try builder.addVariable(0, &.{64});
    _ = try builder.addVariable(1, &.{ 4, 5, 6 });
    _ = try builder.addRelation(0, 1, &.{.{ 64, 6 }});
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    for ([_]Policy{ .ac3, .cached, .ac4 }) |policy| {
        if (!@import("config").advanced_propagation and policy != .ac3) continue;
        const options = Options{ .mode = .propagate, .propagation = policy, .restriction_capacity = 1, .value_capacity = 2 };
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        for ([_]bool{ false, true }) |unsupported| {
            try solver.reset(if (unsupported) &.{.{ .variable = 1, .values = &.{ 4, 5 } }} else &.{}, 42);
            while (solver.state == .running and solver.phase != .arc_single_source) _ = solver.step(1);
            try std.testing.expectEqual(.arc_single_source, solver.phase);
            try std.testing.expectEqual(@as(u32, 64), solver.value);
            _ = solver.step(1);
            const next: Phase = if (unsupported) .arc_support else .next_task;
            try std.testing.expectEqual(next, solver.phase);
            try std.testing.expect(!solver.propagation.ready);
            try std.testing.expectEqual(@as(u32, 1), solver.memory.cardinalities[0]);
            try finish(solver, 7);
            const expected = if (unsupported) @import("solver.zig").State.unsat else .solved;
            try std.testing.expectEqual(expected, solver.state);
            if (!unsupported) try std.testing.expectEqualSlices(u32, &.{ 64, 6 }, solver.memory.assignment);
        }
    }
}

test "inverse union consumes one live target row per work tick" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(64, null);
    _ = try builder.addVariable(0, &.{ 0, 10, 19, 40, 63 });
    _ = try builder.addVariable(0, &.{ 5, 23, 63 });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 1 }, .{ 10, 5 }, .{ 19, 23 }, .{ 40, 2 }, .{ 63, 5 } });
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .mode = .propagate };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    while (solver.state == .running and solver.phase != .arc_inverse_union) _ = solver.step(1);
    try std.testing.expectEqual(.arc_inverse_union, solver.phase);
    const initial = solver.memory.domains[0];
    const checks = solver.propagation.support_checks;
    for (1..3) |rows| {
        _ = solver.step(1);
        try std.testing.expectEqual(.arc_inverse_union, solver.phase);
        try std.testing.expectEqual(checks + rows, solver.propagation.support_checks);
        try std.testing.expectEqual(initial, solver.memory.domains[0]);
    }
    _ = solver.step(1);
    try std.testing.expectEqual(checks + 3, solver.propagation.support_checks);
    try finish(solver, 7);
    try std.testing.expectEqual(.stable, solver.state);
    try std.testing.expectEqualSlices(u64, &.{ (1 << 10) | (1 << 19) | (1 << 63), (1 << 5) | (1 << 23) }, solver.memory.domains);
}

test "multiword rectangular fixed points agree across propagation policies" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(131, null);
    _ = try builder.addUniverse(66, null);
    _ = try builder.addVariable(0, null);
    _ = try builder.addVariable(1, &.{ 0, 65 });
    var pairs: [131][2]u32 = undefined;
    for (&pairs, 0..) |*pair, index| pair.* = .{ @intCast(index), @intCast(@min(index, 65)) };
    _ = try builder.addRelation(0, 1, &pairs);
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    var baseline: [5]u64 = undefined;
    for ([_]Policy{ .ac3, .cached, .ac4 }, 0..) |policy, index| {
        const options = Options{ .mode = .propagate, .propagation = policy };
        const bytes = try std.testing.allocator.alignedAlloc(
            u8,
            .@"16",
            try Solver.size(&compiled, options),
        );
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        try finish(solver, 1);
        try std.testing.expectEqual(.stable, solver.state);
        try std.testing.expectEqual(@as(u32, 67), solver.memory.cardinalities[0]);
        try std.testing.expectEqual(@as(u32, 2), solver.memory.cardinalities[1]);
        if (index == 0) @memcpy(&baseline, solver.memory.domains);
        try std.testing.expectEqualSlices(u64, &baseline, solver.memory.domains);
    }
}

test "universal relations skip revision only when the target has a live value" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    _ = try builder.addUniverse(65, null);
    _ = try builder.addVariable(0, null);
    _ = try builder.addVariable(1, &.{64});
    var pairs: [130][2]u32 = undefined;
    for (&pairs, 0..) |*pair, i| pair.* = .{ @intCast(i / 65), @intCast(i % 65) };
    const universal = try builder.addRelation(0, 1, &pairs);
    pairs[0] = pairs[1];
    const duplicate = try builder.addRelation(0, 1, &pairs);
    try builder.addBinary(0, 1, universal);
    var compiled = try builder.compile();
    defer compiled.deinit();
    try std.testing.expectEqual(@as(u32, 0), compiled.relations.items[universal].forward_excluded);
    try std.testing.expectEqual(@as(u32, 0), compiled.relations.items[universal].reverse_excluded);
    try std.testing.expectEqual(@as(u32, 1), compiled.relations.items[duplicate].forward_excluded);
    try std.testing.expectEqual(@as(u32, 1), compiled.relations.items[duplicate].reverse_excluded);
    for ([_]Policy{ .ac3, .cached, .ac4 }) |policy| {
        if (!@import("config").advanced_propagation and policy != .ac3) continue;
        const options = Options{ .mode = .propagate, .propagation = policy, .restriction_capacity = 1 };
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        try finish(solver, 1);
        try std.testing.expectEqual(.stable, solver.state);
        try std.testing.expectEqual(@as(u64, 0), solver.propagation.support_checks);
        try std.testing.expect(!solver.propagation.ready);
        try solver.reset(&.{.{ .variable = 1, .values = &.{} }}, 42);
        try finish(solver, 7);
        try std.testing.expectEqual(.unsat, solver.state);
        try std.testing.expect(solver.propagation.support_checks > 0);
    }
}

test "directional support bounds skip dense arcs only above the exclusion bound" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    _ = try builder.addUniverse(65, null);
    _ = try builder.addVariable(0, null);
    _ = try builder.addVariable(1, &.{ 0, 64 });
    var pairs: [128][2]u32 = undefined;
    // The first source row excludes 0 and 1, and the second row excludes nothing.
    for (&pairs, 2..) |*pair, i| pair.* = .{ @intCast(i / 65), @intCast(i % 65) };
    const relation = try builder.addRelation(0, 1, &pairs);
    try builder.addBinary(0, 1, relation);
    var compiled = try builder.compile();
    defer compiled.deinit();
    try std.testing.expectEqual(@as(u32, 2), compiled.relations.items[relation].forward_excluded);
    try std.testing.expectEqual(@as(u32, 1), compiled.relations.items[relation].reverse_excluded);
    try std.testing.expectEqual(@as(u32, 1), compiled.variables.items[0].safe_above);
    try std.testing.expectEqual(@as(u32, 2), compiled.variables.items[1].safe_above);
    for ([_]Policy{ .ac3, .cached, .ac4 }) |policy| {
        if (!@import("config").advanced_propagation and policy != .ac3) continue;
        const options = Options{
            .mode = .propagate,
            .propagation = policy,
            .restriction_capacity = 1,
            .value_capacity = 1,
        };
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        try finish(solver, 1);
        try std.testing.expectEqual(.stable, solver.state);
        try std.testing.expect(solver.propagation.support_checks > 0);
        if (policy == .ac4) try std.testing.expectEqual(@as(u64, 1), solver.propagation.rebuilds);
        try solver.reset(&.{.{ .variable = 1, .values = &.{0} }}, 42);
        while (solver.state == .running and solver.phase != .arc_singleton_prune) {
            _ = solver.step(1);
        }
        try std.testing.expectEqual(.arc_singleton_prune, solver.phase);
        _ = solver.step(1);
        try std.testing.expectEqual(@as(u32, 1), solver.memory.cardinalities[0]);
        if (policy == .ac4) try std.testing.expectEqual(@as(u64, 0), solver.propagation.rebuilds);
        try finish(solver, 7);
        try std.testing.expectEqual(.solved, solver.state);
        try std.testing.expectEqualSlices(u32, &.{ 1, 0 }, solver.memory.assignment);
    }
}

test "sparse revision skips empty words without crossing a word per tick" {
    for ([_]u32{ 2, 8, 64, 65, 130, 193 }) |size| {
        var builder = Model.init(std.testing.allocator);
        defer builder.deinit();
        _ = try builder.addUniverse(size, null);
        _ = try builder.addVariable(0, &.{ 0, size - 1 });
        _ = try builder.addVariable(0, &.{size - 1});
        var pairs: [193][2]u32 = undefined;
        for (pairs[0..size], 0..) |*pair, value| pair.* = .{ @intCast(value), @intCast(value) };
        _ = try builder.addRelation(0, 0, pairs[0..size]);
        try builder.addBinary(0, 1, 0);
        var compiled = try builder.compile();
        defer compiled.deinit();
        for ([_]Policy{ .ac3, .cached, .ac4 }) |policy| {
            if (!@import("config").advanced_propagation and policy != .ac3) continue;
            const options = Options{ .mode = .propagate, .propagation = policy };
            const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
            defer std.testing.allocator.free(bytes);
            const solver = try Solver.init(bytes, &compiled, options);
            const phase: Phase = if (policy == .ac4) .ac4_prune else .arc_value;
            var visits: usize = 0;
            while (solver.state == .running) {
                try std.testing.expect(solver.work < 1000000);
                if (solver.phase == phase and solver.value < size) {
                    visits += 1;
                    const next_word = @min((solver.value / 64 + 1) * 64, size);
                    _ = solver.step(1);
                    try std.testing.expect(solver.value <= next_word);
                } else {
                    _ = solver.step(1);
                }
            }
            try std.testing.expectEqual(.solved, solver.state);
            try std.testing.expectEqualSlices(u32, &.{ size - 1, size - 1 }, solver.memory.assignment);
            for (compiled.variables.items) |variable| {
                for (solver.memory.domains[variable.offset..][0..variable.words], 0..) |word, index| {
                    const expected: u64 = if (index == (size - 1) / 64)
                        @as(u64, 1) << @as(u6, @truncate(size - 1))
                    else
                        0;
                    try std.testing.expectEqual(expected, word);
                }
            }
            if (size > 64) try std.testing.expect(visits <= 2 * compiled.variables.items[0].words + 6);
            const work = solver.work;
            for ([_]u64{ 7, 4096 }) |quantum| {
                try solver.reset(&.{}, 42);
                try finish(solver, quantum);
                try std.testing.expectEqual(.solved, solver.state);
                try std.testing.expectEqual(work, solver.work);
                try std.testing.expectEqualSlices(u32, &.{ size - 1, size - 1 }, solver.memory.assignment);
            }
        }
    }
}

test "cold AC4 uses inverse rows when the target is much smaller" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(8, null);
    _ = try builder.addVariable(0, null);
    _ = try builder.addVariable(0, &.{ 0, 2, 4 });
    var pairs: [8][2]u32 = undefined;
    for (&pairs, 0..) |*pair, value| pair.* = .{ @intCast(value), @intCast((value % 3) * 2) };
    _ = try builder.addRelation(0, 0, &pairs);
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .mode = .propagate, .propagation = .ac4 };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    while (solver.state == .running and solver.phase != .arc_inverse_union) _ = solver.step(1);
    try std.testing.expectEqual(.arc_inverse_union, solver.phase);
    try std.testing.expectEqual(@as(u32, 0), solver.active);
    try std.testing.expectEqual(@as(u64, 3), solver.step(3));
    try std.testing.expectEqual(.next_task, solver.phase);
    try std.testing.expect(!solver.propagation.ready);
    try std.testing.expectEqual(@as(u64, 3), solver.propagation.support_checks);
    // The reverse direction has a larger target and uses ordinary counters.
    try finish(solver, 1);
    try std.testing.expectEqual(.stable, solver.state);
    try std.testing.expectEqual(@as(u64, 1), solver.propagation.rebuilds);
    try std.testing.expectEqualSlices(u64, &.{ 255, 21 }, solver.memory.domains);
}

test "AC4 retires current counters when a one-word target shrinks to two values" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(5, null);
    _ = try builder.addVariable(0, &.{ 0, 1, 2, 3 });
    _ = try builder.addVariable(0, &.{ 0, 1, 2, 3 });
    _ = try builder.addVariable(0, &.{ 0, 1 });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 1, 1 }, .{ 2, 2 }, .{ 3, 3 } });
    try builder.addBinary(0, 1, 0);
    try builder.addBinary(1, 2, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .mode = .propagate, .propagation = .ac4 };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    var current = false;
    var retired = false;
    while (solver.state == .running) {
        try std.testing.expect(solver.work < 1000000);
        if (solver.active == 0 and solver.phase == .ac4_prune) {
            try std.testing.expectEqual(solver.propagation.generation, solver.memory.propagation.arcs[0].generation);
            current = true;
        }
        if (solver.active == 0 and solver.phase == .arc_inverse_union) {
            try std.testing.expect(current);
            try std.testing.expectEqual(@as(u64, 0), solver.memory.propagation.arcs[0].generation);
            retired = true;
        }
        _ = solver.step(1);
    }
    try std.testing.expect(retired);
    try std.testing.expectEqual(.stable, solver.state);
    try std.testing.expectEqualSlices(u64, &.{ 3, 3, 3 }, solver.memory.domains);
}

test "AC4 only rebuilds counters of live values in a sparse multiword arc" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(193, null);
    _ = try builder.addUniverse(130, null);
    _ = try builder.addVariable(0, &.{ 0, 64, 192 });
    _ = try builder.addVariable(1, &.{ 0, 129 });
    _ = try builder.addRelation(0, 1, &.{ .{ 0, 0 }, .{ 64, 129 }, .{ 192, 129 } });
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    const options = Options{ .mode = .propagate, .propagation = .ac4 };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    for ([_]u64{ 1, 7, 4096 }) |quantum| {
        try solver.reset(&.{}, 42);
        try finish(solver, quantum);
        try std.testing.expectEqual(.stable, solver.state);
        try std.testing.expectEqualSlices(u32, &.{ 3, 2 }, solver.memory.cardinalities);
        try std.testing.expectEqual(@as(u64, 2), solver.propagation.rebuilds);
        try std.testing.expectEqual(@as(u64, 3 * 3 + 2 * 4), solver.propagation.support_checks);
    }
}

test "support caches reuse validated supports and AC4 processes removals" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    // One unsupported universe value makes the cardinality shortcut inconclusive.
    _ = try builder.addUniverse(131, null);
    var allowed: [130]u32 = undefined;
    for (&allowed, 0..) |*value, index| value.* = @intCast(index);
    for (0..3) |_| _ = try builder.addVariable(0, &allowed);
    var pairs: [260][2]u32 = undefined;
    for (&pairs, 0..) |*pair, index| {
        const source = index / 2;
        pair.* = .{ @intCast(source), @intCast(source / 2 * 2 + index % 2) };
    }
    _ = try builder.addRelation(0, 0, &pairs);
    try builder.addBinary(0, 1, 0);
    try builder.addBinary(1, 2, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    for ([_]Policy{ .cached, .ac4 }) |policy| {
        const options = Options{ .propagation = policy, .value_hints = true };
        const bytes = try std.testing.allocator.alignedAlloc(
            u8,
            .@"16",
            try Solver.size(&compiled, options),
        );
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        try solver.setHints(&.{
            .{ .variable = 0, .value = 65 },
            .{ .variable = 1, .value = 65 },
            .{ .variable = 2, .value = 65 },
        });
        try finish(solver, 7);
        try std.testing.expectEqual(.solved, solver.state);
        try std.testing.expectEqualSlices(u32, &.{ 65, 65, 65 }, solver.memory.assignment);
        if (policy == .cached) {
            try std.testing.expect(solver.propagation.cache_hits > 0);
        } else {
            try std.testing.expect(solver.propagation.counter_updates > 0);
            try std.testing.expectEqual(@as(u64, 4), solver.propagation.rebuilds);
        }
        const work = solver.work;
        try solver.reset(&.{}, 42);
        try finish(solver, 257);
        try std.testing.expectEqual(work, solver.work);
        try std.testing.expectEqualSlices(u32, &.{ 65, 65, 65 }, solver.memory.assignment);
    }
}

fn failedHintModel() !Model {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    // Three interchangeable alternatives to x=0 require rebuilding counters
    // after undo instead of taking the cold singleton or two-row shortcut.
    _ = try builder.addUniverse(5, null);
    for (0..3) |_| _ = try builder.addVariable(0, &.{ 0, 1, 2, 3 });
    const alternatives = [_]u32{ 1, 2, 3 };
    var xy: [13][2]u32 = undefined;
    var xz: [15][2]u32 = undefined;
    var yz: [10][2]u32 = undefined;
    xy[0] = .{ 0, 0 };
    yz[0] = .{ 0, 0 };
    for (alternatives, 0..) |x, index| {
        xz[index] = .{ 0, x };
        for (0..4) |y| {
            const pair = [2]u32{ x, @intCast(y) };
            xy[1 + index * 4 + y] = pair;
            xz[3 + index * 4 + y] = pair;
        }
        for (alternatives, 0..) |y, offset| yz[1 + index * 3 + offset] = .{ x, y };
    }
    _ = try builder.addRelation(0, 0, &xy);
    _ = try builder.addRelation(0, 0, &xz);
    _ = try builder.addRelation(0, 0, &yz);
    try builder.addBinary(0, 1, 0);
    try builder.addBinary(0, 2, 1);
    try builder.addBinary(1, 2, 2);
    return builder.compile();
}

test "undo invalidates AC4 and cached supports remain safe after failed hints" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var compiled = try failedHintModel();
    defer compiled.deinit();
    for ([_]Policy{ .cached, .ac4 }) |policy| {
        const options = Options{
            .propagation = policy,
            .value_hints = true,
            .variable_order = .dom_wdeg,
            .last_conflict = true,
            .restriction_capacity = 1,
            .value_capacity = 1,
        };
        const bytes = try std.testing.allocator.alignedAlloc(
            u8,
            .@"16",
            try Solver.size(&compiled, options),
        );
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        try solver.setHints(&.{.{ .variable = 0, .value = 0 }});
        try finish(solver, 1);
        try std.testing.expectEqual(.solved, solver.state);
        try std.testing.expect(solver.failures > 0);
        try std.testing.expect(solver.memory.assignment[0] > 0);
        if (policy == .ac4) try std.testing.expect(solver.propagation.rebuilds > 6);

        // For x > 0, y and z must either both be zero or both be positive.
        // In particular undo must not reuse the AC4 snapshot of a previous leaf.
        var expected: u64 = 0;
        for (1..4) |x| {
            for (0..4) |y| {
                for (0..4) |z| {
                    if ((y == 0) == (z == 0)) expected |= @as(u64, 1) << @intCast(x * 16 + y * 4 + z);
                }
            }
        }
        var found: u64 = 0;
        while (solver.state == .solved) {
            const values = solver.memory.assignment;
            for (values) |value| try std.testing.expect(value <= 3);
            const index = values[0] * 16 + values[1] * 4 + values[2];
            const bit = @as(u64, 1) << @intCast(index);
            try std.testing.expect(found & bit == 0);
            found |= bit;
            const failures = solver.failures;
            const generation = solver.propagation.generation;
            try solver.next();
            try std.testing.expectEqual(failures, solver.failures);
            try std.testing.expectEqual(generation + 1, solver.propagation.generation);
            try finish(solver, 1);
        }
        try std.testing.expectEqual(.unsat, solver.state);
        try std.testing.expectEqual(expected, found);

        try solver.reset(&.{.{ .variable = 0, .values = &.{0} }}, 42);
        try finish(solver, 7);
        try std.testing.expectEqual(.unsat, solver.state);
        try solver.reset(&.{}, 42);
        try finish(solver, 257);
        try std.testing.expectEqual(.solved, solver.state);
    }
}

test "AC4 skips absent counters and rebuilds restored values after a failed hint" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var compiled = try failedHintModel();
    defer compiled.deinit();
    const options = Options{ .propagation = .ac4, .value_hints = true };
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", try Solver.size(&compiled, options));
    defer std.testing.allocator.free(bytes);
    const solver = try Solver.init(bytes, &compiled, options);
    try solver.setHints(&.{.{ .variable = 0, .value = 0 }});
    var skipped_absent = false;
    var checked_restored = false;
    while (solver.state == .running) {
        try std.testing.expect(solver.work < 1000000);
        if (solver.phase == .ac4_reverse and solver.propagation.reverse_word == 0) {
            const binary = compiled.binaries.items[solver.active / 2];
            const relation = compiled.relations.items[binary.relation];
            const reverse = if (solver.active % 2 == 0) relation.reverse else relation.forward;
            const allowed = reverse[solver.propagation.removed_value];
            const live = solver.memory.domains[compiled.variables.items[solver.x].offset];
            if (allowed & ~live != 0) skipped_absent = true;
            _ = solver.step(1);
            const supports = allowed & live;
            try std.testing.expectEqual(supports, solver.propagation.support_bits);
            if (supports == 0) {
                try std.testing.expectEqual(.ac4_reverse, solver.phase);
            } else {
                try std.testing.expectEqual(.ac4_decrement, solver.phase);
                if (@popCount(supports) == 1) {
                    _ = solver.step(1);
                    try std.testing.expectEqual(.ac4_reverse, solver.phase);
                }
            }
            continue;
        }
        if (solver.phase == .ac4_prune and solver.value == 0) {
            // Counters must be exact for every live value before pruning, including
            // values resurrected by undo. Absent counters are intentionally ignored.
            const binary = compiled.binaries.items[solver.active / 2];
            const relation = compiled.relations.items[binary.relation];
            const rows = if (solver.active % 2 == 0) relation.forward else relation.reverse;
            const source = solver.memory.domains[compiled.variables.items[solver.x].offset];
            const target = solver.memory.domains[compiled.variables.items[solver.y].offset];
            const arc = solver.memory.propagation.arcs[solver.active];
            try std.testing.expectEqual(solver.propagation.generation, arc.generation);
            for (0..4) |value| {
                if (source & (@as(u64, 1) << @intCast(value)) == 0) continue;
                try std.testing.expectEqual(@as(u32, @popCount(rows[value] & target)), solver.memory.propagation.supports[arc.offset + value]);
                if (solver.propagation.generation > 1 and solver.y == 0 and solver.x == 1 and value > 0)
                    checked_restored = true;
            }
        }
        _ = solver.step(1);
    }
    try std.testing.expect(skipped_absent);
    try std.testing.expect(checked_restored);
    try std.testing.expect(solver.failures > 0);
    try std.testing.expectEqual(.solved, solver.state);
    const chosen = solver.memory.assignment[0];
    try std.testing.expect(chosen > 0);
    const work = solver.work;
    for ([_]u64{ 7, 4096 }) |quantum| {
        try solver.reset(&.{}, 42);
        try finish(solver, quantum);
        try std.testing.expectEqual(.solved, solver.state);
        try std.testing.expectEqual(work, solver.work);
        try std.testing.expectEqual(chosen, solver.memory.assignment[0]);
    }
}

test "every observed propagation phase can be cancelled and reset without stale support state" {
    if (!@import("config").advanced_propagation) return error.SkipZigTest;
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(4, null);
    for (0..3) |_| _ = try builder.addVariable(0, &.{ 0, 1, 2 });
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 0 }, .{ 1, 1 }, .{ 2, 2 } });
    try builder.addBinary(0, 1, 0);
    try builder.addBinary(1, 2, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    for ([_]Policy{ .cached, .ac4 }) |policy| {
        const options = Options{ .propagation = policy, .value_hints = true };
        const bytes = try std.testing.allocator.alignedAlloc(
            u8,
            .@"16",
            try Solver.size(&compiled, options),
        );
        defer std.testing.allocator.free(bytes);
        const solver = try Solver.init(bytes, &compiled, options);
        try solver.setHints(&.{.{ .variable = 0, .value = 2 }});
        var seen = [_]bool{false} ** std.meta.fields(@import("solver.zig").Phase).len;
        var baseline_work: u64 = 0;
        while (solver.state == .running) {
            const phase_index = @intFromEnum(solver.phase);
            if (!seen[phase_index]) {
                seen[phase_index] = true;
                solver.cancel();
                try std.testing.expectEqual(@as(u64, 0), solver.step(1));
                try solver.reset(&.{}, 42);
                try finish(solver, 257);
                try std.testing.expectEqual(.solved, solver.state);
                try std.testing.expectEqualSlices(u32, &.{ 2, 2, 2 }, solver.memory.assignment);
                if (baseline_work == 0) baseline_work = solver.work;
                try std.testing.expectEqual(baseline_work, solver.work);
                try solver.reset(&.{}, 42);
            } else {
                _ = solver.step(1);
            }
        }
        try std.testing.expectEqual(.solved, solver.state);
        if (policy == .ac4) {
            try std.testing.expect(seen[@intFromEnum(@import("solver.zig").Phase.ac4_decrement)]);
        }
    }
}

test "optional propagation workspace rejects disabled features and short buffers" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    for (0..2) |_| _ = try builder.addVariable(0, null);
    _ = try builder.addRelation(0, 0, &.{ .{ 0, 1 }, .{ 1, 0 } });
    try builder.addBinary(0, 1, 0);
    var compiled = try builder.compile();
    defer compiled.deinit();
    for ([_]Policy{ .cached, .ac4 }) |policy| {
        const options = Options{ .propagation = policy, .trail_capacity = 0, .frame_capacity = 0 };
        if (!@import("config").advanced_propagation) {
            try std.testing.expectError(error.UnsupportedFeature, Solver.size(&compiled, options));
            continue;
        }
        const required = try Solver.size(&compiled, options);
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", required);
        defer std.testing.allocator.free(bytes);
        try std.testing.expectError(
            error.BufferTooSmall,
            Solver.init(bytes[0 .. required - 1], &compiled, options),
        );
        const solver = try Solver.init(bytes, &compiled, options);
        try finish(solver, 1);
        try std.testing.expectEqual(.resource_limit, solver.state);
    }
}
