const std = @import("std");
const model = @import("../core/model.zig");

pub const Variant = @import("tiles.zig").Variant;

/// Cells use x + width * (y + height * z); periodic bits select wrapping axes.
pub const Grid = extern struct {
    width: u32,
    height: u32,
    depth: u32,
    dimensions: u32,
    periodic: u32,
};

/// Allows `from` next to `to` along the positive direction of an axis.
pub const Adjacency = extern struct {
    axis: u32,
    from: u32,
    to: u32,
};

pub const SocketRule = Adjacency;

/// Validates dimensions and wrapping flags, returning the checked cell count.
pub fn volume(grid: Grid) !u32 {
    if ((grid.dimensions != 2 and grid.dimensions != 3) or
        grid.width == 0 or grid.height == 0 or grid.depth == 0 or
        (grid.dimensions == 2 and grid.depth != 1) or
        grid.periodic >= (@as(u32, 1) << @intCast(grid.dimensions)))
    {
        return error.InvalidArgument;
    }
    const area = std.math.mul(u32, grid.width, grid.height) catch return error.Overflow;
    const count = std.math.mul(u32, area, grid.depth) catch return error.Overflow;
    if (count == std.math.maxInt(u32)) return error.Overflow;
    return count;
}

/// Bounds the number of scoped cells assigned any member variant.
/// Pointer/length pairs are borrowed only while compiling.
pub const Quota = extern struct {
    scope: ?[*]const u32,
    scope_len: u64,
    members: ?[*]const u32,
    member_len: u64,
    lo: u32,
    hi: u32,
};

/// Compiles authored adjacency into an independent model owned by the caller.
pub fn compile(
    allocator: std.mem.Allocator,
    variants: []const Variant,
    grid: Grid,
    adjacency: []const Adjacency,
) !model.Model {
    return compileWithQuotas(allocator, variants, grid, adjacency, &.{});
}

/// Adds optional count constraints; member IDs refer to variants, not base tiles.
pub fn compileWithQuotas(
    allocator: std.mem.Allocator,
    variants: []const Variant,
    grid: Grid,
    adjacency: []const Adjacency,
    quotas: []const Quota,
) !model.Model {
    if (!@import("config").wfc) return error.UnsupportedFeature;
    const cell_count = try volume(grid);
    if (variants.len == 0 or variants.len >= std.math.maxInt(u32)) return error.InvalidArgument;
    for (variants) |variant| {
        if (variant.weight == 0) return error.InvalidArgument;
    }
    for (adjacency) |pair| {
        if (pair.axis >= grid.dimensions or pair.from >= variants.len or pair.to >= variants.len) {
            return error.InvalidArgument;
        }
    }

    var builder = model.Model.init(allocator);
    defer builder.deinit();
    const weights = try allocator.alloc(u32, variants.len);
    defer allocator.free(weights);
    for (variants, weights) |variant, *weight| weight.* = variant.weight;
    _ = try builder.addUniverse(@intCast(variants.len), weights);
    for (0..cell_count) |_| _ = try builder.addVariable(0, null);

    // Every edge on an axis shares one relation table.
    var relations: [3]u32 = undefined;
    var pairs: std.ArrayList([2]u32) = .empty;
    defer pairs.deinit(allocator);
    for (0..grid.dimensions) |axis| {
        pairs.clearRetainingCapacity();
        for (adjacency) |pair| {
            if (pair.axis == axis) try pairs.append(allocator, .{ pair.from, pair.to });
        }
        relations[axis] = try builder.addRelation(0, 0, pairs.items);
    }

    const sizes = [_]u32{ grid.width, grid.height, grid.depth };
    const strides = [_]u32{ 1, grid.width, grid.width * grid.height };
    for (0..cell_count) |index| {
        const cell: u32 = @intCast(index);
        for (0..grid.dimensions) |axis| {
            const coordinate = cell / strides[axis] % sizes[axis];
            const neighbor = if (coordinate + 1 < sizes[axis])
                cell + strides[axis]
            else if (grid.periodic & (@as(u32, 1) << @intCast(axis)) != 0)
                cell - (sizes[axis] - 1) * strides[axis]
            else
                continue;
            try builder.addBinary(cell, neighbor, relations[axis]);
        }
    }

    for (quotas) |quota| {
        if (quota.scope_len > std.math.maxInt(usize) / 4 or
            quota.member_len > std.math.maxInt(usize) / 4)
        {
            return error.Overflow;
        }
        const scope = if (quota.scope_len == 0)
            &.{}
        else
            (quota.scope orelse return error.InvalidArgument)[0..@intCast(quota.scope_len)];
        const members = if (quota.member_len == 0)
            &.{}
        else
            (quota.members orelse return error.InvalidArgument)[0..@intCast(quota.member_len)];
        try builder.addCount(0, scope, members, quota.lo, quota.hi);
    }
    return builder.compile();
}

