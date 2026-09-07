//! Reproducible source ZIP and SHA-256 manifest for locally built artifacts.

const std = @import("std");
const common = @import("common.zig");
const Zip = @import("zip.zig");

const source_name = "fitset-0.1.0-source.zip";
const artifact_extensions = [_][]const u8{
    ".a",   ".so", ".dylib", ".dll",       ".lib",   ".h", ".wasm",
    ".mjs", ".ts", ".cmake", ".modulemap", ".plist",
};

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);
    if (args.len < 3 or args.len > 4) {
        std.debug.print("usage: fitset-release ROOT OUTPUT_DIRECTORY [ARTIFACT_ROOT]\n", .{});
        return error.InvalidArguments;
    }

    const io = init.io;
    const root_path = try std.Io.Dir.cwd().realPathFileAlloc(io, args[1], allocator);
    const output_path = try common.absolutePath(allocator, io, args[2]);
    const artifact_path = if (args.len == 4)
        try common.absolutePath(allocator, io, args[3])
    else
        try std.fs.path.join(allocator, &.{ root_path, "zig-out" });
    try std.Io.Dir.cwd().createDirPath(io, output_path);
    var root = try std.Io.Dir.cwd().openDir(io, root_path, .{});
    defer root.close(io);

    const listed = try common.run(allocator, io, &.{
        "git", "ls-files", "--cached", "--others", "--exclude-standard", "-z",
    }, root_path, null);
    var paths: std.ArrayList([]const u8) = .empty;
    var names = std.mem.splitScalar(u8, listed, 0);
    while (names.next()) |name| {
        if (name.len != 0) try paths.append(allocator, name);
    }
    std.mem.sort([]const u8, paths.items, {}, common.lessThan);

    var archive = Zip.init(init.gpa);
    defer archive.deinit();
    var previous: []const u8 = "";
    for (paths.items) |name| {
        if (std.mem.eql(u8, previous, name)) continue;
        previous = name;
        const absolute = try std.fs.path.join(allocator, &.{ root_path, name });
        // Custom output locations must not recursively include earlier source packages.
        if (isWithin(output_path, absolute)) continue;
        const metadata = root.statFile(io, name, .{}) catch |err| switch (err) {
            error.FileNotFound => continue,
            else => return err,
        };
        if (metadata.kind != .file) continue;

        const bytes = try root.readFileAlloc(io, name, init.gpa, .limited(std.math.maxInt(u32)));
        defer init.gpa.free(bytes);
        const zip_name = try std.fmt.allocPrint(allocator, "fitset/{s}", .{name});
        normalizeSeparators(zip_name);
        const executable = if (std.Io.File.Permissions.has_executable_bit)
            metadata.permissions.toMode() & 0o111 != 0
        else
            false;
        try archive.add(zip_name, bytes, executable);
    }

    const source_path = try std.fs.path.join(allocator, &.{ output_path, source_name });
    try std.Io.Dir.cwd().writeFile(io, .{
        .sub_path = source_path,
        .data = try archive.finish(),
    });

    var artifacts: std.ArrayList([]const u8) = .empty;
    try artifacts.append(allocator, source_path);
    for ([_][]const u8{ "packages", "qualification" }) |folder| {
        const path = try std.fs.path.join(allocator, &.{ artifact_path, folder });
        try collectArtifacts(allocator, io, path, &artifacts);
    }
    std.mem.sort([]const u8, artifacts.items, {}, common.lessThan);

    var manifest: std.Io.Writer.Allocating = .init(init.gpa);
    defer manifest.deinit();
    var json: std.json.Stringify = .{
        .writer = &manifest.writer,
        .options = .{ .whitespace = .indent_2 },
    };
    try json.beginObject();
    for (artifacts.items) |path| {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, init.gpa, .unlimited);
        defer init.gpa.free(bytes);
        var hash: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(bytes, &hash, .{});
        const hex = std.fmt.bytesToHex(hash, .lower);
        const relative = try std.fs.path.relative(allocator, root_path, null, root_path, path);
        normalizeSeparators(relative);
        try json.objectField(relative);
        try json.write(.{ .bytes = bytes.len, .sha256 = &hex });
    }
    try json.endObject();
    try manifest.writer.writeByte('\n');
    try std.Io.Dir.cwd().writeFile(io, .{
        .sub_path = try std.fs.path.join(allocator, &.{ output_path, "checksums.json" }),
        .data = manifest.written(),
    });
    std.debug.print("{s}: {d} source entries; {d} local artifacts checksummed\n", .{
        source_path, archive.entryCount(), artifacts.items.len,
    });
}

fn collectArtifacts(
    allocator: std.mem.Allocator,
    io: std.Io,
    folder: []const u8,
    paths: *std.ArrayList([]const u8),
) !void {
    var directory = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch |err|
        switch (err) {
            error.FileNotFound => return,
            else => return err,
        };
    defer directory.close(io);
    var walker = try directory.walk(allocator);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (std.mem.indexOf(u8, entry.basename, "previous-") != null) {
            if (entry.kind == .directory) walker.leave(io);
            continue;
        }
        if (entry.kind != .file) continue;
        const extension = std.fs.path.extension(entry.basename);
        for (artifact_extensions) |allowed| {
            if (std.mem.eql(u8, extension, allowed)) {
                try paths.append(allocator, try std.fs.path.join(allocator, &.{ folder, entry.path }));
                break;
            }
        }
    }
}

fn isWithin(directory: []const u8, path: []const u8) bool {
    return std.mem.startsWith(u8, path, directory) and
        (path.len == directory.len or std.fs.path.isSep(path[directory.len]));
}

fn normalizeSeparators(path: []u8) void {
    if (@import("builtin").os.tag == .windows) {
        for (path) |*byte| {
            if (byte.* == '\\') byte.* = '/';
        }
    }
}
