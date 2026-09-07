//! Minimal ZIP32 writer: sorted caller-provided files, fixed dates and Unix modes.

const std = @import("std");
const Zip = @This();

allocator: std.mem.Allocator,
output: std.Io.Writer.Allocating,
central: std.Io.Writer.Allocating,
entries: u16 = 0,

// DOS date for 2026-09-06, matching the original source-package convention.
const modification_date: u16 = ((2026 - 1980) << 9) | (9 << 5) | 6;

pub fn init(allocator: std.mem.Allocator) Zip {
    return .{
        .allocator = allocator,
        .output = .init(allocator),
        .central = .init(allocator),
    };
}

pub fn deinit(self: *Zip) void {
    self.output.deinit();
    self.central.deinit();
}

/// Names use forward slashes. ZIP64 is deliberately rejected for source packages.
pub fn add(self: *Zip, name: []const u8, data: []const u8, executable: bool) !void {
    if (name.len > std.math.maxInt(u16) or self.entries == std.math.maxInt(u16))
        return error.SourceArchiveTooLarge;
    const uncompressed_size = std.math.cast(u32, data.len) orelse
        return error.SourceArchiveTooLarge;
    const offset = std.math.cast(u32, self.output.written().len) orelse
        return error.SourceArchiveTooLarge;

    var compressed: std.Io.Writer.Allocating = try .initCapacity(self.allocator, 4096);
    defer compressed.deinit();
    var buffer: [std.compress.flate.max_window_len]u8 = undefined;
    var compressor = try std.compress.flate.Compress.init(
        &compressed.writer,
        &buffer,
        .raw,
        .best,
    );
    try compressor.writer.writeAll(data);
    try compressor.finish();
    const compressed_size = std.math.cast(u32, compressed.written().len) orelse
        return error.SourceArchiveTooLarge;
    const crc = std.hash.Crc32.hash(data);

    try writeRecord(&self.output.writer, std.zip.LocalFileHeader{
        .signature = std.zip.local_file_header_sig,
        .version_needed_to_extract = 20,
        .flags = @bitCast(@as(u16, 0x800)), // UTF-8 filenames.
        .compression_method = .deflate,
        .last_modification_time = 0,
        .last_modification_date = modification_date,
        .crc32 = crc,
        .compressed_size = compressed_size,
        .uncompressed_size = uncompressed_size,
        .filename_len = @intCast(name.len),
        .extra_len = 0,
    });
    try self.output.writer.writeAll(name);
    try self.output.writer.writeAll(compressed.written());

    try writeRecord(&self.central.writer, std.zip.CentralDirectoryFileHeader{
        .signature = std.zip.central_file_header_sig,
        .version_made_by = (3 << 8) | 20, // Unix host and ZIP 2.0.
        .version_needed_to_extract = 20,
        .flags = @bitCast(@as(u16, 0x800)),
        .compression_method = .deflate,
        .last_modification_time = 0,
        .last_modification_date = modification_date,
        .crc32 = crc,
        .compressed_size = compressed_size,
        .uncompressed_size = uncompressed_size,
        .filename_len = @intCast(name.len),
        .extra_len = 0,
        .comment_len = 0,
        .disk_number = 0,
        .internal_file_attributes = 0,
        .external_file_attributes = @as(u32, if (executable) 0o100755 else 0o100644) << 16,
        .local_file_header_offset = offset,
    });
    try self.central.writer.writeAll(name);
    self.entries += 1;
}

/// Finish once, after all files. Returned bytes remain owned by this writer.
pub fn finish(self: *Zip) ![]const u8 {
    const offset = std.math.cast(u32, self.output.written().len) orelse
        return error.SourceArchiveTooLarge;
    const size = std.math.cast(u32, self.central.written().len) orelse
        return error.SourceArchiveTooLarge;
    try self.output.writer.writeAll(self.central.written());
    try writeRecord(&self.output.writer, std.zip.EndRecord{
        .signature = std.zip.end_record_sig,
        .disk_number = 0,
        .central_directory_disk_number = 0,
        .record_count_disk = self.entries,
        .record_count_total = self.entries,
        .central_directory_size = size,
        .central_directory_offset = offset,
        .comment_len = 0,
    });
    return self.output.written();
}

pub fn entryCount(self: *const Zip) u16 {
    return self.entries;
}

fn writeRecord(writer: *std.Io.Writer, record: anytype) !void {
    var little_endian = record;
    if (@import("builtin").cpu.arch.endian() != .little)
        std.mem.byteSwapAllFields(@TypeOf(record), &little_endian);
    try writer.writeAll(std.mem.asBytes(&little_endian));
}

test "source entries round-trip with fixed dates, modes and valid central offsets" {
    var archive = Zip.init(std.testing.allocator);
    defer archive.deinit();
    const names = [_][]const u8{ "fitset/empty", "fitset/scripts/zig", "fitset/é.txt" };
    const contents = [_][]const u8{ "", "#!/bin/sh\nexec zig \"$@\"\n", "hello hello hello\n" };
    for (names, contents, 0..) |name, content, index| {
        try archive.add(name, content, index == 1);
    }
    const bytes = try archive.finish();
    var trailer: std.Io.Reader = .fixed(bytes[bytes.len - @sizeOf(std.zip.EndRecord) ..]);
    const ending = try trailer.takeStruct(std.zip.EndRecord, .little);
    try std.testing.expectEqual(std.zip.end_record_sig, ending.signature);
    try std.testing.expectEqual(3, ending.record_count_total);

    var central: std.Io.Reader = .fixed(bytes[ending.central_directory_offset..]);
    for (names, contents, 0..) |name, content, index| {
        const header = try central.takeStruct(std.zip.CentralDirectoryFileHeader, .little);
        try std.testing.expectEqualStrings(name, try central.take(header.filename_len));
        try std.testing.expectEqual(modification_date, header.last_modification_date);
        try std.testing.expectEqual(0, header.last_modification_time);
        try std.testing.expectEqual(@as(u32, if (index == 1) 0o100755 else 0o100644) << 16, header.external_file_attributes);

        var local: std.Io.Reader = .fixed(bytes[header.local_file_header_offset..]);
        const local_header = try local.takeStruct(std.zip.LocalFileHeader, .little);
        try std.testing.expectEqualStrings(name, try local.take(local_header.filename_len));
        var compressed: std.Io.Reader = .fixed(try local.take(local_header.compressed_size));
        var buffer: [std.compress.flate.max_window_len]u8 = undefined;
        var decompressor = std.compress.flate.Decompress.init(&compressed, .raw, &buffer);
        const decoded = try decompressor.reader.allocRemaining(std.testing.allocator, .unlimited);
        defer std.testing.allocator.free(decoded);
        try std.testing.expectEqualStrings(content, decoded);
        try std.testing.expectEqual(std.hash.Crc32.hash(decoded), local_header.crc32);
        try std.testing.expectEqual(decoded.len, local_header.uncompressed_size);
    }
}
