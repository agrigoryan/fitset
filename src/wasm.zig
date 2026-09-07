const root = @import("root.zig");
const Heap = root.Heap;
var storage: [8 * 1024 * 1024]u8 align(256) = undefined;
var used: [storage.len / 256]u8 = undefined;
var heap: Heap = undefined;
var ready = false;
fn allocator() @import("std").mem.Allocator {
    if (!ready) {
        heap = Heap.init(&storage, &used);
        ready = true;
    }
    return heap.allocator();
}
pub export fn fitset_wasm_alloc(len: u32) u32 {
    if (len == 0) return 0;
    const p = allocator().alloc(u8, len) catch return 0;
    return @intCast(@intFromPtr(p.ptr));
}
pub export fn fitset_wasm_free(ptr: u32, len: u32) void {
    if (ptr == 0 or len == 0) return;
    allocator().free(@as([*]u8, @ptrFromInt(ptr))[0..len]);
}
comptime {
    @import("std").testing.refAllDecls(root);
}
