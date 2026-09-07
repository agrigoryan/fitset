pub const wfc_abi = @import("abi/wfc.zig");
pub const wfc = @import("wfc/grid.zig");
pub const tiles = @import("wfc/tiles.zig");
pub const solver_abi = @import("abi/solver.zig");
pub const solver = @import("core/solver.zig");
pub const panic = @import("panic.zig").handler;
pub const storage = @import("core/storage.zig");
pub const abi = @import("abi/api.zig");
pub const model = @import("core/model.zig");
pub const rng = @import("core/rng.zig");
pub const Heap = @import("core/heap.zig").Heap;
test {
    _ = wfc;
    _ = tiles;
    _ = @import("core/lifecycle_test.zig");
    _ = solver;
    _ = model;
    _ = storage;
    _ = abi;
    _ = rng;
    _ = Heap;
}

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
