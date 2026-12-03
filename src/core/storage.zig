const std = @import("std");
const Model = @import("model.zig").Model;

/// Fixed capacities and search policy. Zero work/decision limits mean unlimited.
pub const Options = struct {
    mode: enum(u32) {
        propagate,
        complete,
        greedy,
    } = .complete,
    random_ties: bool = false,
    weighted: bool = false,
    variable_order: enum { mrv, dom_wdeg } = .mrv,
    last_conflict: bool = false,
    value_hints: bool = false,
    propagation: @import("propagation.zig").Policy = .ac3,
    seed: u64 = 42,
    work_limit: u64 = 0,
    decision_limit: u64 = 0,
    trail_capacity: u32 = 65536,
    frame_capacity: u32 = 1024,
    restarts: u32 = 0,
    restriction_capacity: u32 = 0,
    value_capacity: u32 = 0,
};

/// A domain word before pruning; restoring it also restores its cardinality.
pub const Trail = struct {
    word: usize,
    old: u64,
    variable: u32,
};

/// The two branches are `variable == value`, then `variable != value`.
pub const Frame = struct {
    variable: u32,
    value: u32,
    marker: usize,
    alternative: bool,
};

/// Root restriction referencing a range in Storage.values; shared with the C ABI.
pub const Restriction = extern struct {
    variable: u32,
    offset: u32,
    len: u32,
};

/// Borrowed slices within one caller-owned workspace. No slice owns an allocation.
pub const Storage = struct {
    // While running, entries for singleton domains cache their value (maxInt if unknown).
    assignment: []u32,
    domains: []u64,
    cardinalities: []u32,
    // Selection can skip singleton runs without losing empty domains or tie order.
    candidates: []u64,
    mrv_blocks: []@import("selection.zig").MrvBlock,
    wdeg_blocks: []@import("selection.zig").WdegBlock,
    queue: []u32,
    queued: []u64,
    count_candidates: []@import("count.zig").Candidate,
    count_cache: []@import("count.zig").Cache,
    count_domain_stamps: []u64,
    trail: []Trail,
    frames: []Frame,
    restrictions: []Restriction,
    values: []u32,
    constraint_weights: []u32,
    degrees: []@import("selection.zig").Degree,
    hints: []u32,
    propagation: @import("propagation.zig").Storage,

    pub fn layout(workspace: *Layout, model: *const Model, options: Options) !Storage {
        const blocks = std.math.divCeil(usize, model.variables.items.len, 64) catch unreachable;
        return .{
            .assignment = try workspace.take(u32, model.variables.items.len),
            .domains = try workspace.take(u64, model.domains.items.len),
            .cardinalities = try workspace.take(u32, model.variables.items.len),
            .candidates = try workspace.take(u64, blocks),
            .mrv_blocks = try workspace.take(
                @import("selection.zig").MrvBlock,
                if (options.variable_order == .mrv and !options.random_ties and blocks > 1)
                    blocks
                else
                    0,
            ),
            .wdeg_blocks = try workspace.take(
                @import("selection.zig").WdegBlock,
                if (options.variable_order == .dom_wdeg and !options.random_ties and
                    model.counts.items.len == 0 and blocks > 1)
                    blocks
                else
                    0,
            ),
            .queue = try workspace.take(u32, model.tasks()),
            .queued = try workspace.take(u64, std.math.divCeil(usize, model.tasks(), 64) catch unreachable),
            .count_candidates = try workspace.take(@import("count.zig").Candidate, model.count_scope_len),
            .count_cache = try workspace.take(@import("count.zig").Cache, model.counts.items.len),
            .count_domain_stamps = try workspace.take(u64, if (model.count_scope_len == 0) 0 else model.variables.items.len),
            .trail = try workspace.take(Trail, options.trail_capacity),
            .frames = try workspace.take(Frame, options.frame_capacity),
            .restrictions = try workspace.take(Restriction, options.restriction_capacity),
            .values = try workspace.take(u32, options.value_capacity),
            .constraint_weights = try workspace.take(
                u32,
                if (options.variable_order == .dom_wdeg)
                    model.binaries.items.len + model.counts.items.len
                else
                    0,
            ),
            .degrees = try workspace.take(
                @import("selection.zig").Degree,
                if (options.variable_order == .dom_wdeg and model.counts.items.len == 0)
                    model.variables.items.len
                else
                    0,
            ),
            .hints = try workspace.take(
                u32,
                if (options.value_hints) model.variables.items.len else 0,
            ),
            .propagation = try @import("propagation.zig").Storage.layout(
                workspace,
                model,
                options.propagation,
            ),
        };
    }
};

/// Uses the same checked layout for sizing (null buffer) and workspace partitioning.
pub const Layout = struct {
    offset: usize = 0,
    buffer: ?[]align(16) u8 = null,

    /// Advances the layout; the returned slice is empty during a sizing query.
    pub fn take(
        self: *Layout,
        comptime T: type,
        count: usize,
    ) error{ Overflow, BufferTooSmall }![]T {
        const padding = (@alignOf(T) - self.offset % @alignOf(T)) % @alignOf(T);
        const start = std.math.add(usize, self.offset, padding) catch return error.Overflow;
        const bytes = std.math.mul(usize, count, @sizeOf(T)) catch return error.Overflow;
        self.offset = std.math.add(usize, start, bytes) catch return error.Overflow;
        if (self.buffer) |buffer| {
            if (self.offset > buffer.len) return error.BufferTooSmall;
            return @as([*]T, @ptrCast(@alignCast(buffer.ptr + start)))[0..count];
        }
        return &.{};
    }
};

test "workspace sizing, exact capacity and checked overflow" {
    var model = Model.init(std.testing.allocator);
    defer model.deinit();
    _ = try model.addUniverse(65, null);
    _ = try model.addVariable(0, null);

    var query = Layout{};
    _ = try Storage.layout(&query, &model, .{});
    const bytes = try std.testing.allocator.alignedAlloc(u8, .@"16", query.offset);
    defer std.testing.allocator.free(bytes);

    var good = Layout{ .buffer = bytes };
    _ = try Storage.layout(&good, &model, .{});
    var short = Layout{ .buffer = bytes[0 .. bytes.len - 1] };
    try std.testing.expectError(error.BufferTooSmall, Storage.layout(&short, &model, .{}));

    var huge = Layout{};
    try std.testing.expectError(error.Overflow, huge.take(u64, std.math.maxInt(usize)));
}
