//! Defects trap without logging, I/O, allocation or unwinding across FFI.

pub const handler = @import("std").debug.FullPanic(trap);

fn trap(_: []const u8, _: ?usize) noreturn {
    @trap();
}
