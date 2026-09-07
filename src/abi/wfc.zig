const api = @import("api.zig");
const wfc = @import("../wfc/grid.zig");
fn build(cb: api.Callbacks, variants: []const wfc.Variant, grid: wfc.Grid, adjacency: []const wfc.Adjacency, sockets: bool, quotas: []const wfc.Quota) !*api.Handle {
    if (!@import("config").wfc) return error.UnsupportedFeature;
    const h = try api.create(cb);
    errdefer api.destroy(h);
    const a = h.allocator();
    const pairs = if (sockets) try wfc.socketAdjacency(a, variants, grid.dimensions, adjacency) else null;
    defer if (pairs) |p| a.free(p);
    h.variants = try a.dupe(wfc.Variant, variants);
    h.model = try wfc.compileWithQuotas(a, variants, grid, pairs orelse adjacency, quotas);
    h.compiled = true;
    return h;
}
pub fn fitset_wfc_compile(cb: ?*const api.Callbacks, variants: ?[*]const wfc.Variant, count: u64, grid: ?*const wfc.Grid, rules: ?[*]const wfc.Adjacency, rule_count: u64, sockets: u32, out: ?*?*api.Handle) callconv(.c) u32 {
    const dst = out orelse return api.status(error.InvalidArgument);
    dst.* = null;
    if (!@import("config").wfc) return api.status(error.UnsupportedFeature);
    if (sockets > 1) return api.status(error.InvalidArgument);
    const allocator = cb orelse return api.status(error.InvalidArgument);
    const g = grid orelse return api.status(error.InvalidArgument);
    const v = api.slice(wfc.Variant, variants, count) catch |e| return api.status(e);
    const r = api.slice(wfc.Adjacency, rules, rule_count) catch |e| return api.status(e);
    dst.* = build(allocator.*, v, g.*, r, sockets == 1, &.{}) catch |e| return api.status(e);
    return 0;
}
pub fn fitset_wfc_variants(h: ?*const api.Handle, out: ?[*]wfc.Variant, capacity: u64, required: ?*u64) callconv(.c) u32 {
    const p = h orelse return api.status(error.InvalidArgument);
    const n = required orelse return api.status(error.InvalidArgument);
    if (!p.compiled or p.variants.len == 0) return api.status(error.BadState);
    n.* = p.variants.len;
    if (capacity < p.variants.len) return api.status(error.BufferTooSmall);
    const dst = out orelse return api.status(error.InvalidArgument);
    @memcpy(dst[0..p.variants.len], p.variants);
    return 0;
}

pub fn fitset_wfc_compile_quotas(cb: ?*const api.Callbacks, variants: ?[*]const wfc.Variant, count: u64, grid: ?*const wfc.Grid, rules: ?[*]const wfc.Adjacency, rule_count: u64, sockets: u32, quotas: ?[*]const wfc.Quota, quota_count: u64, out: ?*?*api.Handle) callconv(.c) u32 {
    const dst = out orelse return api.status(error.InvalidArgument);
    dst.* = null;
    if (!@import("config").wfc or !@import("config").count) return api.status(error.UnsupportedFeature);
    if (sockets > 1) return api.status(error.InvalidArgument);
    const allocator = cb orelse return api.status(error.InvalidArgument);
    const g = grid orelse return api.status(error.InvalidArgument);
    const v = api.slice(wfc.Variant, variants, count) catch |e| return api.status(e);
    const r = api.slice(wfc.Adjacency, rules, rule_count) catch |e| return api.status(e);
    const q = api.slice(wfc.Quota, quotas, quota_count) catch |e| return api.status(e);
    dst.* = build(allocator.*, v, g.*, r, sockets == 1, q) catch |e| return api.status(e);
    return 0;
}
