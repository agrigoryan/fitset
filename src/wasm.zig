//! Browser allocation bridge. Native C exports share this instance's bounded heap.

const std = @import("std");
const root = @import("root.zig");
const Heap = root.Heap;
const api = root.abi;
const solver = root.solver;
const growth = @import("config").wasm_growth;
const max_heap = (if (growth) @as(usize, 32) else 8) * 1024 * 1024;

pub const panic = @import("panic.zig").handler;

comptime {
    _ = @import("c.zig");
}

// The linker places the heap after static data and the reserved stack.
extern var __heap_base: u8;
var used: [max_heap / 256]u8 = undefined;
var heap: Heap = undefined;
var ready = false;

const callbacks = api.Callbacks{
    .context = null,
    .allocate = allocateCallback,
    .release = releaseCallback,
};

fn allocator() std.mem.Allocator {
    if (!ready) {
        const start = std.mem.alignForward(usize, @intFromPtr(&__heap_base), 256);
        const memory: [*]align(256) u8 = @ptrFromInt(start);
        heap = Heap.init(memory[0 .. 8 * 1024 * 1024], &used);
        ready = true;
    }
    return .{
        .ptr = &heap,
        .vtable = &.{
            .alloc = heapAllocate,
            .resize = heapResize,
            .remap = heapRemap,
            .free = heapFree,
        },
    };
}

fn heapAllocate(
    _: *anyopaque,
    len: usize,
    alignment: std.mem.Alignment,
    return_address: usize,
) ?[*]u8 {
    const backing_allocator = heap.allocator();
    if (backing_allocator.rawAlloc(len, alignment, return_address)) |memory| return memory;
    if (!growth or len > max_heap or heap.memory.len == max_heap) return null;

    // Only the opt-in artifact grows memory. JavaScript must refresh its views afterward.
    const target = @min(max_heap, @max(heap.memory.len * 2, heap.memory.len + len));
    const end = @intFromPtr(heap.memory.ptr) + target;
    const pages = (end + 65535) / 65536;
    const current = @wasmMemorySize(0);
    if (pages > current and @wasmMemoryGrow(0, pages - current) == -1) return null;
    heap.memory = heap.memory.ptr[0..target];
    return backing_allocator.rawAlloc(len, alignment, return_address);
}

fn heapResize(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) bool {
    return false;
}

fn heapRemap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
    return null;
}

fn heapFree(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, return_address: usize) void {
    heap.allocator().rawFree(memory, alignment, return_address);
}

/// Allocates staging memory; zero signals an empty request or allocation failure.
pub export fn fitset_wasm_alloc(len: u32) u32 {
    if (len == 0) return 0;
    const memory = allocator().alloc(u8, len) catch return 0;
    return @intCast(@intFromPtr(memory.ptr));
}

/// Releases a staging allocation using its original pointer and byte length.
pub export fn fitset_wasm_free(ptr: u32, len: u32) void {
    if (ptr == 0 or len == 0) return;
    allocator().free(@as([*]u8, @ptrFromInt(ptr))[0..len]);
}

fn allocateCallback(_: ?*anyopaque, len: u64, alignment: u32) callconv(.c) ?*anyopaque {
    if (len > std.math.maxInt(usize) or alignment > 256) return null;
    const memory = allocator().rawAlloc(
        @intCast(len),
        std.mem.Alignment.fromByteUnits(256),
        @returnAddress(),
    ) orelse return null;
    return @ptrCast(memory);
}

fn releaseCallback(_: ?*anyopaque, pointer: ?*anyopaque, len: u64, _: u32) callconv(.c) void {
    if (pointer) |memory| {
        allocator().rawFree(
            @as([*]u8, @ptrCast(memory))[0..@intCast(len)],
            std.mem.Alignment.fromByteUnits(256),
            @returnAddress(),
        );
    }
}

pub export fn fitset_wasm_builder_create(out: *?*api.Handle) u32 {
    return api.fitset_builder_create(&callbacks, out);
}

pub export fn fitset_wasm_wfc_compile(
    variants: ?[*]const root.wfc.Variant,
    variant_count: u32,
    grid: *const root.wfc.Grid,
    rules: ?[*]const root.wfc.Adjacency,
    rule_count: u32,
    sockets: u32,
    out: *?*api.Handle,
) u32 {
    return root.wfc_abi.fitset_wfc_compile(
        &callbacks,
        variants,
        variant_count,
        grid,
        rules,
        rule_count,
        sockets,
        out,
    );
}

/// Owns the workspace on behalf of JavaScript; the model remains borrowed.
pub export fn fitset_wasm_solver_create(
    model: *const api.Handle,
    options: *const root.solver_abi.Options,
    out: *?*solver.Solver,
) u32 {
    out.* = null;
    if (!model.compiled) return api.status(error.BadState);
    const decoded = root.solver_abi.options(options) catch |err| return api.status(err);
    const workspace_size = solver.Solver.size(&model.model, decoded) catch |err|
        return api.status(err);
    const memory = allocator().alignedAlloc(u8, .@"16", workspace_size) catch |err|
        return api.status(err);
    out.* = solver.Solver.init(memory, &model.model, decoded) catch |err| {
        allocator().free(memory);
        return api.status(err);
    };
    return 0;
}

/// Frees the bridge-owned workspace, including the solver stored at its start.
pub export fn fitset_wasm_solver_destroy(instance: *solver.Solver) void {
    const workspace_size = solver.Solver.size(instance.model, instance.options) catch unreachable;
    const workspace: [*]align(16) u8 = @ptrCast(@alignCast(instance));
    allocator().free(workspace[0..workspace_size]);
}

pub export fn fitset_wasm_options_size() u32 {
    return @sizeOf(root.solver_abi.Options);
}

pub export fn fitset_wasm_metrics_size() u32 {
    return @sizeOf(root.solver_abi.Metrics);
}

pub export fn fitset_wasm_wfc_quotas(
    variants: ?[*]const root.wfc.Variant,
    variant_count: u32,
    grid: *const root.wfc.Grid,
    rules: ?[*]const root.wfc.Adjacency,
    rule_count: u32,
    sockets: u32,
    quotas: ?[*]const root.wfc.Quota,
    quota_count: u32,
    out: *?*api.Handle,
) u32 {
    return root.wfc_abi.fitset_wfc_compile_quotas(
        &callbacks,
        variants,
        variant_count,
        grid,
        rules,
        rule_count,
        sockets,
        quotas,
        quota_count,
        out,
    );
}
