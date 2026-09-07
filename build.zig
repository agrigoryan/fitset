const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = .{ .cpu_model = .baseline } });
    const optimize = b.standardOptimizeOption(.{});
    const profile = b.option(enum {
        core,
        @"wfc-small",
        @"wfc-count",
    }, "profile", "Feature profile") orelse .@"wfc-small";
    const growth = b.option(
        bool,
        "wasm-growth",
        "Build optional growing-memory Wasm profile",
    ) orelse false;
    const options = b.addOptions();
    options.addOption(bool, "wasm_growth", growth);
    options.addOption(bool, "count", profile == .@"wfc-count");
    options.addOption(bool, "wfc", profile != .core);
    options.addOption(bool, "advanced_propagation", b.option(
        bool,
        "advanced-propagation",
        "Include cached-support and AC-4 propagation",
    ) orelse true);

    const module = b.addModule("fitset", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    module.addOptions("config", options);

    const c_module = b.createModule(.{
        .root_source_file = b.path("src/c.zig"),
        .target = target,
        .optimize = optimize,
    });
    c_module.addOptions("config", options);
    if (target.result.os.tag == .linux) c_module.pic = true;
    const shared = b.option(bool, "shared", "Build shared library") orelse false;
    const linkage: std.builtin.LinkMode = if (shared)
        .dynamic
    else
        .static;
    const library = b.addLibrary(.{
        .name = "fitset",
        .root_module = c_module,
        .linkage = linkage,
    });
    // Foreign linkers need Zig's stack-probe and other compiler support routines.
    library.bundle_compiler_rt = true;

    const files = b.addWriteFiles();
    const metadata = files.add("build.json", b.fmt(
        "{{\"zig\":\"0.16.0\",\"mode\":\"{s}\",\"profile\":\"{s}\",\"cpu\":\"{s}\"}}\n",
        .{ @tagName(optimize), @tagName(profile), target.result.cpu.model.name },
    ));
    b.getInstallStep().dependOn(&b.addInstallFile(metadata, "share/fitset/build.json").step);

    const windows = target.result.os.tag == .windows;
    const filename = if (linkage == .static)
        (if (windows) "lib/fitset.lib" else "lib/libfitset.a")
    else if (windows)
        "bin/fitset.dll"
    else if (target.result.os.tag.isDarwin())
        "lib/libfitset.dylib"
    else
        "lib/libfitset.so";
    const cmake = files.add("FitsetConfig.cmake", b.fmt(
        "get_filename_component(_fitset_root" ++
            " \"${{CMAKE_CURRENT_LIST_DIR}}/../../..\" ABSOLUTE)\n" ++
            "add_library(fitset::fitset {s} IMPORTED)\n" ++
            "set_target_properties(fitset::fitset PROPERTIES" ++
            " IMPORTED_LOCATION \"${{_fitset_root}}/{s}\"" ++
            " INTERFACE_INCLUDE_DIRECTORIES \"${{_fitset_root}}/include\"{s})\n",
        .{
            if (linkage == .static) "STATIC" else "SHARED",
            filename,
            if (windows and linkage == .dynamic)
                " IMPORTED_IMPLIB \"${_fitset_root}/lib/fitset.lib\""
            else
                "",
        },
    ));
    const install_cmake = b.addInstallFile(cmake, "lib/cmake/Fitset/FitsetConfig.cmake");
    b.getInstallStep().dependOn(&install_cmake.step);
    b.installFile("include/module.modulemap", "include/module.modulemap");
    b.installFile("include/fitset.h", "include/fitset.h");
    b.installFile("include/fitset_wfc.h", "include/fitset_wfc.h");
    if (@import("builtin").os.tag == .macos and
        target.result.os.tag.isDarwin() and linkage == .static)
    {
        // Repack Mach-O members for compatibility with Apple's archive linker.
        const archive = b.addSystemCommand(&.{"python3"});
        archive.addFileArg(b.path("scripts/apple-archive.py"));
        archive.addArtifactArg(library);
        const repacked = archive.addOutputFileArg("libfitset.a");
        b.getInstallStep().dependOn(&b.addInstallFileWithDir(repacked, .lib, "libfitset.a").step);
    } else {
        b.installArtifact(library);
    }

    const tests = b.addTest(.{ .root_module = module });
    const run_tests = b.addRunArtifact(tests);
    b.step("test", "Run native tests").dependOn(&run_tests.step);

    const wasm_module = b.createModule(.{
        .root_source_file = b.path("src/wasm.zig"),
        .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }),
        .optimize = optimize,
        // Shipping Wasm omits DWARF; retain it explicitly when debugging optimized builds.
        .strip = b.option(bool, "wasm-strip", "Strip Wasm debug information") orelse
            (optimize != .Debug),
    });
    wasm_module.addOptions("config", options);
    const wasm = b.addExecutable(.{
        .name = if (growth) "fitset-growth" else "fitset",
        .root_module = wasm_module,
    });
    wasm.entry = .disabled;
    wasm.rdynamic = true;
    wasm.stack_size = 1024 * 1024;
    wasm.initial_memory = 16 * 1024 * 1024;
    wasm.max_memory = (if (growth) @as(u64, 64) else 16) * 1024 * 1024;

    const web_step = b.step("wasm", "Build browser WebAssembly");
    for ([_][]const u8{ "fitset.mjs", "fitset.d.ts", "worker.mjs" }) |name| {
        const asset = b.addInstallFile(
            b.path(b.fmt("bindings/web/{s}", .{name})),
            b.fmt("bin/{s}", .{name}),
        );
        web_step.dependOn(&asset.step);
    }
    const install_wasm = b.addInstallArtifact(wasm, .{});
    web_step.dependOn(&install_wasm.step);
}
