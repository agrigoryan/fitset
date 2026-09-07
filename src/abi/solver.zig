const std = @import("std");
const api = @import("api.zig");
const sl = @import("../core/solver.zig");
const st = @import("../core/storage.zig");
pub const Options = extern struct {
    struct_size: u32 = @sizeOf(Options),
    abi_version: u32 = 1,
    mode: u32 = 1,
    flags: u32 = 0,
    seed: u64 = 42,
    work_limit: u64 = 0,
    decision_limit: u64 = 0,
    trail_capacity: u32 = 65536,
    frame_capacity: u32 = 1024,
    restarts: u32 = 0,
    restriction_capacity: u32 = 0,
    value_capacity: u32 = 0,
    reserved: u32 = 0,
};
pub fn options(p: ?*const Options) !st.Options {
    var o = Options{};
    if (p) |v| {
        if (v.struct_size < 8 or v.abi_version != 1) return error.InvalidArgument;
        const n = @min(v.struct_size, @sizeOf(Options));
        @memcpy(std.mem.asBytes(&o)[0..n], @as([*]const u8, @ptrCast(v))[0..n]);
    }
    if (o.flags & ~@as(u32, 3) != 0 or o.mode > 2 or o.reserved != 0) return error.InvalidArgument;
    return .{ .mode = @enumFromInt(o.mode), .random_ties = o.flags & 1 != 0, .weighted = o.flags & 2 != 0, .seed = o.seed, .work_limit = o.work_limit, .decision_limit = o.decision_limit, .trail_capacity = o.trail_capacity, .frame_capacity = o.frame_capacity, .restarts = o.restarts, .restriction_capacity = o.restriction_capacity, .value_capacity = o.value_capacity };
}
pub const Metrics = extern struct {
    struct_size: u32,
    abi_version: u32,
    state: u32,
    reason: u32,
    work: u64,
    decisions: u64,
    failures: u64,
    trail_peak: u64,
    restarts: u32,
    reserved: u32,
};
pub fn fitset_options_default(out: ?*Options) callconv(.c) void {
    if (out) |p| p.* = Options{};
}
pub fn fitset_workspace_size(h: ?*const api.Handle, o: ?*const Options, bytes: ?*u64, alignment: ?*u32) callconv(.c) u32 {
    const m = h orelse return api.status(error.InvalidArgument);
    const b = bytes orelse return api.status(error.InvalidArgument);
    const a = alignment orelse return api.status(error.InvalidArgument);
    if (!m.compiled) return api.status(error.BadState);
    const opts = options(o) catch |e| return api.status(e);
    b.* = sl.Solver.size(&m.model, opts) catch |e| return api.status(e);
    a.* = 16;
    return 0;
}
pub fn fitset_solver_init(h: ?*const api.Handle, o: ?*const Options, buffer: ?[*]u8, len: u64, out: ?*?*sl.Solver) callconv(.c) u32 {
    const dst = out orelse return api.status(error.InvalidArgument);
    dst.* = null;
    const m = h orelse return api.status(error.InvalidArgument);
    if (!m.compiled) return api.status(error.BadState);
    const p = buffer orelse return api.status(error.InvalidArgument);
    if (len > std.math.maxInt(usize)) return api.status(error.Overflow);
    if (@intFromPtr(p) % 16 != 0) return api.status(error.InvalidArgument);
    const opts = options(o) catch |e| return api.status(e);
    dst.* = sl.Solver.init(@as([*]align(16) u8, @alignCast(p))[0..@intCast(len)], &m.model, opts) catch |e| return api.status(e);
    return 0;
}
pub fn fitset_step(p: ?*sl.Solver, quantum: u64, used: ?*u64) callconv(.c) u32 {
    const s = p orelse return api.status(error.InvalidArgument);
    const u = used orelse return api.status(error.InvalidArgument);
    u.* = s.step(quantum);
    return 0;
}
pub fn fitset_cancel(p: ?*sl.Solver) callconv(.c) u32 {
    const s = p orelse return api.status(error.InvalidArgument);
    s.cancel();
    return 0;
}
pub fn fitset_solver_destroy(p: ?*sl.Solver) callconv(.c) void {
    if (p) |s| s.state = .cancelled;
}
pub fn fitset_metrics(p: ?*const sl.Solver, out: ?*Metrics) callconv(.c) u32 {
    const s = p orelse return api.status(error.InvalidArgument);
    const dst = out orelse return api.status(error.InvalidArgument);
    if (dst.struct_size < @sizeOf(Metrics)) return api.status(error.BufferTooSmall);
    dst.* = .{ .struct_size = @sizeOf(Metrics), .abi_version = 1, .state = @intFromEnum(s.state), .reason = s.limit_reason, .work = s.work, .decisions = s.decisions, .failures = s.failures, .trail_peak = s.trail_peak, .restarts = s.restarts, .reserved = 0 };
    return 0;
}
pub fn fitset_read_values(p: ?*const sl.Solver, start: u32, len: u64, out: ?[*]u32, capacity: u64, required: ?*u64) callconv(.c) u32 {
    const s = p orelse return api.status(error.InvalidArgument);
    const needed = required orelse return api.status(error.InvalidArgument);
    needed.* = len;
    if (s.state != .solved) return api.status(error.BadState);
    if (start > s.memory.assignment.len or len > s.memory.assignment.len - start) return api.status(error.InvalidArgument);
    if (capacity < len) return api.status(error.BufferTooSmall);
    if (len == 0) return 0;
    const dst = out orelse return api.status(error.InvalidArgument);
    @memcpy(dst[0..@intCast(len)], s.memory.assignment[start..][0..@intCast(len)]);
    return 0;
}
pub fn fitset_read_domain(p: ?*const sl.Solver, variable: u32, out: ?[*]u64, capacity: u64, required: ?*u64) callconv(.c) u32 {
    const s = p orelse return api.status(error.InvalidArgument);
    const needed = required orelse return api.status(error.InvalidArgument);
    if (variable >= s.model.variables.items.len) return api.status(error.InvalidArgument);
    if (!s.domains_ready) return api.status(error.BadState);
    const v = s.model.variables.items[variable];
    needed.* = v.words;
    if (capacity < v.words) return api.status(error.BufferTooSmall);
    const dst = out orelse return api.status(error.InvalidArgument);
    @memcpy(dst[0..v.words], s.memory.domains[v.offset..][0..v.words]);
    return 0;
}
pub fn fitset_reset(p: ?*sl.Solver, entries: ?[*]const st.Restriction, count: u64, values: ?[*]const u32, value_count: u64, seed: u64) callconv(.c) u32 {
    const s = p orelse return api.status(error.InvalidArgument);
    const restrictions = api.slice(st.Restriction, entries, count) catch |e| return api.status(e);
    const data = api.slice(u32, values, value_count) catch |e| return api.status(e);
    @import("../core/reset.zig").flat(s, restrictions, data, seed) catch |e| return api.status(e);
    return 0;
}
