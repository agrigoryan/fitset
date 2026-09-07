//! Assemble an APK without changing aapt2's cached output.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return error.ExpectedBaseApkPayloadAndOutput;

    const cwd = std.Io.Dir.cwd();
    try cwd.copyFile(args[1], cwd, args[3], init.io, .{ .replace = true });
    const result = try std.process.run(init.gpa, init.io, .{
        .argv = &.{ "jar", "--update", "--file", args[3], "--no-compress", "-C", args[2], "." },
    });
    defer init.gpa.free(result.stdout);
    defer init.gpa.free(result.stderr);
    switch (result.term) {
        .exited => |code| if (code == 0) return,
        else => {},
    }
    std.debug.print("{s}{s}", .{ result.stdout, result.stderr });
    return error.JarFailed;
}
