pub const storage = @import("core/storage.zig");
pub const abi = @import("abi/api.zig");
pub const model = @import("core/model.zig");
pub const rng = @import("core/rng.zig");
pub const Heap = @import("core/heap.zig").Heap;
pub export fn fitset_abi_version() u32 {
    return 1;
}
pub export fn fitset_capabilities() u32 {
    return 1 | (if (@import("config").wfc) @as(u32, 2) else 0) | (if (@import("config").count) @as(u32, 4) else 0);
}
test {
    _ = model;
    _ = storage;
    _ = abi;
    _ = rng;
    _ = Heap;
}

comptime {
    @import("std").testing.refAllDecls(abi);
}
