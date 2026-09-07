const std = @import("std");
const md = @import("../core/model.zig");
pub const Variant = @import("tiles.zig").Variant;
pub const Grid = extern struct { width: u32, height: u32, depth: u32, dimensions: u32, periodic: u32 };
pub const Adjacency = extern struct { axis: u32, from: u32, to: u32 };
pub const SocketRule = Adjacency;
pub fn volume(g: Grid) !u32 {
    if ((g.dimensions != 2 and g.dimensions != 3) or g.width == 0 or g.height == 0 or g.depth == 0 or (g.dimensions == 2 and g.depth != 1) or g.periodic >= (@as(u32, 1) << @intCast(g.dimensions))) return error.InvalidArgument;
    const wh = std.math.mul(u32, g.width, g.height) catch return error.Overflow;
    const n = std.math.mul(u32, wh, g.depth) catch return error.Overflow;
    if (n == std.math.maxInt(u32)) return error.Overflow;
    return n;
}
pub const Quota = extern struct {
    scope: ?[*]const u32,
    scope_len: u64,
    members: ?[*]const u32,
    member_len: u64,
    lo: u32,
    hi: u32,
};
pub fn compile(a: std.mem.Allocator, variants: []const Variant, g: Grid, adjacency: []const Adjacency) !md.Model {
    return compileWithQuotas(a, variants, g, adjacency, &.{});
}
pub fn compileWithQuotas(a: std.mem.Allocator, variants: []const Variant, g: Grid, adjacency: []const Adjacency, quotas: []const Quota) !md.Model {
    if (!@import("config").wfc) return error.UnsupportedFeature;
    const n = try volume(g);
    if (variants.len == 0 or variants.len >= std.math.maxInt(u32)) return error.InvalidArgument;
    for (variants) |v| if (v.weight == 0) return error.InvalidArgument;
    for (adjacency) |p| if (p.axis >= g.dimensions or p.from >= variants.len or p.to >= variants.len) return error.InvalidArgument;
    var builder = md.Model.init(a);
    defer builder.deinit();
    const weights = try a.alloc(u32, variants.len);
    defer a.free(weights);
    for (variants, weights) |v, *w| w.* = v.weight;
    _ = try builder.addUniverse(@intCast(variants.len), weights);
    for (0..n) |_| _ = try builder.addVariable(0, null);
    var relations: [3]u32 = undefined;
    var pairs: std.ArrayList([2]u32) = .empty;
    defer pairs.deinit(a);
    for (0..g.dimensions) |axis| {
        pairs.clearRetainingCapacity();
        for (adjacency) |p| if (p.axis == axis) {
            try pairs.append(a, .{ p.from, p.to });
        };
        relations[axis] = try builder.addRelation(0, 0, pairs.items);
    }
    const sizes = [_]u32{ g.width, g.height, g.depth };
    const strides = [_]u32{ 1, g.width, g.width * g.height };
    for (0..n) |index| {
        const i: u32 = @intCast(index);
        for (0..g.dimensions) |axis| {
            const coord = i / strides[axis] % sizes[axis];
            const neighbor = if (coord + 1 < sizes[axis]) i + strides[axis] else if (g.periodic & (@as(u32, 1) << @intCast(axis)) != 0) i - (sizes[axis] - 1) * strides[axis] else continue;
            try builder.addBinary(i, neighbor, relations[axis]);
        }
    }
    for (quotas) |q| {
        if (q.scope_len > std.math.maxInt(usize) / 4 or q.member_len > std.math.maxInt(usize) / 4) return error.Overflow;
        const scope = if (q.scope_len == 0) &.{} else (q.scope orelse return error.InvalidArgument)[0..@intCast(q.scope_len)];
        const members = if (q.member_len == 0) &.{} else (q.members orelse return error.InvalidArgument)[0..@intCast(q.member_len)];
        try builder.addCount(0, scope, members, q.lo, q.hi);
    }
    return builder.compile();
}
pub fn socketAdjacency(a: std.mem.Allocator, variants: []const Variant, dimensions: u32, rules: []const SocketRule) ![]Adjacency {
    if (dimensions != 2 and dimensions != 3) return error.InvalidArgument;
    if (variants.len >= std.math.maxInt(u32)) return error.Overflow;
    for (rules) |r| if (r.axis >= dimensions) return error.InvalidArgument;
    var out: std.ArrayList(Adjacency) = .empty;
    errdefer out.deinit(a);
    for (variants, 0..) |from, x| for (variants, 0..) |to, y| for (0..dimensions) |axis| {
        for (rules) |r| if (r.axis == axis and r.from == from.sockets[axis * 2] and r.to == to.sockets[axis * 2 + 1]) {
            try out.append(a, .{ .axis = @intCast(axis), .from = @intCast(x), .to = @intCast(y) });
            break;
        };
    };
    return out.toOwnedSlice(a);
}
test "periodic length-one edge uses diagonal semantics" {
    if (!@import("config").wfc) return error.SkipZigTest;
    const variants = [_]Variant{ .{ .tile = 0, .rotation = 0, .weight = 1, .sockets = .{0} ** 6 }, .{ .tile = 1, .rotation = 0, .weight = 1, .sockets = .{0} ** 6 } };
    var m = try compile(std.testing.allocator, &variants, .{ .width = 1, .height = 1, .depth = 1, .dimensions = 2, .periodic = 1 }, &.{ .{ .axis = 0, .from = 0, .to = 1 }, .{ .axis = 0, .from = 1, .to = 0 } });
    defer m.deinit();
    try std.testing.expectEqual(@as(u64, 0), m.domains.items[0]);
}

fn allocationFixture(a: std.mem.Allocator) !void {
    const variants = [_]Variant{.{ .tile = 0, .rotation = 0, .weight = 1, .sockets = .{0} ** 6 }};
    const adjacency = try socketAdjacency(a, &variants, 2, &.{ .{ .axis = 0, .from = 0, .to = 0 }, .{ .axis = 1, .from = 0, .to = 0 } });
    defer a.free(adjacency);
    var m = try compile(a, &variants, .{ .width = 2, .height = 2, .depth = 1, .dimensions = 2, .periodic = 3 }, adjacency);
    defer m.deinit();
}
test "WFC construction allocation failure cleanup" {
    if (!@import("config").wfc) return error.SkipZigTest;
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationFixture, .{});
}
