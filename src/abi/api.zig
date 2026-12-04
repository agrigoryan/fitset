const std = @import("std");
const model = @import("../core/model.zig");
const Variant = @import("../wfc/tiles.zig").Variant;

/// Stable status codes shared with fitset.h.
pub const Status = enum(u32) {
    ok,
    invalid_argument,
    out_of_memory,
    unsupported_feature,
    overflow,
    buffer_too_small,
    bad_state,
};

pub fn status(err: anyerror) u32 {
    return @intFromEnum(switch (err) {
        error.OutOfMemory => Status.out_of_memory,
        error.UnsupportedFeature => .unsupported_feature,
        error.Overflow => .overflow,
        error.BufferTooSmall => .buffer_too_small,
        error.BadState => .bad_state,
        else => .invalid_argument,
    });
}

/// Both callbacks are required. Their context must outlive every derived model.
pub const Callbacks = extern struct {
    context: ?*anyopaque,
    allocate: ?*const fn (?*anyopaque, u64, u32) callconv(.c) ?*anyopaque,
    release: ?*const fn (?*anyopaque, ?*anyopaque, u64, u32) callconv(.c) void,
};

/// Owns its model and WFC mapping using a stable copy of the host callbacks.
pub const Handle = struct {
    callbacks: Callbacks,
    model: model.Model,
    compiled: bool,
    variants: []Variant = &.{},

    pub fn allocator(handle: *Handle) std.mem.Allocator {
        return .{ .ptr = &handle.callbacks, .vtable = &vtable };
    }
};

const vtable = std.mem.Allocator.VTable{
    .alloc = alloc,
    .free = free,
    .resize = resize,
    .remap = remap,
};

fn alloc(context: *anyopaque, len: usize, alignment: std.mem.Alignment, _: usize) ?[*]u8 {
    const callbacks: *Callbacks = @ptrCast(@alignCast(context));
    const byte_alignment: u32 = @intCast(alignment.toByteUnits());
    const memory = callbacks.allocate.?(callbacks.context, len, byte_alignment) orelse return null;
    if (@intFromPtr(memory) % alignment.toByteUnits() != 0) {
        callbacks.release.?(callbacks.context, memory, len, byte_alignment);
        return null;
    }
    return @ptrCast(memory);
}

fn free(context: *anyopaque, buffer: []u8, alignment: std.mem.Alignment, _: usize) void {
    const callbacks: *Callbacks = @ptrCast(@alignCast(context));
    callbacks.release.?(
        callbacks.context,
        buffer.ptr,
        buffer.len,
        @intCast(alignment.toByteUnits()),
    );
}

// The host ABI has no resize operation; std.mem.Allocator falls back to copying.
fn resize(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) bool {
    return false;
}

fn remap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
    return null;
}

pub fn create(callbacks: Callbacks) !*Handle {
    if (callbacks.allocate == null or callbacks.release == null) return error.InvalidArgument;
    const memory = callbacks.allocate.?(callbacks.context, @sizeOf(Handle), @alignOf(Handle)) orelse
        return error.OutOfMemory;
    if (@intFromPtr(memory) % @alignOf(Handle) != 0) {
        callbacks.release.?(callbacks.context, memory, @sizeOf(Handle), @alignOf(Handle));
        return error.InvalidArgument;
    }
    const handle: *Handle = @ptrCast(@alignCast(memory));
    handle.callbacks = callbacks;
    handle.model = model.Model.init(handle.allocator());
    handle.compiled = false;
    handle.variants = &.{};
    return handle;
}

pub fn destroy(handle: *Handle) void {
    const callbacks = handle.callbacks;
    handle.allocator().free(handle.variants);
    handle.model.deinit();
    callbacks.release.?(callbacks.context, handle, @sizeOf(Handle), @alignOf(Handle));
}

/// Checks pointer/length pairs; a null pointer is accepted only for an empty slice.
pub fn slice(comptime T: type, pointer: ?[*]const T, len: u64) ![]const T {
    if (len > std.math.maxInt(usize) / @sizeOf(T)) return error.Overflow;
    if (len == 0) return &.{};
    return (pointer orelse return error.InvalidArgument)[0..@intCast(len)];
}

/// Creates an owned builder; failures clear the output handle.
pub fn fitset_builder_create(callbacks: ?*const Callbacks, out: ?*?*Handle) callconv(.c) u32 {
    const destination = out orelse return status(error.InvalidArgument);
    destination.* = null;
    destination.* = create((callbacks orelse return status(error.InvalidArgument)).*) catch |err|
        return status(err);
    return 0;
}

pub fn fitset_builder_destroy(handle: ?*Handle) callconv(.c) void {
    if (handle) |builder| destroy(builder);
}

/// Destroy all solvers borrowing this model before releasing it.
pub fn fitset_model_destroy(handle: ?*Handle) callconv(.c) void {
    if (handle) |compiled| destroy(compiled);
}

