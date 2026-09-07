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
