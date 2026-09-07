//! Native artifacts and installation layout, shared by ordinary and matrix builds.

const std = @import("std");

pub const Profile = enum { core, @"wfc-small", @"wfc-count" };

pub const Settings = struct {
    optimize: std.builtin.OptimizeMode,
    profile: Profile,
    advanced_propagation: bool,
};

pub const Artifact = struct {
    library: *std.Build.Step.Compile,
    binary: std.Build.LazyPath,
    target: std.Build.ResolvedTarget,
    linkage: std.builtin.LinkMode,
};

pub const Platform = struct {
    name: []const u8,
    triple: []const u8,
    shared: bool = true,
};

pub const platforms = [_]Platform{
    .{ .name = "macos-arm64", .triple = "aarch64-macos.13.0" },
    .{ .name = "macos-x64", .triple = "x86_64-macos.13.0" },
    .{ .name = "linux-arm64", .triple = "aarch64-linux-gnu.2.36" },
    .{ .name = "linux-x64", .triple = "x86_64-linux-gnu.2.36" },
    .{ .name = "windows-x64", .triple = "x86_64-windows-msvc" },
    .{ .name = "ios-device", .triple = "aarch64-ios.15.0", .shared = false },
    .{ .name = "ios-simulator", .triple = "aarch64-ios.15.0-simulator", .shared = false },
    .{ .name = "android-arm64", .triple = "aarch64-linux-android", .shared = false },
    .{ .name = "android-x64", .triple = "x86_64-linux-android", .shared = false },
};

pub fn options(b: *std.Build, settings: Settings, growth: bool) *std.Build.Step.Options {
    const config = b.addOptions();
    config.addOption(bool, "wasm_growth", growth);
    config.addOption(bool, "count", settings.profile == .@"wfc-count");
    config.addOption(bool, "wfc", settings.profile != .core);
    config.addOption(bool, "advanced_propagation", settings.advanced_propagation);
    return config;
}

pub fn add(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    settings: Settings,
    linkage: std.builtin.LinkMode,
    archive_tool: *std.Build.Step.Compile,
) Artifact {
    const module = b.createModule(.{
        .root_source_file = b.path("src/c.zig"),
        .target = target,
        .optimize = settings.optimize,
    });
    module.addOptions("config", options(b, settings, false));
    if (target.result.os.tag == .linux) module.pic = true;
    const library = b.addLibrary(.{ .name = "fitset", .root_module = module, .linkage = linkage });
    // Foreign linkers need the compiler support routines in the shipped library.
    library.bundle_compiler_rt = true;
    var binary = library.getEmittedBin();
    if (@import("builtin").os.tag == .macos and target.result.os.tag.isDarwin() and
        linkage == .static)
    {
        const archive = b.addRunArtifact(archive_tool);
        archive.addArtifactArg(library);
        binary = archive.addOutputFileArg("libfitset.a");
    }
    return .{ .library = library, .binary = binary, .target = target, .linkage = linkage };
}

/// Install into a prefix-relative subdirectory; dependencies remain in the build graph.
pub fn install(
    b: *std.Build,
    step: *std.Build.Step,
    artifact: Artifact,
    settings: Settings,
    prefix: []const u8,
) void {
    const windows = artifact.target.result.os.tag == .windows;
    const shared = artifact.linkage == .dynamic;
    const filename = if (!shared)
        (if (windows) "lib/fitset.lib" else "lib/libfitset.a")
    else if (windows)
        "bin/fitset.dll"
    else if (artifact.target.result.os.tag.isDarwin())
        "lib/libfitset.dylib"
    else
        "lib/libfitset.so";
    installFile(b, step, artifact.binary, prefix, filename);
    if (windows and shared) {
        installFile(b, step, artifact.library.getEmittedImplib(), prefix, "lib/fitset.lib");
    }
    for ([_][]const u8{ "fitset.h", "fitset_wfc.h", "module.modulemap" }) |name| {
        const relative = b.fmt("include/{s}", .{name});
        installFile(b, step, b.path(relative), prefix, relative);
    }

    const files = b.addWriteFiles();
    const metadata = files.add("build.json", b.fmt(
        "{{\"zig\":\"0.16.0\",\"mode\":\"{s}\",\"profile\":\"{s}\"," ++
            "\"cpu\":\"{s}\",\"target\":\"{s}\",\"advanced_propagation\":{s}}}\n",
        .{
            @tagName(settings.optimize),                            @tagName(settings.profile),
            artifact.target.result.cpu.model.name,                  artifact.target.result.zigTriple(b.allocator) catch @panic("OOM"),
            if (settings.advanced_propagation) "true" else "false",
        },
    ));
    installFile(b, step, metadata, prefix, "share/fitset/build.json");
    const cmake = files.add("FitsetConfig.cmake", b.fmt(
        "get_filename_component(_fitset_root" ++
            " \"${{CMAKE_CURRENT_LIST_DIR}}/../../..\" ABSOLUTE)\n" ++
            "add_library(fitset::fitset {s} IMPORTED)\n" ++
            "set_target_properties(fitset::fitset PROPERTIES" ++
            " IMPORTED_LOCATION \"${{_fitset_root}}/{s}\"" ++
            " INTERFACE_INCLUDE_DIRECTORIES \"${{_fitset_root}}/include\"{s})\n",
        .{
            if (shared) "SHARED" else "STATIC",                                                    filename,
            if (windows and shared) " IMPORTED_IMPLIB \"${_fitset_root}/lib/fitset.lib\"" else "",
        },
    ));
    installFile(b, step, cmake, prefix, "lib/cmake/Fitset/FitsetConfig.cmake");
}

fn installFile(
    b: *std.Build,
    step: *std.Build.Step,
    source: std.Build.LazyPath,
    prefix: []const u8,
    relative: []const u8,
) void {
    const destination = if (prefix.len == 0) relative else b.pathJoin(&.{ prefix, relative });
    step.dependOn(&b.addInstallFile(source, destination).step);
}
