const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Error = error{
    InvalidArgument,
    OutOfMemory,
    UnsupportedFeature,
    Overflow,
};

pub const Universe = struct {
    size: u32,
    weights: []u32,
};

/// A variable's domain occupies [offset, offset + words) in Model.domains.
pub const Variable = struct {
    universe: u32,
    // Above this cardinality every incident binary arc has guaranteed support.
    // A count incident uses maxInt(u32), since it cannot be skipped by this proof.
    safe_above: u32 = 0,
    offset: usize,
    words: usize,
};

/// Allowed pairs stored as row bitsets in both directions; x/y are universe IDs.
pub const Relation = struct {
    x: u32,
    y: u32,
    forward: []u64,
    reverse: []u64,
    // In each direction, the largest number of target values that any row excludes.
    forward_excluded: u32,
    reverse_excluded: u32,
};

pub const Binary = struct {
    x: u32,
    y: u32,
    relation: u32,
};

/// Between lo and hi scoped variables must take a value in the members bitset.
pub const Count = struct {
    scope: []u32,
    members: []u64,
    cache_offset: usize,
    cache_words: usize,
    universe: u32,
    lo: u32,
    hi: u32,
};

pub fn words(size: u32) usize {
    return (@as(usize, size) + 63) / 64;
}

pub fn mask(value: u32) u64 {
    return @as(u64, 1) << @as(u6, @truncate(value));
}

/// Find the next present value in this word, or the next word's start clamped to size.
pub inline fn nextInWord(bits: u64, value: u32, size: u32) u32 {
    const offset: u6 = @truncate(value);
    const word_start = value - offset;
    const remaining = bits & (@as(u64, std.math.maxInt(u64)) << offset);
    // Widen before advancing the final word of a u32-sized universe.
    return @intCast(@min(@as(u64, word_start) + @ctz(remaining), size));
}

/// The caller must provide a bitset large enough to contain value.
pub fn has(bits: []const u64, value: u32) bool {
    return bits[value / 64] & mask(value) != 0;
}

