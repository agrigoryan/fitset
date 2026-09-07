//! Explicit C export root; importing the Zig module alone adds no C exports.

const std = @import("std");
const root = @import("root.zig");
const wfc_abi = root.wfc_abi;
const solver_abi = root.solver_abi;
const abi = root.abi;

pub const panic = root.panic;

comptime {
    for (std.meta.declarations(wfc_abi)) |declaration| {
        if (std.mem.startsWith(u8, declaration.name, "fitset_")) {
            @export(&@field(wfc_abi, declaration.name), .{ .name = declaration.name });
        }
    }
    for (std.meta.declarations(solver_abi)) |declaration| {
        if (std.mem.startsWith(u8, declaration.name, "fitset_")) {
            @export(&@field(solver_abi, declaration.name), .{ .name = declaration.name });
        }
    }
    for (std.meta.declarations(abi)) |declaration| {
        if (std.mem.startsWith(u8, declaration.name, "fitset_")) {
            @export(&@field(abi, declaration.name), .{ .name = declaration.name });
        }
    }
}
