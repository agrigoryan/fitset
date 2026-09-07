// Explicit C export root; importing the Zig module alone adds no C exports.
const root = @import("root.zig");
const wfc_abi = root.wfc_abi;
const solver_abi = root.solver_abi;
const abi = root.abi;
pub const panic = root.panic;
comptime {
    for (@import("std").meta.declarations(wfc_abi)) |d| {
        if (@import("std").mem.startsWith(u8, d.name, "fitset_")) @export(&@field(wfc_abi, d.name), .{ .name = d.name });
    }
    for (@import("std").meta.declarations(solver_abi)) |d| {
        if (@import("std").mem.startsWith(u8, d.name, "fitset_")) @export(&@field(solver_abi, d.name), .{ .name = d.name });
    }
    for (@import("std").meta.declarations(abi)) |d| {
        if (@import("std").mem.startsWith(u8, d.name, "fitset_")) @export(&@field(abi, d.name), .{ .name = d.name });
    }
}
