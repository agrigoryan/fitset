const std = @import("std");
const md = @import("model.zig");
pub const Input = struct { variable: u32, values: []const u32 };
/// Validation/copy is synchronous preparation. Commit only after all checks pass.
pub fn reset(s: anytype, inputs: []const Input, seed: u64) !void {
    if (inputs.len > s.memory.restrictions.len) return error.BufferTooSmall;
    var total: usize = 0;
    for (inputs, 0..) |r, i| {
        if (r.variable >= s.model.variables.items.len) return error.InvalidArgument;
        for (inputs[0..i]) |prior| if (prior.variable == r.variable) return error.InvalidArgument;
        const n = s.model.universes.items[s.model.variables.items[r.variable].universe].size;
        for (r.values) |v| if (v >= n) return error.InvalidArgument;
        total = std.math.add(usize, total, r.values.len) catch return error.Overflow;
    }
    if (total > s.memory.values.len) return error.BufferTooSmall;
    var offset: usize = 0;
    for (inputs, 0..) |r, i| {
        s.memory.restrictions[i] = .{ .variable = r.variable, .offset = @intCast(offset), .len = @intCast(r.values.len) };
        @memcpy(s.memory.values[offset..][0..r.values.len], r.values);
        offset += r.values.len;
    }
    const model = s.model;
    const memory = s.memory;
    var options = s.options;
    options.seed = seed;
    s.* = .{ .model = model, .memory = memory, .options = options, .rng = @import("rng.zig").Rng.init(seed), .restriction_len = inputs.len };
}
pub fn tick(s: anytype) void {
    switch (s.phase) {
        .restrict_start => {
            if (s.cursor == s.restriction_len) {
                s.cursor = 0;
                s.clear_next = .seed_queue;
                s.phase = .clear_queue;
                s.domains_ready = true;
                return;
            }
            s.word = 0;
            s.restrict_index = 0;
            s.restrict_bits = 0;
            s.phase = .restrict_scan;
        },
        .restrict_scan => {
            const r = s.memory.restrictions[s.cursor];
            if (s.restrict_index < r.len) {
                const value = s.memory.values[r.offset + s.restrict_index];
                s.restrict_index += 1;
                if (value / 64 == s.word) s.restrict_bits |= md.mask(value);
            } else s.phase = .restrict_apply;
        },
        .restrict_apply => {
            const r = s.memory.restrictions[s.cursor];
            const v = s.model.variables.items[r.variable];
            const w = v.offset + s.word;
            const old = s.memory.domains[w];
            const bits = old & s.restrict_bits;
            s.memory.domains[w] = bits;
            s.memory.cardinalities[r.variable] -= @popCount(old) - @popCount(bits);
            s.word += 1;
            if (s.word == v.words) {
                s.cursor += 1;
                s.phase = .restrict_start;
            } else {
                s.restrict_index = 0;
                s.restrict_bits = 0;
                s.phase = .restrict_scan;
            }
        },
        else => unreachable,
    }
}

pub fn flat(s: anytype, entries: []const @import("storage.zig").Restriction, values: []const u32, seed: u64) !void {
    if (entries.len > s.memory.restrictions.len or values.len > s.memory.values.len) return error.BufferTooSmall;
    for (entries, 0..) |r, i| {
        if (r.variable >= s.model.variables.items.len or r.offset > values.len or r.len > values.len - r.offset) return error.InvalidArgument;
        for (entries[0..i]) |previous| if (previous.variable == r.variable) return error.InvalidArgument;
        const n = s.model.universes.items[s.model.variables.items[r.variable].universe].size;
        for (values[r.offset..][0..r.len]) |v| if (v >= n) return error.InvalidArgument;
    }
    @memcpy(s.memory.restrictions[0..entries.len], entries);
    @memcpy(s.memory.values[0..values.len], values);
    const m = s.model;
    const memory = s.memory;
    var options = s.options;
    options.seed = seed;
    s.* = .{ .model = m, .memory = memory, .options = options, .rng = @import("rng.zig").Rng.init(seed), .restriction_len = entries.len };
}
