pub const panic = @import("panic.zig").handler;
const root = @import("root.zig");
comptime {
    _ = @import("c.zig");
}
const Heap = root.Heap;
const std = @import("std");
const growth = @import("config").wasm_growth;
const max_heap = (if (growth) @as(usize, 32) else 8) * 1024 * 1024;
extern var __heap_base: u8;
var used: [max_heap / 256]u8 = undefined;
var heap: Heap = undefined;
var ready = false;
fn allocator() std.mem.Allocator {
    if (!ready) {
        const start = std.mem.alignForward(usize, @intFromPtr(&__heap_base), 256);
        const p: [*]align(256) u8 = @ptrFromInt(start);
        heap = Heap.init(p[0 .. 8 * 1024 * 1024], &used);
        ready = true;
    }
    return .{ .ptr = &heap, .vtable = &.{ .alloc = heapAllocate, .resize = heapResize, .remap = heapRemap, .free = heapFree } };
}
fn heapAllocate(_: *anyopaque, len: usize, alignment: std.mem.Alignment, ra: usize) ?[*]u8 {
    const a = heap.allocator();
    if (a.rawAlloc(len, alignment, ra)) |p| return p;
    if (!growth or len > max_heap or heap.memory.len == max_heap) return null;
    const target = @min(max_heap, @max(heap.memory.len * 2, heap.memory.len + len));
    const end = @intFromPtr(heap.memory.ptr) + target;
    const pages = (end + 65535) / 65536;
    const current = @wasmMemorySize(0);
    if (pages > current and @wasmMemoryGrow(0, pages - current) == -1) return null;
    heap.memory = heap.memory.ptr[0..target];
    return a.rawAlloc(len, alignment, ra);
}
fn heapResize(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) bool {
    return false;
}
fn heapRemap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
    return null;
}
fn heapFree(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ra: usize) void {
    heap.allocator().rawFree(memory, alignment, ra);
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

const api = root.abi;
const sl = root.solver;
fn allocateCallback(_: ?*anyopaque, len: u64, alignment: u32) callconv(.c) ?*anyopaque {
    if (len > @import("std").math.maxInt(usize) or alignment > 256) return null;
    const memory = allocator().rawAlloc(@intCast(len), @import("std").mem.Alignment.fromByteUnits(256), @returnAddress()) orelse return null;
    return @ptrCast(memory);
}
fn releaseCallback(_: ?*anyopaque, p: ?*anyopaque, len: u64, _: u32) callconv(.c) void {
    if (p) |memory| allocator().rawFree(@as([*]u8, @ptrCast(memory))[0..@intCast(len)], @import("std").mem.Alignment.fromByteUnits(256), @returnAddress());
}
const callbacks = api.Callbacks{ .context = null, .allocate = allocateCallback, .release = releaseCallback };
pub export fn fitset_wasm_builder_create(out: *?*api.Handle) u32 {
    return api.fitset_builder_create(&callbacks, out);
}
pub export fn fitset_wasm_wfc_compile(variants: ?[*]const root.wfc.Variant, n: u32, grid: *const root.wfc.Grid, rules: ?[*]const root.wfc.Adjacency, rn: u32, sockets: u32, out: *?*api.Handle) u32 {
    return root.wfc_abi.fitset_wfc_compile(&callbacks, variants, n, grid, rules, rn, sockets, out);
}
pub export fn fitset_wasm_solver_create(model: *const api.Handle, options: *const root.solver_abi.Options, out: *?*sl.Solver) u32 {
    out.* = null;
    if (!model.compiled) return api.status(error.BadState);
    const o = root.solver_abi.options(options) catch |e| return api.status(e);
    const n = sl.Solver.size(&model.model, o) catch |e| return api.status(e);
    const memory = allocator().alignedAlloc(u8, .@"16", n) catch |e| return api.status(e);
    out.* = sl.Solver.init(memory, &model.model, o) catch |e| {
        allocator().free(memory);
        return api.status(e);
    };
    return 0;
}
pub export fn fitset_wasm_solver_destroy(s: *sl.Solver) void {
    const n = sl.Solver.size(s.model, s.options) catch unreachable;
    allocator().free(@as([*]align(16) u8, @ptrCast(@alignCast(s)))[0..n]);
}
pub export fn fitset_wasm_options_size() u32 {
    return @sizeOf(root.solver_abi.Options);
}
pub export fn fitset_wasm_metrics_size() u32 {
    return @sizeOf(root.solver_abi.Metrics);
}
pub export fn fitset_wasm_wfc_quotas(variants: ?[*]const root.wfc.Variant, n: u32, grid: *const root.wfc.Grid, rules: ?[*]const root.wfc.Adjacency, rn: u32, sockets: u32, quotas: ?[*]const root.wfc.Quota, qn: u32, out: *?*api.Handle) u32 {
    return root.wfc_abi.fitset_wfc_compile_quotas(&callbacks, variants, n, grid, rules, rn, sockets, quotas, qn, out);
}
