const std = @import("std");
const md = @import("model.zig");
const sl = @import("solver.zig");
const st = @import("storage.zig");
test "reset pins, unpinning, cancellation, transactional failure and capacity" {
    var b = md.Model.init(std.testing.allocator);
    defer b.deinit();
    _ = try b.addUniverse(65, null);
    _ = try b.addVariable(0, &.{ 0, 64 });
    var m = try b.compile();
    defer m.deinit();
    const o = st.Options{ .restriction_capacity = 1, .value_capacity = 2 };
    const buffer = try std.testing.allocator.alignedAlloc(u8, .@"16", try sl.Solver.size(&m, o));
    defer std.testing.allocator.free(buffer);
    const s = try sl.Solver.init(buffer, &m, o);
    try std.testing.expectEqual(@as(u64, 0), s.step(0));
    s.cancel();
    try std.testing.expectEqual(sl.State.cancelled, s.state);
    try s.reset(&.{.{ .variable = 0, .values = &.{ 64, 64 } }}, 42);
    while (s.state == .running) _ = s.step(1);
    try std.testing.expectEqual(sl.State.solved, s.state);
    try std.testing.expectEqual(@as(u32, 64), s.memory.assignment[0]);
    const prior = s.work;
    try std.testing.expectError(error.InvalidArgument, s.reset(&.{.{ .variable = 1, .values = &.{0} }}, 0));
    try std.testing.expectEqual(prior, s.work);
    try std.testing.expectEqual(sl.State.solved, s.state);
    try s.reset(&.{.{ .variable = 0, .values = &.{} }}, 42);
    while (s.state == .running) _ = s.step(7);
    try std.testing.expectEqual(sl.State.unsat, s.state);
    try s.reset(&.{}, 42);
    while (s.state == .running) _ = s.step(257);
    try std.testing.expectEqual(sl.State.solved, s.state);
}

test "count fixed point does not requeue unchanged singleton domains" {
    if (!@import("config").count) return error.SkipZigTest;
    var b = md.Model.init(std.testing.allocator);
    defer b.deinit();
    _ = try b.addUniverse(2, null);
    _ = try b.addVariable(0, &.{1});
    try b.addCount(0, &.{0}, &.{1}, 1, 1);
    var m = try b.compile();
    defer m.deinit();
    const o = st.Options{ .work_limit = 1000 };
    const buf = try std.testing.allocator.alignedAlloc(u8, .@"16", try sl.Solver.size(&m, o));
    defer std.testing.allocator.free(buf);
    const s = try sl.Solver.init(buf, &m, o);
    while (s.state == .running) _ = s.step(1);
    try std.testing.expectEqual(sl.State.solved, s.state);
}

test "word boundaries, shared model, canaries and every-unit invariants" {
    for ([_]u32{ 1, 63, 64, 65, 255, 256, 257 }) |n| {
        var b = md.Model.init(std.testing.allocator);
        defer b.deinit();
        _ = try b.addUniverse(n, null);
        for (0..3) |_| _ = try b.addVariable(0, &.{ 0, n - 1 });
        _ = try b.addRelation(0, 0, &.{ .{ 0, n - 1 }, .{ n - 1, 0 } });
        try b.addBinary(0, 1, 0);
        try b.addBinary(1, 2, 0);
        try b.addBinary(2, 0, 0);
        var m = try b.compile();
        defer m.deinit();
        const o = st.Options{ .trail_capacity = 100, .frame_capacity = 8 };
        const size = try sl.Solver.size(&m, o);
        const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", size + 32);
        defer std.testing.allocator.free(bytes);
        @memset(bytes, 0xa5);
        const s = try sl.Solver.init(@alignCast(bytes[16 .. 16 + size]), &m, o);
        const other = try std.testing.allocator.alignedAlloc(u8, .@"16", size);
        defer std.testing.allocator.free(other);
        const t = try sl.Solver.init(other, &m, o);
        while (s.state == .running or t.state == .running) {
            if (s.state == .running) {
                const work = s.work;
                const phase = s.phase;
                s.cancel();
                try std.testing.expectEqual(sl.State.cancelled, s.state);
                try std.testing.expectEqual(@as(u64, 0), s.step(1));
                try std.testing.expectEqual(work, s.work);
                try std.testing.expectEqual(phase, s.phase);
                // Test-only resume of the same checkpoint; public callers use reset.
                s.state = .running;
            }
            _ = s.step(1);
            if (s.work % 7 == 0 or s.state != .running) {
                _ = t.step(s.work - t.work);
                try std.testing.expectEqual(s.work, t.work);
                try std.testing.expectEqual(s.phase, t.phase);
                try std.testing.expectEqual(s.rng.state, t.rng.state);
                try std.testing.expectEqual(s.trail_len, t.trail_len);
                try std.testing.expectEqual(s.frame_len, t.frame_len);
                if (s.domains_ready) {
                    try std.testing.expectEqualSlices(u64, s.memory.domains, t.memory.domains);
                    try std.testing.expectEqualSlices(u32, s.memory.cardinalities, t.memory.cardinalities);
                }
            }
            if (s.domains_ready) for (m.variables.items, 0..) |v, i| {
                var card: u32 = 0;
                for (s.memory.domains[v.offset..][0..v.words]) |word| card += @popCount(word);
                try std.testing.expectEqual(card, s.memory.cardinalities[i]);
                if (n % 64 != 0) try std.testing.expectEqual(@as(u64, 0), s.memory.domains[v.offset + v.words - 1] >> @as(u6, @intCast(n % 64)));
            };
            if (s.domains_ready and s.phase != .clear_queue) {
                var queued: usize = 0;
                for (s.memory.queued, 0..) |flag, task| {
                    var occurrences: usize = 0;
                    for (0..s.qlen) |j| if (s.memory.queue[(s.qhead + j) % s.memory.queue.len] == task) {
                        occurrences += 1;
                    };
                    try std.testing.expectEqual(@as(usize, flag), occurrences);
                    queued += flag;
                }
                try std.testing.expectEqual(s.qlen, queued);
            }
            try std.testing.expect(s.work < 100000);
        }
        try std.testing.expectEqual(if (n == 1) sl.State.solved else sl.State.unsat, s.state);
        try std.testing.expectEqual(s.state, t.state);
        try std.testing.expectEqual(s.work, t.work);
        try std.testing.expectEqual(s.rng.state, t.rng.state);
        try std.testing.expectEqualSlices(u8, &(.{0xa5} ** 16), bytes[0..16]);
        try std.testing.expectEqualSlices(u8, &(.{0xa5} ** 16), bytes[16 + size ..]);
    }
}
