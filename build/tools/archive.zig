//! Repack Zig archives with Apple's tools for 8-byte Mach-O member alignment.

const std = @import("std");
const common = @import("common.zig");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);
    if (args.len != 3) {
        std.debug.print("usage: fitset-archive SOURCE_ARCHIVE OUTPUT_ARCHIVE\n", .{});
        return error.InvalidArguments;
    }

    const io = init.io;
    const source = try std.Io.Dir.cwd().realPathFileAlloc(io, args[1], allocator);
    const output = try common.absolutePath(allocator, io, args[2]);
    const parent = std.fs.path.dirname(output) orelse return error.InvalidOutputPath;
    try std.Io.Dir.cwd().createDirPath(io, parent);

    // An isolated directory keeps simultaneous target builds from sharing objects.
    var random: [16]u8 = undefined;
    io.random(&random);
    const temporary = try std.fmt.allocPrint(allocator, "{s}/.fitset-archive-{x}", .{
        parent, random,
    });
    try std.Io.Dir.cwd().createDir(io, temporary, .fromMode(0o700));
    defer std.Io.Dir.cwd().deleteTree(io, temporary) catch {};
    var directory = try std.Io.Dir.cwd().openDir(io, temporary, .{ .iterate = true });
    defer directory.close(io);

    _ = try common.run(allocator, io, &.{ "/usr/bin/ar", "-x", source }, temporary, null);
    var objects: std.ArrayList([]const u8) = .empty;
    var iterator = directory.iterate();
    while (try iterator.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".o")) continue;
        // LLVM archives may contain members whose extracted mode has no read bit.
        try directory.setFilePermissions(io, entry.name, .fromMode(0o600), .{});
        try objects.append(allocator, try std.fs.path.join(allocator, &.{ temporary, entry.name }));
    }
    if (objects.items.len == 0) return error.NoObjectFiles;
    std.mem.sort([]const u8, objects.items, {}, common.lessThan);

    var command: std.ArrayList([]const u8) = .empty;
    try command.appendSlice(allocator, &.{ "/usr/bin/libtool", "-static", "-o", output });
    try command.appendSlice(allocator, objects.items);
    try init.environ_map.put("ZERO_AR_DATE", "1");
    _ = try common.run(allocator, io, command.items, temporary, init.environ_map);
}
