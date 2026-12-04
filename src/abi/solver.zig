const std = @import("std");
const api = @import("api.zig");
const solver = @import("../core/solver.zig");
const storage = @import("../core/storage.zig");
const reset = @import("../core/reset.zig");

/// Versioned C options. Missing trailing fields retain these defaults.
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

/// Accepts older option prefixes without reading beyond their advertised size.
pub fn options(pointer: ?*const Options) !storage.Options {
    var decoded = Options{};
    if (pointer) |supplied| {
        if (supplied.struct_size < 8 or supplied.abi_version != 1) return error.InvalidArgument;
        const len = @min(supplied.struct_size, @sizeOf(Options));
        @memcpy(std.mem.asBytes(&decoded)[0..len], @as([*]const u8, @ptrCast(supplied))[0..len]);
    }
    if (decoded.flags & ~@as(u32, 127) != 0 or decoded.mode > 2 or decoded.reserved != 0 or
        decoded.flags & 96 == 96)
    {
        return error.InvalidArgument;
    }
    if (!@import("config").advanced_propagation and decoded.flags & 96 != 0) {
        return error.UnsupportedFeature;
    }
    return .{
        .mode = @enumFromInt(decoded.mode),
        .random_ties = decoded.flags & 1 != 0,
        .weighted = decoded.flags & 2 != 0,
        .variable_order = if (decoded.flags & 4 != 0) .dom_wdeg else .mrv,
        .last_conflict = decoded.flags & 8 != 0,
        .value_hints = decoded.flags & 16 != 0,
        .propagation = if (decoded.flags & 64 != 0) .ac4 else if (decoded.flags & 32 != 0) .cached else .ac3,
        .seed = decoded.seed,
        .work_limit = decoded.work_limit,
        .decision_limit = decoded.decision_limit,
        .trail_capacity = decoded.trail_capacity,
        .frame_capacity = decoded.frame_capacity,
        .restarts = decoded.restarts,
        .restriction_capacity = decoded.restriction_capacity,
        .value_capacity = decoded.value_capacity,
    };
}

/// Snapshot layout shared with fitset.h; callers initialize struct_size first.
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
    if (out) |destination| destination.* = Options{};
}

/// Preparation operation; validates the complete hint map before replacing previous hints.
pub fn fitset_set_hints(
    pointer: ?*solver.Solver,
    entries: ?[*]const @import("../core/selection.zig").Hint,
    count: u64,
) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    const Hint = @import("../core/selection.zig").Hint;
    const hints = api.slice(Hint, entries, count) catch |err| return api.status(err);
    instance.setHints(hints) catch |err| return api.status(err);
    return 0;
}

/// Reports the caller-owned workspace required for this model and option set.
pub fn fitset_workspace_size(
    handle: ?*const api.Handle,
    supplied_options: ?*const Options,
    bytes: ?*u64,
    alignment: ?*u32,
) callconv(.c) u32 {
    const compiled = handle orelse return api.status(error.InvalidArgument);
    const required_bytes = bytes orelse return api.status(error.InvalidArgument);
    const required_alignment = alignment orelse return api.status(error.InvalidArgument);
    if (!compiled.compiled) return api.status(error.BadState);
    const decoded = options(supplied_options) catch |err| return api.status(err);
    required_bytes.* = solver.Solver.size(&compiled.model, decoded) catch |err|
        return api.status(err);
    required_alignment.* = 16;
    return 0;
}

/// Borrows the immutable model and workspace; both must outlive the solver.
pub fn fitset_solver_init(
    handle: ?*const api.Handle,
    supplied_options: ?*const Options,
    buffer: ?[*]u8,
    len: u64,
    out: ?*?*solver.Solver,
) callconv(.c) u32 {
    const destination = out orelse return api.status(error.InvalidArgument);
    destination.* = null;
    const compiled = handle orelse return api.status(error.InvalidArgument);
    if (!compiled.compiled) return api.status(error.BadState);
    const memory = buffer orelse return api.status(error.InvalidArgument);
    if (len > std.math.maxInt(usize)) return api.status(error.Overflow);
    if (@intFromPtr(memory) % 16 != 0) return api.status(error.InvalidArgument);
    const decoded = options(supplied_options) catch |err| return api.status(err);
    const workspace = @as([*]align(16) u8, @alignCast(memory))[0..@intCast(len)];
    destination.* = solver.Solver.init(workspace, &compiled.model, decoded) catch |err|
        return api.status(err);
    return 0;
}