/// A null weights pointer selects uniform weights; supplied weights are copied.
pub fn fitset_add_universe(
    handle: ?*Handle,
    size: u32,
    weights: ?[*]const u32,
    out: ?*u32,
) callconv(.c) u32 {
    const builder = handle orelse return status(error.InvalidArgument);
    const destination = out orelse return status(error.InvalidArgument);
    if (builder.compiled) return status(error.BadState);
    const supplied_weights = if (weights) |values| values[0..size] else null;
    destination.* = builder.model.addUniverse(size, supplied_weights) catch |err|
        return status(err);
    return 0;
}

/// `full == 1` selects the whole universe and requires an empty values slice.
pub fn fitset_add_variable(
    handle: ?*Handle,
    universe: u32,
    values: ?[*]const u32,
    len: u64,
    full: u32,
    out: ?*u32,
) callconv(.c) u32 {
    const builder = handle orelse return status(error.InvalidArgument);
    const destination = out orelse return status(error.InvalidArgument);
    if (builder.compiled) return status(error.BadState);
    if (full > 1 or (full == 1 and len != 0)) return status(error.InvalidArgument);
    const domain = slice(u32, values, len) catch |err| return status(err);
    destination.* = builder.model.addVariable(universe, if (full == 1) null else domain) catch |err|
        return status(err);
    return 0;
}

pub fn fitset_add_relation(
    handle: ?*Handle,
    from_universe: u32,
    to_universe: u32,
    pairs: ?[*]const [2]u32,
    len: u64,
    out: ?*u32,
) callconv(.c) u32 {
    const builder = handle orelse return status(error.InvalidArgument);
    const destination = out orelse return status(error.InvalidArgument);
    if (builder.compiled) return status(error.BadState);
    const allowed_pairs = slice([2]u32, pairs, len) catch |err| return status(err);
    destination.* = builder.model.addRelation(from_universe, to_universe, allowed_pairs) catch |err|
        return status(err);
    return 0;
}

pub fn fitset_add_binary(handle: ?*Handle, from: u32, to: u32, relation: u32) callconv(.c) u32 {
    const builder = handle orelse return status(error.InvalidArgument);
    if (builder.compiled) return status(error.BadState);
    builder.model.addBinary(from, to, relation) catch |err| return status(err);
    return 0;
}

/// Creates an immutable copy that remains valid after its builder is destroyed.
pub fn fitset_compile(handle: ?*Handle, out: ?*?*Handle) callconv(.c) u32 {
    const destination = out orelse return status(error.InvalidArgument);
    destination.* = null;
    const builder = handle orelse return status(error.InvalidArgument);
    if (builder.compiled) return status(error.BadState);
    const compiled = create(builder.callbacks) catch |err| return status(err);
    compiled.model = builder.model.compileWithAllocator(compiled.allocator()) catch |err| {
        destroy(compiled);
        return status(err);
    };
    compiled.compiled = true;
    destination.* = compiled;
    return 0;
}

/// Reports owned allocation sizes, including the handle and any WFC mapping.
pub fn fitset_model_bytes(handle: ?*const Handle, out: ?*u64) callconv(.c) u32 {
    const compiled = handle orelse return status(error.InvalidArgument);
    const destination = out orelse return status(error.InvalidArgument);
    if (!compiled.compiled) return status(error.BadState);
    const bytes = compiled.model.allocatedBytes() catch |err| return status(err);
    const mapping = std.math.mul(u64, compiled.variants.len, @sizeOf(Variant)) catch
        return status(error.Overflow);
    const total = std.math.add(u64, bytes, @sizeOf(Handle)) catch return status(error.Overflow);
    destination.* = std.math.add(u64, total, mapping) catch return status(error.Overflow);
    return 0;
}

pub fn fitset_model_variables(handle: ?*const Handle) callconv(.c) u32 {
    return if (handle) |compiled| @intCast(compiled.model.variables.items.len) else 0;
}

pub fn fitset_abi_version() callconv(.c) u32 {
    return 1;
}

pub fn fitset_capabilities() callconv(.c) u32 {
    const wfc: u32 = if (@import("config").wfc) 2 else 0;
    const count: u32 = if (@import("config").count) 4 else 0;
    const propagation: u32 = if (@import("config").advanced_propagation) 8 | 16 else 0;
    return 1 | 32 | wfc | count | propagation; // Core and solution enumeration.
}

pub fn fitset_add_count(
    handle: ?*Handle,
    universe: u32,
    scope: ?[*]const u32,
    scope_len: u64,
    members: ?[*]const u32,
    member_len: u64,
    lo: u32,
    hi: u32,
) callconv(.c) u32 {
    if (!@import("config").count) return status(error.UnsupportedFeature);
    const builder = handle orelse return status(error.InvalidArgument);
    if (builder.compiled) return status(error.BadState);
    const variables = slice(u32, scope, scope_len) catch |err| return status(err);
    const values = slice(u32, members, member_len) catch |err| return status(err);
    builder.model.addCount(universe, variables, values, lo, hi) catch |err| return status(err);
    return 0;
}