/// Owns all model allocations. Compile produces an independent snapshot for solvers;
/// keep that snapshot unchanged and alive while any solver borrows it.
pub const Model = struct {
    allocator: Allocator,
    universes: std.ArrayList(Universe) = .empty,
    variables: std.ArrayList(Variable) = .empty,
    domains: std.ArrayList(u64) = .empty,
    relations: std.ArrayList(Relation) = .empty,
    binaries: std.ArrayList(Binary) = .empty,
    counts: std.ArrayList(Count) = .empty,
    count_scope_words: usize = 0,
    offsets: []usize = &.{},
    incidence: []u32 = &.{},
    count_positions: []u32 = &.{},
    count_starts: []usize = &.{},

    pub fn init(allocator: Allocator) Model {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *Model) void {
        const allocator = self.allocator;
        for (self.universes.items) |universe| allocator.free(universe.weights);
        for (self.relations.items) |relation| {
            allocator.free(relation.forward);
            allocator.free(relation.reverse);
        }
        for (self.counts.items) |count| {
            allocator.free(count.scope);
            allocator.free(count.members);
        }
        self.universes.deinit(allocator);
        self.variables.deinit(allocator);
        self.domains.deinit(allocator);
        self.relations.deinit(allocator);
        self.binaries.deinit(allocator);
        self.counts.deinit(allocator);
        allocator.free(self.offsets);
        allocator.free(self.incidence);
        allocator.free(self.count_positions);
        allocator.free(self.count_starts);
        self.* = undefined;
    }

    /// Requested live allocation bytes; excludes this inline header and allocator overhead.
    pub fn allocatedBytes(self: *const Model) Error!u64 {
        var total: u64 = 0;
        const list_names = .{
            "universes",
            "variables",
            "domains",
            "relations",
            "binaries",
            "counts",
        };
        inline for (list_names) |name| {
            const list = @field(self, name);
            try addBytes(&total, list.capacity, @sizeOf(@TypeOf(list.items[0])));
        }
        try addBytes(&total, self.offsets.len, @sizeOf(usize));
        try addBytes(&total, self.incidence.len, 4);
        try addBytes(&total, self.count_positions.len, 4);
        try addBytes(&total, self.count_starts.len, @sizeOf(usize));
        for (self.universes.items) |universe| try addBytes(&total, universe.weights.len, 4);
        for (self.relations.items) |relation| {
            try addBytes(&total, relation.forward.len, 8);
            try addBytes(&total, relation.reverse.len, 8);
        }
        for (self.counts.items) |count| {
            try addBytes(&total, count.scope.len, 4);
            try addBytes(&total, count.members.len, 8);
        }
        return total;
    }

    fn addBytes(total: *u64, len: usize, size: usize) Error!void {
        const bytes = std.math.mul(u64, len, size) catch return error.Overflow;
        total.* = std.math.add(u64, total.*, bytes) catch return error.Overflow;
    }

    pub fn tasks(self: *const Model) usize {
        return self.binaries.items.len * 2 + self.counts.items.len;
    }

    /// Borrows the initial domain of a valid variable ID, not a solver's live domain.
    pub fn domain(self: *const Model, variable_id: usize) []const u64 {
        const variable = self.variables.items[variable_id];
        return self.domains.items[variable.offset .. variable.offset + variable.words];
    }

    /// Copies positive weights; null gives every value weight one.
    pub fn addUniverse(self: *Model, size: u32, weights: ?[]const u32) Error!u32 {
        if (size == 0 or size == std.math.maxInt(u32) or
            self.universes.items.len >= std.math.maxInt(u32))
        {
            return error.InvalidArgument;
        }
        if (weights) |values| {
            if (values.len != size) return error.InvalidArgument;
            for (values) |weight| {
                if (weight == 0) return error.InvalidArgument;
            }
        }

        const owned_weights = try self.allocator.alloc(u32, size);
        errdefer self.allocator.free(owned_weights);
        if (weights) |source| {
            @memcpy(owned_weights, source);
        } else {
            @memset(owned_weights, 1);
        }
        try self.universes.append(self.allocator, .{ .size = size, .weights = owned_weights });
        return @intCast(self.universes.items.len - 1);
    }

    /// Copies allowed values into a bitset. Null means the full universe; empty means none.
    pub fn addVariable(self: *Model, universe: u32, allowed: ?[]const u32) Error!u32 {
        if (universe >= self.universes.items.len or
            self.variables.items.len >= std.math.maxInt(u32))
        {
            return error.InvalidArgument;
        }
        const size = self.universes.items[universe].size;
        if (allowed) |values| {
            for (values) |value| {
                if (value >= size) return error.InvalidArgument;
            }
        }

        const word_count = words(size);
        try self.variables.ensureUnusedCapacity(self.allocator, 1);
        try self.domains.ensureUnusedCapacity(self.allocator, word_count);
        const offset = self.domains.items.len;
        self.domains.items.len += word_count;
        const bits = self.domains.items[offset..];
        @memset(bits, if (allowed == null) std.math.maxInt(u64) else 0);
        if (allowed) |values| {
            for (values) |value| bits[value / 64] |= mask(value);
        }
        if (size % 64 != 0) {
            bits[word_count - 1] &= (@as(u64, 1) << @as(u6, @intCast(size % 64))) - 1;
        }
        self.variables.appendAssumeCapacity(.{
            .universe = universe,
            .offset = offset,
            .words = word_count,
        });
        return @intCast(self.variables.items.len - 1);
    }

    /// Copies allowed pairs for universes x/y. A relation may serve many constraints.
    pub fn addRelation(self: *Model, x: u32, y: u32, pairs: []const [2]u32) Error!u32 {
        if (x >= self.universes.items.len or y >= self.universes.items.len or
            self.relations.items.len >= std.math.maxInt(u32))
        {
            return error.InvalidArgument;
        }
        const x_size = self.universes.items[x].size;
        const y_size = self.universes.items[y].size;
        for (pairs) |pair| {
            if (pair[0] >= x_size or pair[1] >= y_size) return error.InvalidArgument;
        }

        const forward_words = std.math.mul(usize, x_size, words(y_size)) catch
            return error.Overflow;
        const reverse_words = std.math.mul(usize, y_size, words(x_size)) catch
            return error.Overflow;
        const forward = try self.allocator.alloc(u64, forward_words);
        errdefer self.allocator.free(forward);
        const reverse = try self.allocator.alloc(u64, reverse_words);
        errdefer self.allocator.free(reverse);
        @memset(forward, 0);
        @memset(reverse, 0);
        for (pairs) |pair| {
            forward[@as(usize, pair[0]) * words(y_size) + pair[1] / 64] |= mask(pair[1]);
            reverse[@as(usize, pair[1]) * words(x_size) + pair[0] / 64] |= mask(pair[0]);
        }
        try self.relations.append(self.allocator, .{
            .x = x,
            .y = y,
            .forward = forward,
            .reverse = reverse,
            .forward_excluded = maxExcluded(forward, y_size),
            .reverse_excluded = maxExcluded(reverse, x_size),
        });
        return @intCast(self.relations.items.len - 1);
    }

    fn maxExcluded(rows: []const u64, size: u32) u32 {
        var minimum = size;
        const stride = words(size);
        var index: usize = 0;
        while (index < rows.len) : (index += stride) {
            var allowed: u32 = 0;
            for (rows[index..][0..stride]) |bits| allowed += @popCount(bits);
            minimum = @min(minimum, allowed);
            if (minimum == 0) break;
        }
        return size - minimum;
    }

    /// Constrains variable IDs x/y using a relation with matching endpoint universes.
    pub fn addBinary(self: *Model, x: u32, y: u32, relation: u32) Error!void {
        if (x >= self.variables.items.len or y >= self.variables.items.len or
            relation >= self.relations.items.len or self.tasks() > std.math.maxInt(u32) - 2)
        {
            return error.InvalidArgument;
        }
        const relation_data = self.relations.items[relation];
        if (self.variables.items[x].universe != relation_data.x or
            self.variables.items[y].universe != relation_data.y)
        {
            return error.InvalidArgument;
        }
        try self.binaries.append(self.allocator, .{
            .x = x,
            .y = y,
            .relation = relation,
        });
    }

    /// Copies a unique scope and member set. All scoped variables must share universe.
    pub fn addCount(
        self: *Model,
        universe: u32,
        scope: []const u32,
        members: []const u32,
        lo: u32,
        hi: u32,
    ) Error!void {
        if (!@import("config").count) return error.UnsupportedFeature;
        if (universe >= self.universes.items.len or lo > hi or
            scope.len > std.math.maxInt(u32) or self.tasks() >= std.math.maxInt(u32))
        {
            return error.InvalidArgument;
        }
        for (scope, 0..) |variable, index| {
            if (variable >= self.variables.items.len or
                self.variables.items[variable].universe != universe)
            {
                return error.InvalidArgument;
            }
            for (scope[0..index]) |previous| {
                if (previous == variable) return error.InvalidArgument;
            }
        }
        const size = self.universes.items[universe].size;
        for (members) |value| {
            if (value >= size) return error.InvalidArgument;
        }

        const variables = try self.allocator.dupe(u32, scope);
        errdefer self.allocator.free(variables);
        const bits = try self.allocator.alloc(u64, words(size));
        errdefer self.allocator.free(bits);
        @memset(bits, 0);
        for (members) |value| bits[value / 64] |= mask(value);
        const scope_words = std.math.divCeil(usize, scope.len, 64) catch return error.Overflow;
        const total_words = std.math.add(usize, self.count_scope_words, scope_words) catch return error.Overflow;
        try self.counts.append(self.allocator, .{
            .scope = variables,
            .members = bits,
            .cache_offset = self.count_scope_words,
            .cache_words = scope_words,
            .universe = universe,
            .lo = lo,
            .hi = hi,
        });
        self.count_scope_words = total_words;
    }

    /// Returns an independently owned snapshot; release it with deinit.
    pub fn compile(self: *const Model) Error!Model {
        return self.compileWithAllocator(self.allocator);
    }

    /// The snapshot uses allocator for every allocation and does not borrow self.
    pub fn compileWithAllocator(self: *const Model, allocator: Allocator) Error!Model {
        var compiled = Model.init(allocator);
        errdefer compiled.deinit();
        for (self.universes.items) |universe| {
            _ = try compiled.addUniverse(universe.size, universe.weights);
        }
        try compiled.variables.appendSlice(allocator, self.variables.items);
        try compiled.domains.appendSlice(allocator, self.domains.items);
        for (self.relations.items) |relation| {
            const forward = try allocator.dupe(u64, relation.forward);
            errdefer allocator.free(forward);
            const reverse = try allocator.dupe(u64, relation.reverse);
            errdefer allocator.free(reverse);
            try compiled.relations.append(allocator, .{
                .x = relation.x,
                .y = relation.y,
                .forward = forward,
                .reverse = reverse,
                .forward_excluded = relation.forward_excluded,
                .reverse_excluded = relation.reverse_excluded,
            });
        }
        try compiled.binaries.appendSlice(allocator, self.binaries.items);
        for (self.counts.items) |count| {
            const scope = try allocator.dupe(u32, count.scope);
            errdefer allocator.free(scope);
            const members = try allocator.dupe(u64, count.members);
            errdefer allocator.free(members);
            try compiled.counts.append(allocator, .{
                .scope = scope,
                .members = members,
                .cache_offset = count.cache_offset,
                .cache_words = count.cache_words,
                .universe = count.universe,
                .lo = count.lo,
                .hi = count.hi,
            });
        }
        compiled.count_scope_words = self.count_scope_words;

        // Normalize self constraints to the diagonal before ordinary arc revision.
        for (compiled.binaries.items) |binary| {
            if (binary.x != binary.y) continue;
            const variable = compiled.variables.items[binary.x];
            const relation = compiled.relations.items[binary.relation];
            for (0..compiled.universes.items[variable.universe].size) |value| {
                const diagonal = relation.forward[value * variable.words + value / 64];
                if (diagonal & mask(@intCast(value)) == 0) {
                    compiled.domains.items[variable.offset + value / 64] &= ~mask(@intCast(value));
                }
            }
        }
        try compiled.makeIncidence();
        return compiled;
    }

    // CSR adjacency maps each variable to the tasks affected by a domain change.
    fn makeIncidence(self: *Model) Error!void {
        if (self.tasks() > std.math.maxInt(u32)) return error.Overflow;
        self.offsets = try self.allocator.alloc(usize, self.variables.items.len + 1);
        @memset(self.offsets, 0);
        for (self.binaries.items) |binary| {
            self.offsets[binary.x + 1] += 1;
            self.offsets[binary.y + 1] += 1;
        }
        for (self.counts.items) |count| {
            for (count.scope) |variable| self.offsets[variable + 1] += 1;
        }
        for (1..self.offsets.len) |index| {
            self.offsets[index] = std.math.add(
                usize,
                self.offsets[index],
                self.offsets[index - 1],
            ) catch return error.Overflow;
        }
        self.incidence = try self.allocator.alloc(u32, self.offsets[self.offsets.len - 1]);
        if (self.count_scope_words != 0) {
            self.count_positions = try self.allocator.alloc(u32, self.incidence.len);
        }
        const cursor = try self.allocator.dupe(usize, self.offsets);
        defer self.allocator.free(cursor);

        for (self.variables.items) |*variable| variable.safe_above = 0;
        for (self.binaries.items, 0..) |binary, index| {
            const relation = self.relations.items[binary.relation];
            const x = &self.variables.items[binary.x];
            const y = &self.variables.items[binary.y];
            x.safe_above = @max(x.safe_above, relation.reverse_excluded);
            y.safe_above = @max(y.safe_above, relation.forward_excluded);
            // X <- Y loses support when Y shrinks; the reverse arc depends on X.
            // A self constraint still needs both directions at its single endpoint.
            self.incidence[cursor[binary.y]] = @intCast(index * 2);
            cursor[binary.y] += 1;
            self.incidence[cursor[binary.x]] = @intCast(index * 2 + 1);
            cursor[binary.x] += 1;
        }
        if (self.count_scope_words != 0 and self.binaries.items.len != 0) {
            self.count_starts = try self.allocator.dupe(usize, cursor[0..self.variables.items.len]);
        }
        for (self.counts.items, 0..) |count, index| {
            for (count.scope, 0..) |variable, position| {
                self.variables.items[variable].safe_above = std.math.maxInt(u32);
                self.incidence[cursor[variable]] = @intCast(self.binaries.items.len * 2 + index);
                self.count_positions[cursor[variable]] = @intCast(position);
                cursor[variable] += 1;
            }
        }
    }
};

test "model copies inputs, rectangular reverse and self diagonal" {
    var builder = Model.init(std.testing.allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(2, null);
    _ = try builder.addVariable(0, null);
    const relation = try builder.addRelation(0, 0, &.{ .{ 0, 1 }, .{ 1, 0 } });
    try builder.addBinary(0, 0, relation);

    var compiled = try builder.compile();
    defer compiled.deinit();
    try std.testing.expectEqual(@as(u64, 0), compiled.domains.items[0]);
    try std.testing.expectEqual(@as(u64, 3), builder.domains.items[0]);
}

fn allocationFixture(allocator: Allocator) !void {
    var builder = Model.init(allocator);
    defer builder.deinit();
    _ = try builder.addUniverse(65, null);
    _ = try builder.addVariable(0, &.{ 0, 64 });
    _ = try builder.addRelation(0, 0, &.{.{ 0, 64 }});
    try builder.addBinary(0, 0, 0);
    if (@import("config").count) try builder.addCount(0, &.{0}, &.{64}, 0, 1);

    var compiled = try builder.compile();
    defer compiled.deinit();
}

test "each model allocation may fail without leaks" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationFixture, .{});
}
