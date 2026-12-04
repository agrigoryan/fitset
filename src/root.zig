//! Zig API for finite-domain CSP models, bounded solvers, and authored-tile WFC.
//! Importing this module does not add C exports; those belong to c.zig.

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
    _ = @import("core/selection_test.zig");
    _ = @import("core/propagation_test.zig");
    _ = @import("core/enumeration_test.zig");
    _ = solver;
    _ = model;
    _ = storage;
    _ = abi;
    _ = rng;
    _ = Heap;
}
