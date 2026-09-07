const std = @import("std");
/// Bounded reusable block heap for the browser bridge. No OS calls or growth.
/// One 256-byte unit per allocation minimum; alignment up to 256 bytes.
pub const Heap = struct {
    pub const unit = 256;
    memory: []align(unit) u8,
    used: []u8,
    pub fn init(memory: []align(unit) u8, used: []u8) Heap {
        std.debug.assert(used.len >= memory.len / unit);
        @memset(used, 0);
        return .{ .memory = memory, .used = used };
    }
    pub fn allocator(self: *Heap) std.mem.Allocator {
        return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }
    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, _: usize) ?[*]u8 {
        const self: *Heap = @ptrCast(@alignCast(ctx));
        if (alignment.toByteUnits() > unit or len == 0 or len > self.memory.len) return null;
        const n = (len + unit - 1) / unit;
        var run: usize = 0;
        for (self.used[0 .. self.memory.len / unit], 0..) |v, i| {
            run = if (v == 0) run + 1 else 0;
            if (run == n) {
                const start = i + 1 - n;
                @memset(self.used[start .. start + n], 1);
                return self.memory.ptr + start * unit;
            }
        }
        return null;
    }
    fn resize(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) bool {
        return false;
    }
    fn remap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
        return null;
    }
    fn free(ctx: *anyopaque, memory: []u8, _: std.mem.Alignment, _: usize) void {
        const self: *Heap = @ptrCast(@alignCast(ctx));
        const start = (@intFromPtr(memory.ptr) - @intFromPtr(self.memory.ptr)) / unit;
        @memset(self.used[start .. start + (memory.len + unit - 1) / unit], 0);
    }
};
test "bounded heap exhaustion and reuse" {
    var data: [1024]u8 align(256) = undefined;
    var used: [4]u8 = undefined;
    var h = Heap.init(&data, &used);
    const a = h.allocator();
    const p = try a.alloc(u8, 600);
    try std.testing.expectError(error.OutOfMemory, a.alloc(u8, 300));
    a.free(p);
    const q = try a.alloc(u8, 1024);
    a.free(q);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, &used);
}
