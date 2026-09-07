const std = @import("std");
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseSafe });
    const profile = b.option(enum { core, @"wfc-small", @"wfc-count" }, "profile", "Feature profile") orelse .@"wfc-small";
    const opts = b.addOptions();
    opts.addOption(bool, "count", profile == .@"wfc-count");
    opts.addOption(bool, "wfc", profile != .core);
    const module = b.addModule("fitset", .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize });
    module.addOptions("config", opts);
    const linkage: std.builtin.LinkMode = if (b.option(bool, "shared", "Build shared library") orelse false) .dynamic else .static;
    const lib = b.addLibrary(.{ .name = "fitset", .root_module = module, .linkage = linkage });
    b.installFile("include/fitset.h", "include/fitset.h");
    b.installFile("include/fitset_wfc.h", "include/fitset_wfc.h");
    if (@import("builtin").os.tag == .macos and target.result.os.tag.isDarwin() and linkage == .static) {
        const archive = b.addSystemCommand(&.{"python3"});
        archive.addFileArg(b.path("scripts/apple-archive.py"));
        archive.addArtifactArg(lib);
        const repacked = archive.addOutputFileArg("libfitset.a");
        b.getInstallStep().dependOn(&b.addInstallFileWithDir(repacked, .lib, "libfitset.a").step);
    } else b.installArtifact(lib);
    const tests = b.addTest(.{ .root_module = module });
    const run = b.addRunArtifact(tests);
    b.step("test", "Run native tests").dependOn(&run.step);
    const wm = b.createModule(.{ .root_source_file = b.path("src/wasm.zig"), .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }), .optimize = optimize });
    wm.addOptions("config", opts);
    const wasm = b.addExecutable(.{ .name = "fitset", .root_module = wm });
    wasm.entry = .disabled;
    wasm.rdynamic = true;
    wasm.stack_size = 1024 * 1024;
    wasm.initial_memory = 16 * 1024 * 1024;
    wasm.max_memory = 16 * 1024 * 1024;
    const wi = b.addInstallArtifact(wasm, .{});
    b.step("wasm", "Build browser WebAssembly").dependOn(&wi.step);
}