/// Consumes at most quantum work units without allocating or calling the host.
pub fn fitset_step(pointer: ?*solver.Solver, quantum: u64, used: ?*u64) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    const consumed = used orelse return api.status(error.InvalidArgument);
    consumed.* = instance.step(quantum);
    return 0;
}

pub fn fitset_next(pointer: ?*solver.Solver) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    instance.next() catch |err| return api.status(err);
    return 0;
}

pub fn fitset_cancel(pointer: ?*solver.Solver) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    instance.cancel();
    return 0;
}

/// Invalidates the solver without freeing the caller's workspace.
pub fn fitset_solver_destroy(pointer: ?*solver.Solver) callconv(.c) void {
    if (pointer) |instance| instance.state = .cancelled;
}

pub fn fitset_metrics(pointer: ?*const solver.Solver, out: ?*Metrics) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    const destination = out orelse return api.status(error.InvalidArgument);
    if (destination.struct_size < @sizeOf(Metrics)) return api.status(error.BufferTooSmall);
    destination.* = .{
        .struct_size = @sizeOf(Metrics),
        .abi_version = 1,
        .state = @intFromEnum(instance.state),
        .reason = instance.limit_reason,
        .work = instance.work,
        .decisions = instance.decisions,
        .failures = instance.failures,
        .trail_peak = instance.trail_peak,
        .restarts = instance.restarts,
        .reserved = 0,
    };
    return 0;
}

/// Copies a solved assignment range; required is expressed in u32 values.
pub fn fitset_read_values(
    pointer: ?*const solver.Solver,
    start: u32,
    len: u64,
    out: ?[*]u32,
    capacity: u64,
    required: ?*u64,
) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    const needed = required orelse return api.status(error.InvalidArgument);
    needed.* = len;
    if (instance.state != .solved) return api.status(error.BadState);
    if (start > instance.memory.assignment.len or len > instance.memory.assignment.len - start) {
        return api.status(error.InvalidArgument);
    }
    if (capacity < len) return api.status(error.BufferTooSmall);
    if (len == 0) return 0;
    const destination = out orelse return api.status(error.InvalidArgument);
    @memcpy(destination[0..@intCast(len)], instance.memory.assignment[start..][0..@intCast(len)]);
    return 0;
}

/// Copies domain bitset words after initialization; required counts u64 words.
pub fn fitset_read_domain(
    pointer: ?*const solver.Solver,
    variable: u32,
    out: ?[*]u64,
    capacity: u64,
    required: ?*u64,
) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    const needed = required orelse return api.status(error.InvalidArgument);
    if (variable >= instance.model.variables.items.len) return api.status(error.InvalidArgument);
    if (!instance.domains_ready) return api.status(error.BadState);
    const domain = instance.model.variables.items[variable];
    needed.* = domain.words;
    if (capacity < domain.words) return api.status(error.BufferTooSmall);
    const destination = out orelse return api.status(error.InvalidArgument);
    @memcpy(
        destination[0..domain.words],
        instance.memory.domains[domain.offset..][0..domain.words],
    );
    return 0;
}

/// Copies root restrictions transactionally; inputs must not alias the workspace.
pub fn fitset_reset(
    pointer: ?*solver.Solver,
    entries: ?[*]const storage.Restriction,
    count: u64,
    values: ?[*]const u32,
    value_count: u64,
    seed: u64,
) callconv(.c) u32 {
    const instance = pointer orelse return api.status(error.InvalidArgument);
    const restrictions = api.slice(storage.Restriction, entries, count) catch |err|
        return api.status(err);
    const data = api.slice(u32, values, value_count) catch |err| return api.status(err);
    reset.flat(instance, restrictions, data, seed) catch |err| return api.status(err);
    return 0;
}
