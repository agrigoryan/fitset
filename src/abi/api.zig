const std = @import("std");
const md = @import("../core/model.zig");
pub const Status = enum(u32) { ok, invalid_argument, out_of_memory, unsupported_feature, overflow, buffer_too_small, bad_state };
pub fn status(e: anyerror) u32 {
    return @intFromEnum(switch (e) {
        error.OutOfMemory => Status.out_of_memory,
        error.UnsupportedFeature => .unsupported_feature,
        error.Overflow => .overflow,
        error.BufferTooSmall => .buffer_too_small,
        error.BadState => .bad_state,
        else => .invalid_argument,
    });
}
pub const Callbacks = extern struct {
    context: ?*anyopaque,
    allocate: ?*const fn (?*anyopaque, u64, u32) callconv(.c) ?*anyopaque,
    release: ?*const fn (?*anyopaque, ?*anyopaque, u64, u32) callconv(.c) void,
};
pub const Handle = struct {
    callbacks: Callbacks,
    model: md.Model,
    compiled: bool,
    variants: []@import("../wfc/tiles.zig").Variant = &.{},
    pub fn allocator(h: *Handle) std.mem.Allocator {
        return .{ .ptr = &h.callbacks, .vtable = &vtable };
    }
};
const vtable = std.mem.Allocator.VTable{ .alloc = alloc, .free = free, .resize = resize, .remap = remap };
fn alloc(ctx: *anyopaque, len: usize, a: std.mem.Alignment, _: usize) ?[*]u8 {
    const cb: *Callbacks = @ptrCast(@alignCast(ctx));
    const p = cb.allocate.?(cb.context, len, @intCast(a.toByteUnits())) orelse return null;
    if (@intFromPtr(p) % a.toByteUnits() != 0) {
        cb.release.?(cb.context, p, len, @intCast(a.toByteUnits()));
        return null;
    }
    return @ptrCast(p);
}
fn free(ctx: *anyopaque, buf: []u8, a: std.mem.Alignment, _: usize) void {
    const cb: *Callbacks = @ptrCast(@alignCast(ctx));
    cb.release.?(cb.context, buf.ptr, buf.len, @intCast(a.toByteUnits()));
}
fn resize(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) bool {
    return false;
}
fn remap(_: *anyopaque, _: []u8, _: std.mem.Alignment, _: usize, _: usize) ?[*]u8 {
    return null;
}
pub fn create(cb: Callbacks) !*Handle {
    if (cb.allocate == null or cb.release == null) return error.InvalidArgument;
    const p = cb.allocate.?(cb.context, @sizeOf(Handle), @alignOf(Handle)) orelse return error.OutOfMemory;
    if (@intFromPtr(p) % @alignOf(Handle) != 0) {
        cb.release.?(cb.context, p, @sizeOf(Handle), @alignOf(Handle));
        return error.InvalidArgument;
    }
    const h: *Handle = @ptrCast(@alignCast(p));
    h.callbacks = cb;
    h.model = md.Model.init(h.allocator());
    h.compiled = false;
    h.variants = &.{};
    return h;
}
pub fn destroy(h: *Handle) void {
    const cb = h.callbacks;
    h.allocator().free(h.variants);
    h.model.deinit();
    cb.release.?(cb.context, h, @sizeOf(Handle), @alignOf(Handle));
}
pub fn slice(comptime T: type, p: ?[*]const T, n: u64) ![]const T {
    if (n > std.math.maxInt(usize) / @sizeOf(T)) return error.Overflow;
    if (n == 0) return &.{};
    return (p orelse return error.InvalidArgument)[0..@intCast(n)];
}
pub fn fitset_builder_create(cb: ?*const Callbacks, out: ?*?*Handle) callconv(.c) u32 {
    const dst = out orelse return status(error.InvalidArgument);
    dst.* = null;
    dst.* = create((cb orelse return status(error.InvalidArgument)).*) catch |e| return status(e);
    return 0;
}
pub fn fitset_builder_destroy(h: ?*Handle) callconv(.c) void {
    if (h) |p| destroy(p);
}
pub fn fitset_model_destroy(h: ?*Handle) callconv(.c) void {
    if (h) |p| destroy(p);
}
pub fn fitset_add_universe(h: ?*Handle, n: u32, weights: ?[*]const u32, out: ?*u32) callconv(.c) u32 {
    const p = h orelse return status(error.InvalidArgument);
    const dst = out orelse return status(error.InvalidArgument);
    if (p.compiled) return status(error.BadState);
    dst.* = p.model.addUniverse(n, if (weights) |w| w[0..n] else null) catch |e| return status(e);
    return 0;
}
pub fn fitset_add_variable(h: ?*Handle, u: u32, values: ?[*]const u32, len: u64, full: u32, out: ?*u32) callconv(.c) u32 {
    const p = h orelse return status(error.InvalidArgument);
    const dst = out orelse return status(error.InvalidArgument);
    if (p.compiled) return status(error.BadState);
    if (full > 1 or (full == 1 and len != 0)) return status(error.InvalidArgument);
    const v = slice(u32, values, len) catch |e| return status(e);
    dst.* = p.model.addVariable(u, if (full == 1) null else v) catch |e| return status(e);
    return 0;
}
pub fn fitset_add_relation(h: ?*Handle, x: u32, y: u32, pairs: ?[*]const [2]u32, len: u64, out: ?*u32) callconv(.c) u32 {
    const p = h orelse return status(error.InvalidArgument);
    const dst = out orelse return status(error.InvalidArgument);
    if (p.compiled) return status(error.BadState);
    const v = slice([2]u32, pairs, len) catch |e| return status(e);
    dst.* = p.model.addRelation(x, y, v) catch |e| return status(e);
    return 0;
}
pub fn fitset_add_binary(h: ?*Handle, x: u32, y: u32, r: u32) callconv(.c) u32 {
    const p = h orelse return status(error.InvalidArgument);
    if (p.compiled) return status(error.BadState);
    p.model.addBinary(x, y, r) catch |e| return status(e);
    return 0;
}
pub fn fitset_compile(h: ?*Handle, out: ?*?*Handle) callconv(.c) u32 {
    const dst = out orelse return status(error.InvalidArgument);
    dst.* = null;
    const p = h orelse return status(error.InvalidArgument);
    if (p.compiled) return status(error.BadState);
    const c = create(p.callbacks) catch |e| return status(e);
    c.model = p.model.compileWithAllocator(c.allocator()) catch |e| {
        destroy(c);
        return status(e);
    };
    c.compiled = true;
    dst.* = c;
    return 0;
}
pub fn fitset_model_bytes(h: ?*const Handle, out: ?*u64) callconv(.c) u32 {
    const p = h orelse return status(error.InvalidArgument);
    const dst = out orelse return status(error.InvalidArgument);
    if (!p.compiled) return status(error.BadState);
    const bytes = p.model.allocatedBytes() catch |e| return status(e);
    const mapping = std.math.mul(u64, p.variants.len, @sizeOf(@import("../wfc/tiles.zig").Variant)) catch return status(error.Overflow);
    const total = std.math.add(u64, bytes, @sizeOf(Handle)) catch return status(error.Overflow);
    dst.* = std.math.add(u64, total, mapping) catch return status(error.Overflow);
    return 0;
}
pub fn fitset_model_variables(h: ?*const Handle) callconv(.c) u32 {
    return if (h) |p| @intCast(p.model.variables.items.len) else 0;
}
pub fn fitset_abi_version() callconv(.c) u32 {
    return 1;
}
pub fn fitset_capabilities() callconv(.c) u32 {
    return 1 | (if (@import("config").wfc) @as(u32, 2) else 0) | (if (@import("config").count) @as(u32, 4) else 0);
}

pub fn fitset_add_count(h: ?*Handle, universe: u32, scope: ?[*]const u32, scope_len: u64, members: ?[*]const u32, member_len: u64, lo: u32, hi: u32) callconv(.c) u32 {
    if (!@import("config").count) return status(error.UnsupportedFeature);
    const p = h orelse return status(error.InvalidArgument);
    if (p.compiled) return status(error.BadState);
    const variables = slice(u32, scope, scope_len) catch |e| return status(e);
    const values = slice(u32, members, member_len) catch |e| return status(e);
    p.model.addCount(universe, variables, values, lo, hi) catch |e| return status(e);
    return 0;
}
