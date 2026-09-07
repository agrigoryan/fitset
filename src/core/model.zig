const std = @import("std");
const Allocator = std.mem.Allocator;
pub const Error = error{ InvalidArgument, OutOfMemory, UnsupportedFeature, Overflow };
pub const Universe = struct { size: u32, weights: []u32 };
pub const Variable = struct { universe: u32, offset: usize, words: usize };
pub const Relation = struct { x: u32, y: u32, forward: []u64, reverse: []u64 };
pub const Binary = struct { x: u32, y: u32, relation: u32 };
pub const Count = struct { scope: []u32, members: []u64, universe: u32, lo: u32, hi: u32 };
pub fn words(n: u32) usize {
    return (@as(usize, n) + 63) / 64;
}
pub fn mask(v: u32) u64 {
    return @as(u64, 1) << @as(u6, @truncate(v));
}
pub fn has(bits: []const u64, v: u32) bool {
    return bits[v / 64] & mask(v) != 0;
}
pub const Model = struct {
    allocator: Allocator,
    universes: std.ArrayList(Universe) = .empty,
    variables: std.ArrayList(Variable) = .empty,
    domains: std.ArrayList(u64) = .empty,
    relations: std.ArrayList(Relation) = .empty,
    binaries: std.ArrayList(Binary) = .empty,
    counts: std.ArrayList(Count) = .empty,
    offsets: []usize = &.{},
    incidence: []u32 = &.{},
    pub fn init(a: Allocator) Model {
        return .{ .allocator = a };
    }
    pub fn deinit(m: *Model) void {
        const a = m.allocator;
        for (m.universes.items) |u| a.free(u.weights);
        for (m.relations.items) |r| {
            a.free(r.forward);
            a.free(r.reverse);
        }
        for (m.counts.items) |c| {
            a.free(c.scope);
            a.free(c.members);
        }
        m.universes.deinit(a);
        m.variables.deinit(a);
        m.domains.deinit(a);
        m.relations.deinit(a);
        m.binaries.deinit(a);
        m.counts.deinit(a);
        a.free(m.offsets);
        a.free(m.incidence);
        m.* = undefined;
    }
    /// Requested live allocation bytes; excludes this inline header and allocator overhead.
    pub fn allocatedBytes(m: *const Model) Error!u64 {
        var total: u64 = 0;
        inline for (.{ "universes", "variables", "domains", "relations", "binaries", "counts" }) |name| {
            const list = @field(m, name);
            try addBytes(&total, list.capacity, @sizeOf(@TypeOf(list.items[0])));
        }
        try addBytes(&total, m.offsets.len, @sizeOf(usize));
        try addBytes(&total, m.incidence.len, 4);
        for (m.universes.items) |u| try addBytes(&total, u.weights.len, 4);
        for (m.relations.items) |r| {
            try addBytes(&total, r.forward.len, 8);
            try addBytes(&total, r.reverse.len, 8);
        }
        for (m.counts.items) |c| {
            try addBytes(&total, c.scope.len, 4);
            try addBytes(&total, c.members.len, 8);
        }
        return total;
    }
    fn addBytes(total: *u64, len: usize, size: usize) Error!void {
        const bytes = std.math.mul(u64, len, size) catch return error.Overflow;
        total.* = std.math.add(u64, total.*, bytes) catch return error.Overflow;
    }
    pub fn tasks(m: *const Model) usize {
        return m.binaries.items.len * 2 + m.counts.items.len;
    }
    pub fn domain(m: *const Model, v: usize) []const u64 {
        const x = m.variables.items[v];
        return m.domains.items[x.offset .. x.offset + x.words];
    }
    pub fn addUniverse(m: *Model, n: u32, weights: ?[]const u32) Error!u32 {
        if (n == 0 or n == std.math.maxInt(u32) or m.universes.items.len >= std.math.maxInt(u32)) return error.InvalidArgument;
        if (weights) |w| {
            if (w.len != n) return error.InvalidArgument;
            for (w) |x| if (x == 0) return error.InvalidArgument;
        }
        const w = try m.allocator.alloc(u32, n);
        errdefer m.allocator.free(w);
        if (weights) |source| @memcpy(w, source) else @memset(w, 1);
        try m.universes.append(m.allocator, .{ .size = n, .weights = w });
        return @intCast(m.universes.items.len - 1);
    }
    pub fn addVariable(m: *Model, universe: u32, allowed: ?[]const u32) Error!u32 {
        if (universe >= m.universes.items.len or m.variables.items.len >= std.math.maxInt(u32)) return error.InvalidArgument;
        const n = m.universes.items[universe].size;
        if (allowed) |values| for (values) |v| {
            if (v >= n) return error.InvalidArgument;
        };
        const len = words(n);
        try m.variables.ensureUnusedCapacity(m.allocator, 1);
        try m.domains.ensureUnusedCapacity(m.allocator, len);
        const offset = m.domains.items.len;
        m.domains.items.len += len;
        const bits = m.domains.items[offset..];
        @memset(bits, if (allowed == null) std.math.maxInt(u64) else 0);
        if (allowed) |values| {
            for (values) |v| bits[v / 64] |= mask(v);
        }
        if (n % 64 != 0) bits[len - 1] &= (@as(u64, 1) << @as(u6, @intCast(n % 64))) - 1;
        m.variables.appendAssumeCapacity(.{ .universe = universe, .offset = offset, .words = len });
        return @intCast(m.variables.items.len - 1);
    }
    pub fn addRelation(m: *Model, x: u32, y: u32, pairs: []const [2]u32) Error!u32 {
        if (x >= m.universes.items.len or y >= m.universes.items.len or m.relations.items.len >= std.math.maxInt(u32)) return error.InvalidArgument;
        const nx = m.universes.items[x].size;
        const ny = m.universes.items[y].size;
        for (pairs) |p| if (p[0] >= nx or p[1] >= ny) return error.InvalidArgument;
        const nf = std.math.mul(usize, nx, words(ny)) catch return error.Overflow;
        const nr = std.math.mul(usize, ny, words(nx)) catch return error.Overflow;
        const f = try m.allocator.alloc(u64, nf);
        errdefer m.allocator.free(f);
        const r = try m.allocator.alloc(u64, nr);
        errdefer m.allocator.free(r);
        @memset(f, 0);
        @memset(r, 0);
        for (pairs) |p| {
            f[@as(usize, p[0]) * words(ny) + p[1] / 64] |= mask(p[1]);
            r[@as(usize, p[1]) * words(nx) + p[0] / 64] |= mask(p[0]);
        }
        try m.relations.append(m.allocator, .{ .x = x, .y = y, .forward = f, .reverse = r });
        return @intCast(m.relations.items.len - 1);
    }
    pub fn addBinary(m: *Model, x: u32, y: u32, relation: u32) Error!void {
        if (x >= m.variables.items.len or y >= m.variables.items.len or relation >= m.relations.items.len or m.tasks() > std.math.maxInt(u32) - 2) return error.InvalidArgument;
        const r = m.relations.items[relation];
        if (m.variables.items[x].universe != r.x or m.variables.items[y].universe != r.y) return error.InvalidArgument;
        try m.binaries.append(m.allocator, .{ .x = x, .y = y, .relation = relation });
    }
    pub fn addCount(m: *Model, universe: u32, scope: []const u32, members: []const u32, lo: u32, hi: u32) Error!void {
        if (!@import("config").count) return error.UnsupportedFeature;
        if (universe >= m.universes.items.len or lo > hi or scope.len > std.math.maxInt(u32) or m.tasks() >= std.math.maxInt(u32)) return error.InvalidArgument;
        for (scope, 0..) |v, i| {
            if (v >= m.variables.items.len or m.variables.items[v].universe != universe) return error.InvalidArgument;
            for (scope[0..i]) |previous| if (previous == v) return error.InvalidArgument;
        }
        const n = m.universes.items[universe].size;
        for (members) |v| if (v >= n) return error.InvalidArgument;
        const variables = try m.allocator.dupe(u32, scope);
        errdefer m.allocator.free(variables);
        const bits = try m.allocator.alloc(u64, words(n));
        errdefer m.allocator.free(bits);
        @memset(bits, 0);
        for (members) |v| bits[v / 64] |= mask(v);
        try m.counts.append(m.allocator, .{ .scope = variables, .members = bits, .universe = universe, .lo = lo, .hi = hi });
    }
    pub fn compile(m: *const Model) Error!Model {
        return m.compileWithAllocator(m.allocator);
    }
    pub fn compileWithAllocator(m: *const Model, allocator: Allocator) Error!Model {
        var dst = Model.init(allocator);
        errdefer dst.deinit();
        for (m.universes.items) |u| _ = try dst.addUniverse(u.size, u.weights);
        try dst.variables.appendSlice(dst.allocator, m.variables.items);
        try dst.domains.appendSlice(dst.allocator, m.domains.items);
        for (m.relations.items) |r| {
            const f = try dst.allocator.dupe(u64, r.forward);
            errdefer dst.allocator.free(f);
            const rev = try dst.allocator.dupe(u64, r.reverse);
            errdefer dst.allocator.free(rev);
            try dst.relations.append(dst.allocator, .{ .x = r.x, .y = r.y, .forward = f, .reverse = rev });
        }
        try dst.binaries.appendSlice(dst.allocator, m.binaries.items);
        for (m.counts.items) |c| {
            const scope = try dst.allocator.dupe(u32, c.scope);
            errdefer dst.allocator.free(scope);
            const members = try dst.allocator.dupe(u64, c.members);
            errdefer dst.allocator.free(members);
            try dst.counts.append(dst.allocator, .{ .scope = scope, .members = members, .universe = c.universe, .lo = c.lo, .hi = c.hi });
        }
        // Normalize self constraints to the diagonal before ordinary arc revision.
        for (dst.binaries.items) |b| if (b.x == b.y) {
            const v = dst.variables.items[b.x];
            const r = dst.relations.items[b.relation];
            for (0..dst.universes.items[v.universe].size) |value| {
                if (r.forward[value * v.words + value / 64] & mask(@intCast(value)) == 0)
                    dst.domains.items[v.offset + value / 64] &= ~mask(@intCast(value));
            }
        };
        try dst.makeIncidence();
        return dst;
    }
    fn makeIncidence(m: *Model) Error!void {
        if (m.tasks() > std.math.maxInt(u32)) return error.Overflow;
        m.offsets = try m.allocator.alloc(usize, m.variables.items.len + 1);
        @memset(m.offsets, 0);
        for (m.binaries.items) |b| {
            m.offsets[b.x + 1] += 2;
            if (b.y != b.x) m.offsets[b.y + 1] += 2;
        }
        for (m.counts.items) |c| for (c.scope) |v| {
            m.offsets[v + 1] += 1;
        };
        for (1..m.offsets.len) |i| m.offsets[i] = std.math.add(usize, m.offsets[i], m.offsets[i - 1]) catch return error.Overflow;
        m.incidence = try m.allocator.alloc(u32, m.offsets[m.offsets.len - 1]);
        const cursor = try m.allocator.dupe(usize, m.offsets);
        defer m.allocator.free(cursor);
        for (m.binaries.items, 0..) |b, i| {
            for (0..2) |direction| {
                const t: u32 = @intCast(i * 2 + direction);
                m.incidence[cursor[b.x]] = t;
                cursor[b.x] += 1;
                if (b.y != b.x) {
                    m.incidence[cursor[b.y]] = t;
                    cursor[b.y] += 1;
                }
            }
        }
        for (m.counts.items, 0..) |c, i| for (c.scope) |v| {
            m.incidence[cursor[v]] = @intCast(m.binaries.items.len * 2 + i);
            cursor[v] += 1;
        };
    }
};
test "model copies inputs, rectangular reverse and self diagonal" {
    var m = Model.init(std.testing.allocator);
    defer m.deinit();
    _ = try m.addUniverse(2, null);
    _ = try m.addVariable(0, null);
    const r = try m.addRelation(0, 0, &.{ .{ 0, 1 }, .{ 1, 0 } });
    try m.addBinary(0, 0, r);
    var c = try m.compile();
    defer c.deinit();
    try std.testing.expectEqual(@as(u64, 0), c.domains.items[0]);
    try std.testing.expectEqual(@as(u64, 3), m.domains.items[0]);
}
fn allocationFixture(a: Allocator) !void {
    var m = Model.init(a);
    defer m.deinit();
    _ = try m.addUniverse(65, null);
    _ = try m.addVariable(0, &.{ 0, 64 });
    _ = try m.addRelation(0, 0, &.{.{ 0, 64 }});
    try m.addBinary(0, 0, 0);
    if (@import("config").count) try m.addCount(0, &.{0}, &.{64}, 0, 1);
    var c = try m.compile();
    defer c.deinit();
}
test "each model allocation may fail without leaks" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationFixture, .{});
}
