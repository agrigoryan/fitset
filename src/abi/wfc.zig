const api = @import("api.zig");
const wfc = @import("../wfc/grid.zig");

fn build(
    callbacks: api.Callbacks,
    variants: []const wfc.Variant,
    grid: wfc.Grid,
    adjacency: []const wfc.Adjacency,
    sockets: bool,
    quotas: []const wfc.Quota,
) !*api.Handle {
    if (!@import("config").wfc) return error.UnsupportedFeature;
    const handle = try api.create(callbacks);
    errdefer api.destroy(handle);
    const allocator = handle.allocator();
    const pairs = if (sockets)
        try wfc.socketAdjacency(allocator, variants, grid.dimensions, adjacency)
    else
        null;
    defer if (pairs) |expanded| allocator.free(expanded);

    handle.variants = try allocator.dupe(wfc.Variant, variants);
    handle.model = try wfc.compileWithQuotas(
        allocator,
        variants,
        grid,
        pairs orelse adjacency,
        quotas,
    );
    handle.compiled = true;
    return handle;
}

/// Copies authored data into an owned model. With sockets == 1, rules name sockets.
pub fn fitset_wfc_compile(
    callbacks: ?*const api.Callbacks,
    variants: ?[*]const wfc.Variant,
    count: u64,
    grid: ?*const wfc.Grid,
    rules: ?[*]const wfc.Adjacency,
    rule_count: u64,
    sockets: u32,
    out: ?*?*api.Handle,
) callconv(.c) u32 {
    const destination = out orelse return api.status(error.InvalidArgument);
    destination.* = null;
    if (!@import("config").wfc) return api.status(error.UnsupportedFeature);
    if (sockets > 1) return api.status(error.InvalidArgument);
    const host = callbacks orelse return api.status(error.InvalidArgument);
    const topology = grid orelse return api.status(error.InvalidArgument);
    const authored_variants = api.slice(wfc.Variant, variants, count) catch |err|
        return api.status(err);
    const adjacency = api.slice(wfc.Adjacency, rules, rule_count) catch |err|
        return api.status(err);
    destination.* = build(
        host.*,
        authored_variants,
        topology.*,
        adjacency,
        sockets == 1,
        &.{},
    ) catch |err| return api.status(err);
    return 0;
}

/// Copies the solver-value-to-authored-variant mapping in its original order.
pub fn fitset_wfc_variants(
    handle: ?*const api.Handle,
    out: ?[*]wfc.Variant,
    capacity: u64,
    required: ?*u64,
) callconv(.c) u32 {
    const compiled = handle orelse return api.status(error.InvalidArgument);
    const needed = required orelse return api.status(error.InvalidArgument);
    if (!compiled.compiled or compiled.variants.len == 0) return api.status(error.BadState);
    needed.* = compiled.variants.len;
    if (capacity < compiled.variants.len) return api.status(error.BufferTooSmall);
    const destination = out orelse return api.status(error.InvalidArgument);
    @memcpy(destination[0..compiled.variants.len], compiled.variants);
    return 0;
}

/// Compiles WFC with variant-count quotas; requires the count-enabled profile.
pub fn fitset_wfc_compile_quotas(
    callbacks: ?*const api.Callbacks,
    variants: ?[*]const wfc.Variant,
    count: u64,
    grid: ?*const wfc.Grid,
    rules: ?[*]const wfc.Adjacency,
    rule_count: u64,
    sockets: u32,
    quotas: ?[*]const wfc.Quota,
    quota_count: u64,
    out: ?*?*api.Handle,
) callconv(.c) u32 {
    const destination = out orelse return api.status(error.InvalidArgument);
    destination.* = null;
    if (!@import("config").wfc or !@import("config").count) {
        return api.status(error.UnsupportedFeature);
    }
    if (sockets > 1) return api.status(error.InvalidArgument);
    const host = callbacks orelse return api.status(error.InvalidArgument);
    const topology = grid orelse return api.status(error.InvalidArgument);
    const authored_variants = api.slice(wfc.Variant, variants, count) catch |err|
        return api.status(err);
    const adjacency = api.slice(wfc.Adjacency, rules, rule_count) catch |err|
        return api.status(err);
    const counts = api.slice(wfc.Quota, quotas, quota_count) catch |err| return api.status(err);
    destination.* = build(
        host.*,
        authored_variants,
        topology.*,
        adjacency,
        sockets == 1,
        counts,
    ) catch |err| return api.status(err);
    return 0;
}