/// Expands socket rules to variant pairs; the caller owns the returned slice.
pub fn socketAdjacency(
    allocator: std.mem.Allocator,
    variants: []const Variant,
    dimensions: u32,
    rules: []const SocketRule,
) ![]Adjacency {
    if (dimensions != 2 and dimensions != 3) return error.InvalidArgument;
    if (variants.len >= std.math.maxInt(u32)) return error.Overflow;
    for (rules) |rule| {
        if (rule.axis >= dimensions) return error.InvalidArgument;
    }

    var adjacency: std.ArrayList(Adjacency) = .empty;
    errdefer adjacency.deinit(allocator);
    for (variants, 0..) |from, from_index| {
        for (variants, 0..) |to, to_index| {
            for (0..dimensions) |axis| {
                for (rules) |rule| {
                    if (rule.axis == axis and rule.from == from.sockets[axis * 2] and
                        rule.to == to.sockets[axis * 2 + 1])
                    {
                        try adjacency.append(allocator, .{
                            .axis = @intCast(axis),
                            .from = @intCast(from_index),
                            .to = @intCast(to_index),
                        });
                        break;
                    }
                }
            }
        }
    }
    return adjacency.toOwnedSlice(allocator);
}

test "periodic length-one edge uses diagonal semantics" {
    if (!@import("config").wfc) return error.SkipZigTest;
    const variants = [_]Variant{
        .{
            .tile = 0,
            .rotation = 0,
            .weight = 1,
            .sockets = .{0} ** 6,
        },
        .{
            .tile = 1,
            .rotation = 0,
            .weight = 1,
            .sockets = .{0} ** 6,
        },
    };
    const grid = Grid{
        .width = 1,
        .height = 1,
        .depth = 1,
        .dimensions = 2,
        .periodic = 1,
    };
    const adjacency = [_]Adjacency{
        .{
            .axis = 0,
            .from = 0,
            .to = 1,
        },
        .{
            .axis = 0,
            .from = 1,
            .to = 0,
        },
    };
    var compiled = try compile(std.testing.allocator, &variants, grid, &adjacency);
    defer compiled.deinit();
    try std.testing.expectEqual(@as(u64, 0), compiled.domains.items[0]);
}

fn allocationFixture(allocator: std.mem.Allocator) !void {
    const variants = [_]Variant{.{
        .tile = 0,
        .rotation = 0,
        .weight = 1,
        .sockets = .{0} ** 6,
    }};
    const rules = [_]SocketRule{
        .{
            .axis = 0,
            .from = 0,
            .to = 0,
        },
        .{
            .axis = 1,
            .from = 0,
            .to = 0,
        },
    };
    const adjacency = try socketAdjacency(allocator, &variants, 2, &rules);
    defer allocator.free(adjacency);
    const grid = Grid{
        .width = 2,
        .height = 2,
        .depth = 1,
        .dimensions = 2,
        .periodic = 3,
    };
    var compiled = try compile(allocator, &variants, grid, adjacency);
    defer compiled.deinit();
}

test "WFC construction allocation failure cleanup" {
    if (!@import("config").wfc) return error.SkipZigTest;
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationFixture, .{});
}
