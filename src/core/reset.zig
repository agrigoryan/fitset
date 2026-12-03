const std = @import("std");
const model = @import("model.zig");
const Restriction = @import("storage.zig").Restriction;
const Rng = @import("rng.zig").Rng;

pub const Input = struct {
    variable: u32,
    values: []const u32,
};

/// Copies new root restrictions, replacing earlier pins. Inputs must not alias the
/// workspace. Validation is synchronous; errors leave the existing solve intact.
pub fn reset(solver: anytype, inputs: []const Input, seed: u64) !void {
    if (inputs.len > solver.memory.restrictions.len) return error.BufferTooSmall;
    var total: usize = 0;
    for (inputs, 0..) |input, index| {
        if (input.variable >= solver.model.variables.items.len) return error.InvalidArgument;
        for (inputs[0..index]) |prior| {
            if (prior.variable == input.variable) return error.InvalidArgument;
        }
        const variable = solver.model.variables.items[input.variable];
        const size = solver.model.universes.items[variable.universe].size;
        for (input.values) |value| {
            if (value >= size) return error.InvalidArgument;
        }
        total = std.math.add(usize, total, input.values.len) catch return error.Overflow;
    }
    if (total > solver.memory.values.len) return error.BufferTooSmall;

    var offset: usize = 0;
    for (inputs, 0..) |input, index| {
        solver.memory.restrictions[index] = .{
            .variable = input.variable,
            .offset = @intCast(offset),
            .len = @intCast(input.values.len),
        };
        @memcpy(solver.memory.values[offset..][0..input.values.len], input.values);
        offset += input.values.len;
    }
    const compiled = solver.model;
    const memory = solver.memory;
    var options = solver.options;
    options.seed = seed;
    const hints_set = solver.selection.hints_set;
    solver.* = .{
        .model = compiled,
        .memory = memory,
        .options = options,
        .rng = Rng.init(seed),
        .restriction_len = inputs.len,
        .selection = .{ .hints_set = hints_set },
    };
}

/// Applies copied restrictions one value/word per tick, without undo trail entries.
pub inline fn tick(solver: anytype, comptime phase: @import("solver.zig").Phase) void {
    switch (phase) {
        .restrict_start => {
            if (solver.cursor == solver.restriction_len) {
                solver.cursor = 0;
                solver.qhead = 0;
                solver.qtail = 0;
                // Empty count scopes do not participate in any variable's incidence.
                if (!solver.root_all_supported or solver.model.counts.items.len != 0) {
                    solver.phase = .seed_queue;
                } else if (solver.memory.constraint_weights.len != 0 and !solver.selection.weights_ready) {
                    solver.phase = .seed_weights;
                } else {
                    solver.phase = .seed_empty_queue;
                }
                solver.domains_ready = true;
                return;
            }
            solver.word = 0;
            solver.restrict_index = 0;
            solver.restrict_bits = 0;
            solver.phase = .restrict_scan;
        },
        .restrict_scan => {
            const restriction = solver.memory.restrictions[solver.cursor];
            if (solver.restrict_index < restriction.len) {
                const value = solver.memory.values[restriction.offset + solver.restrict_index];
                solver.restrict_index += 1;
                if (value / 64 == solver.word) solver.restrict_bits |= model.mask(value);
            } else {
                solver.phase = .restrict_apply;
            }
        },
        .restrict_apply => {
            const restriction = solver.memory.restrictions[solver.cursor];
            const variable = solver.model.variables.items[restriction.variable];
            const word_index = variable.offset + solver.word;
            const old = solver.memory.domains[word_index];
            const bits = old & solver.restrict_bits;
            solver.memory.domains[word_index] = bits;
            const cardinality = solver.memory.cardinalities[restriction.variable] - @popCount(old & ~bits);
            solver.setCardinality(restriction.variable, cardinality, word_index, bits);
            solver.root_all_supported = solver.root_all_supported and cardinality > variable.safe_above;
            solver.word += 1;
            if (solver.word == variable.words) {
                solver.cursor += 1;
                solver.phase = .restrict_start;
            } else {
                solver.restrict_index = 0;
                solver.restrict_bits = 0;
                solver.phase = .restrict_scan;
            }
        },
        else => unreachable,
    }
}

/// C ABI form of reset, with the same transactional and non-aliasing contract.
pub fn flat(solver: anytype, entries: []const Restriction, values: []const u32, seed: u64) !void {
    if (entries.len > solver.memory.restrictions.len or values.len > solver.memory.values.len) {
        return error.BufferTooSmall;
    }
    for (entries, 0..) |entry, index| {
        if (entry.variable >= solver.model.variables.items.len or
            entry.offset > values.len or entry.len > values.len - entry.offset)
        {
            return error.InvalidArgument;
        }
        for (entries[0..index]) |previous| {
            if (previous.variable == entry.variable) return error.InvalidArgument;
        }
        const variable = solver.model.variables.items[entry.variable];
        const size = solver.model.universes.items[variable.universe].size;
        for (values[entry.offset..][0..entry.len]) |value| {
            if (value >= size) return error.InvalidArgument;
        }
    }

    @memcpy(solver.memory.restrictions[0..entries.len], entries);
    @memcpy(solver.memory.values[0..values.len], values);
    const compiled = solver.model;
    const memory = solver.memory;
    var options = solver.options;
    options.seed = seed;
    const hints_set = solver.selection.hints_set;
    solver.* = .{
        .model = compiled,
        .memory = memory,
        .options = options,
        .rng = Rng.init(seed),
        .restriction_len = entries.len,
        .selection = .{ .hints_set = hints_set },
    };
}
