const std = @import("std");

/// One solver value, retaining the author's tile and rotation identifiers.
/// Sockets are ordered +X, -X, +Y, -Y, +Z, -Z.
pub const Variant = extern struct {
    tile: u32,
    rotation: u32,
    weight: u32,
    sockets: [6]u32,
};

pub const Tile = struct {
    id: u32,
    weight: u32,
    sockets: [6]u32,
};

/// Maps each output direction to its source direction.
pub const Transform = struct {
    id: u32,
    directions: [6]u8,
};

pub const WeightPolicy = enum {
    per_variant,
    preserve_total,
};

/// Rejects reflections and transforms that do not preserve opposite faces.
pub fn validate(transform: Transform, dimensions: u32) !void {
    if (dimensions != 2 and dimensions != 3) return error.InvalidArgument;

    var seen: u8 = 0;
    for (transform.directions, 0..) |direction, index| {
        if (direction >= 6 or seen & (@as(u8, 1) << @as(u3, @intCast(direction))) != 0) {
            return error.InvalidArgument;
        }
        seen |= @as(u8, 1) << @as(u3, @intCast(direction));
        if (transform.directions[index ^ 1] != (direction ^ 1)) return error.InvalidArgument;
    }
    if (dimensions == 2 and (transform.directions[4] != 4 or transform.directions[5] != 5)) {
        return error.InvalidArgument;
    }

    // The signed permutation must have determinant +1: a proper rotation.
    var parity: u32 = 0;
    for (0..3) |i| {
        parity += transform.directions[i * 2] % 2;
        for (i + 1..3) |j| {
            if (transform.directions[i * 2] / 2 > transform.directions[j * 2] / 2) {
                parity += 1;
            }
        }
    }
    if (parity % 2 != 0) return error.InvalidArgument;
}

/// Expands tiles in author order; the caller owns the returned allocation.
/// Preserving total weight requires enough integer weight for every variant.
pub fn expand(
    allocator: std.mem.Allocator,
    tiles: []const Tile,
    transforms: []const Transform,
    dimensions: u32,
    policy: WeightPolicy,
) ![]Variant {
    if (tiles.len == 0 or transforms.len == 0) return error.InvalidArgument;
    for (transforms) |transform| try validate(transform, dimensions);
    const count = std.math.mul(usize, tiles.len, transforms.len) catch return error.Overflow;
    if (count >= std.math.maxInt(u32)) return error.Overflow;
    for (tiles) |tile| {
        if (tile.weight == 0 or (policy == .preserve_total and tile.weight < transforms.len)) {
            return error.InvalidArgument;
        }
    }

    const variants = try allocator.alloc(Variant, count);
    errdefer allocator.free(variants);
    for (tiles, 0..) |tile, tile_index| {
        for (transforms, 0..) |transform, transform_index| {
            var sockets: [6]u32 = undefined;
            for (transform.directions, 0..) |direction, index| {
                sockets[index] = tile.sockets[direction];
            }
            const weight = if (policy == .per_variant)
                tile.weight
            else
                tile.weight / transforms.len +
                    @intFromBool(transform_index < tile.weight % transforms.len);
            variants[tile_index * transforms.len + transform_index] = .{
                .tile = tile.id,
                .rotation = transform.id,
                .weight = @intCast(weight),
                .sockets = sockets,
            };
        }
    }
    return variants;
}

test "rotation and explicit total-weight expansion" {
    const transforms = [_]Transform{
        .{ .id = 0, .directions = .{ 0, 1, 2, 3, 4, 5 } },
        .{ .id = 1, .directions = .{ 3, 2, 0, 1, 4, 5 } },
    };
    const tiles = [_]Tile{.{
        .id = 9,
        .weight = 5,
        .sockets = .{ 1, 2, 3, 4, 5, 6 },
    }};
    const variants = try expand(std.testing.allocator, &tiles, &transforms, 2, .preserve_total);
    defer std.testing.allocator.free(variants);
    try std.testing.expectEqual(@as(u32, 3), variants[0].weight);
    try std.testing.expectEqual(@as(u32, 2), variants[1].weight);
    try std.testing.expectEqual(@as(u32, 4), variants[1].sockets[0]);
    try std.testing.expectError(error.InvalidArgument, validate(.{
        .id = 0,
        .directions = .{ 1, 0, 2, 3, 4, 5 },
    }, 2));
}
