const std = @import("std");
const md = @import("model.zig");
pub const Options = struct {
    mode: enum(u32) { propagate, complete, greedy } = .complete,
    random_ties: bool = false,
    weighted: bool = false,
    seed: u64 = 42,
    work_limit: u64 = 0,
    decision_limit: u64 = 0,
    trail_capacity: u32 = 65536,
    frame_capacity: u32 = 1024,
    restarts: u32 = 0,
    restriction_capacity: u32 = 0,
    value_capacity: u32 = 0,
};
pub const Trail = struct { word: usize, old: u64, variable: u32 };
pub const Frame = struct { variable: u32, value: u32, marker: usize, alternative: bool };
pub const Restriction = extern struct { variable: u32, offset: u32, len: u32 };
pub const Storage = struct {
    assignment: []u32,
    domains: []u64,
    cardinalities: []u32,
    queue: []u32,
    queued: []u8,
    trail: []Trail,
    frames: []Frame,
    restrictions: []Restriction,
    values: []u32,
    pub fn layout(l: *Layout, m: *const md.Model, o: Options) !Storage {
        return .{
            .assignment = try l.take(u32, m.variables.items.len),
            .domains = try l.take(u64, m.domains.items.len),
            .cardinalities = try l.take(u32, m.variables.items.len),
            .queue = try l.take(u32, m.tasks()),
            .queued = try l.take(u8, m.tasks()),
            .trail = try l.take(Trail, o.trail_capacity),
            .frames = try l.take(Frame, o.frame_capacity),
            .restrictions = try l.take(Restriction, o.restriction_capacity),
            .values = try l.take(u32, o.value_capacity),
        };
    }
};
pub const Layout = struct {
    offset: usize = 0,
    buffer: ?[]align(16) u8 = null,
    pub fn take(l: *Layout, comptime T: type, n: usize) error{ Overflow, BufferTooSmall }![]T {
        const pad = (@alignOf(T) - l.offset % @alignOf(T)) % @alignOf(T);
        const start = std.math.add(usize, l.offset, pad) catch return error.Overflow;
        const bytes = std.math.mul(usize, n, @sizeOf(T)) catch return error.Overflow;
        l.offset = std.math.add(usize, start, bytes) catch return error.Overflow;
        if (l.buffer) |buffer| {
            if (l.offset > buffer.len) return error.BufferTooSmall;
            return @as([*]T, @ptrCast(@alignCast(buffer.ptr + start)))[0..n];
        }
        return &.{};
    }
};
test "workspace sizing, exact capacity and checked overflow" {
    var m = md.Model.init(std.testing.allocator);
    defer m.deinit();
    _ = try m.addUniverse(65, null);
    _ = try m.addVariable(0, null);
    var query = Layout{};
    _ = try Storage.layout(&query, &m, .{});
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", query.offset);
    defer std.testing.allocator.free(bytes);
    var good = Layout{ .buffer = bytes };
    _ = try Storage.layout(&good, &m, .{});
    var short = Layout{ .buffer = bytes[0 .. bytes.len - 1] };
    try std.testing.expectError(error.BufferTooSmall, Storage.layout(&short, &m, .{}));
    var huge = Layout{};
    try std.testing.expectError(error.Overflow, huge.take(u64, std.math.maxInt(usize)));
}
