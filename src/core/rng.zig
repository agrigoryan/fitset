const std = @import("std");

/// PCG-XSH-RR 64/32. Fixed stream 54; standard two-transition initialization.
pub const Rng = struct {
    state: u64,

    pub fn init(seed: u64) Rng {
        var rng = Rng{ .state = 0 };
        _ = rng.next();
        rng.state +%= seed;
        _ = rng.next();
        return rng;
    }

    pub fn next(self: *Rng) u32 {
        const old = self.state;
        self.state = old *% 6364136223846793005 +% 109;
        const xor_shifted: u32 = @truncate(((old >> 18) ^ old) >> 27);
        const rotation: u5 = @intCast(old >> 59);
        return std.math.rotr(u32, xor_shifted, rotation);
    }
};

test "published PCG seed 42 stream 54 vector" {
    var rng = Rng.init(42);
    const expected = [_]u32{
        0xa15c02b7,
        0x7b47f409,
        0xba1d3330,
        0x83d2f293,
        0xbfa4784b,
        0xcbed606e,
    };
    for (expected) |value| {
        try std.testing.expectEqual(value, rng.next());
    }
}
