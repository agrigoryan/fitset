const std = @import("std");
/// PCG-XSH-RR 64/32. Fixed stream 54; standard two-transition initialization.
pub const Rng = struct {
    state: u64,
    pub fn init(seed: u64) Rng {
        var r = Rng{ .state = 0 };
        _ = r.next();
        r.state +%= seed;
        _ = r.next();
        return r;
    }
    pub fn next(r: *Rng) u32 {
        const old = r.state;
        r.state = old *% 6364136223846793005 +% 109;
        const x: u32 = @truncate(((old >> 18) ^ old) >> 27);
        const rot: u5 = @intCast(old >> 59);
        return std.math.rotr(u32, x, rot);
    }
};
test "published PCG seed 42 stream 54 vector" {
    var r = Rng.init(42);
    for ([_]u32{ 0xa15c02b7, 0x7b47f409, 0xba1d3330, 0x83d2f293, 0xbfa4784b, 0xcbed606e }) |x|
        try std.testing.expectEqual(x, r.next());
}
