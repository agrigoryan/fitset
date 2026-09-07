const std = @import("std");
pub const Variant = extern struct { tile: u32, rotation: u32, weight: u32, sockets: [6]u32 };
pub const Tile = struct { id: u32, weight: u32, sockets: [6]u32 };
pub const Transform = struct { id: u32, directions: [6]u8 };
pub const WeightPolicy = enum { per_variant, preserve_total };
/// Directions are +X,-X,+Y,-Y,+Z,-Z; map output direction to source direction.
/// Accept only proper orthogonal rotations, including explicit author order.
pub fn validate(t: Transform, dimensions: u32) !void {
    if (dimensions != 2 and dimensions != 3) return error.InvalidArgument;
    var seen: u8 = 0;
    for (t.directions, 0..) |d, i| {
        if (d >= 6 or seen & (@as(u8, 1) << @as(u3, @intCast(d))) != 0) return error.InvalidArgument;
        seen |= @as(u8, 1) << @as(u3, @intCast(d));
        if (t.directions[i ^ 1] != (d ^ 1)) return error.InvalidArgument;
    }
    if (dimensions == 2 and (t.directions[4] != 4 or t.directions[5] != 5)) return error.InvalidArgument;
    var parity: u32 = 0;
    for (0..3) |i| {
        parity += t.directions[i * 2] % 2;
        for (i + 1..3) |j| if (t.directions[i * 2] / 2 > t.directions[j * 2] / 2) {
            parity += 1;
        };
    }
    if (parity % 2 != 0) return error.InvalidArgument;
}
pub fn expand(a: std.mem.Allocator, tiles: []const Tile, transforms: []const Transform, dimensions: u32, policy: WeightPolicy) ![]Variant {
    if (tiles.len == 0 or transforms.len == 0) return error.InvalidArgument;
    for (transforms) |t| try validate(t, dimensions);
    const n = std.math.mul(usize, tiles.len, transforms.len) catch return error.Overflow;
    if (n >= std.math.maxInt(u32)) return error.Overflow;
    for (tiles) |tile| if (tile.weight == 0 or (policy == .preserve_total and tile.weight < transforms.len)) return error.InvalidArgument;
    const out = try a.alloc(Variant, n);
    errdefer a.free(out);
    for (tiles, 0..) |tile, i| for (transforms, 0..) |t, j| {
        var sockets: [6]u32 = undefined;
        for (t.directions, 0..) |d, k| sockets[k] = tile.sockets[d];
        const weight = if (policy == .per_variant) tile.weight else tile.weight / transforms.len + @intFromBool(j < tile.weight % transforms.len);
        out[i * transforms.len + j] = .{ .tile = tile.id, .rotation = t.id, .weight = @intCast(weight), .sockets = sockets };
    };
    return out;
}
test "rotation and explicit total-weight expansion" {
    const ts = [_]Transform{ .{ .id = 0, .directions = .{ 0, 1, 2, 3, 4, 5 } }, .{ .id = 1, .directions = .{ 3, 2, 0, 1, 4, 5 } } };
    const variants = try expand(std.testing.allocator, &.{.{ .id = 9, .weight = 5, .sockets = .{ 1, 2, 3, 4, 5, 6 } }}, &ts, 2, .preserve_total);
    defer std.testing.allocator.free(variants);
    try std.testing.expectEqual(@as(u32, 3), variants[0].weight);
    try std.testing.expectEqual(@as(u32, 2), variants[1].weight);
    try std.testing.expectEqual(@as(u32, 4), variants[1].sockets[0]);
    try std.testing.expectError(error.InvalidArgument, validate(.{ .id = 0, .directions = .{ 1, 0, 2, 3, 4, 5 } }, 2));
}
