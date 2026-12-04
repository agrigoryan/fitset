const std = @import("std");
const native = @import("build/native.zig");
const mobile = @import("build/mobile.zig");
const web = @import("build/web.zig");
const raylib = @import("build/raylib.zig");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = .{ .cpu_model = .baseline } });
    const optimize = b.standardOptimizeOption(.{});
    const settings = native.Settings{
        .optimize = optimize,
        .profile = b.option(native.Profile, "profile", "Feature profile") orelse .@"wfc-small",
        .advanced_propagation = b.option(
            bool,
            "advanced-propagation",
            "Include cached-support and AC-4 propagation",
        ) orelse true,
    };
    const growth = b.option(bool, "wasm-growth", "Build optional growing-memory Wasm profile") orelse false;
    const strip = b.option(bool, "wasm-strip", "Strip Wasm debug information") orelse (optimize != .Debug);
    const shared = b.option(bool, "shared", "Build shared library") orelse false;
    const archive_tool = hostTool(b, "fitset-archive", "build/tools/archive.zig");

    const module = b.addModule("fitset", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    module.addOptions("config", native.options(b, settings, growth));
    const benchmark_module = b.createModule(.{
        .root_source_file = b.path("bench/kernel.zig"),
        .target = target,
        .optimize = optimize,
    });
    benchmark_module.addImport("fitset", module);
    const benchmark = b.addExecutable(.{ .name = "fitset-benchmark", .root_module = benchmark_module });
    b.step("benchmark", "Run native solver timings and separate phase profiles (JSONL on stderr)")
        .dependOn(&b.addRunArtifact(benchmark).step);

    const enumeration_step = b.step("benchmark-enumeration", "Compare restart and resumable enumeration (-Dprofile=wfc-count)");
    if (settings.profile == .@"wfc-count") {
        const enumeration_module = b.createModule(.{
            .root_source_file = b.path("bench/enumeration.zig"),
            .target = target,
            .optimize = optimize,
        });
        enumeration_module.addImport("fitset", module);
        const enumeration = b.addExecutable(.{ .name = "fitset-benchmark-enumeration", .root_module = enumeration_module });
        const run = b.addRunArtifact(enumeration);
        run.has_side_effects = true;
        enumeration_step.dependOn(&run.step);
    } else {
        enumeration_step.dependOn(&b.addFail("benchmark-enumeration requires -Dprofile=wfc-count").step);
    }

    const library = native.add(b, target, settings, if (shared) .dynamic else .static, archive_tool);
    native.install(b, b.getInstallStep(), library, settings, "");
    const example_library = if (shared)
        native.add(b, target, settings, .static, archive_tool)
    else
        library;
    raylib.add(b, target, settings, example_library);
    const tests = b.addTest(.{ .root_module = module });
    const test_step = b.step("test", "Run native and build-tool tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const zip_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("build/tools/zip.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    }) });
    test_step.dependOn(&b.addRunArtifact(zip_tests).step);
    const wasm_step = web.add(b, settings, growth, strip);
    web.addExamples(b, wasm_step, settings, growth);

    const packages = b.step("packages", "Build native target packages (or select -Dpackage-target)");
    const selected = b.option([]const u8, "package-target", "One named package target; default all");
    var found = selected == null;
    var mobile_config = mobile.Config{};
    var android_arm_step: ?*std.Build.Step = null;
    var android_x64_step: ?*std.Build.Step = null;
    var ios_device_step: ?*std.Build.Step = null;
    var ios_simulator_step: ?*std.Build.Step = null;
    for (native.platforms) |platform| {
        const query = std.Target.Query.parse(.{ .arch_os_abi = platform.triple }) catch unreachable;
        const resolved = b.resolveTargetQuery(query);
        const artifact = native.add(b, resolved, settings, .static, archive_tool);
        const step = b.step(b.fmt("package-{s}", .{platform.name}), b.fmt("Build {s} package", .{platform.name}));
        const prefix = b.fmt("packages/{s}", .{platform.name});
        native.install(b, step, artifact, settings, prefix);
        if (platform.shared) {
            const dynamic = native.add(b, resolved, settings, .dynamic, archive_tool);
            native.install(b, step, dynamic, settings, b.fmt("{s}/shared", .{prefix}));
        }
        if (selected == null or std.mem.eql(u8, selected.?, platform.name)) {
            packages.dependOn(step);
            found = true;
        }
        if (std.mem.eql(u8, platform.name, "ios-device")) {
            mobile_config.ios_device = artifact.binary;
            ios_device_step = step;
        }
        if (std.mem.eql(u8, platform.name, "ios-simulator")) {
            mobile_config.ios_simulator = artifact.binary;
            ios_simulator_step = step;
        }
        if (std.mem.eql(u8, platform.name, "android-arm64")) {
            mobile_config.android_arm64 = artifact.binary;
            android_arm_step = step;
        }
        if (std.mem.eql(u8, platform.name, "android-x64")) {
            mobile_config.android_x64 = artifact.binary;
            android_x64_step = step;
        }
    }
    if (!found) std.debug.panic("unknown package-target: {s}", .{selected.?});
    const mobile_steps = mobile.add(b, mobile_config);
    android_arm_step.?.dependOn(mobile_steps.android_arm64_native);
    android_x64_step.?.dependOn(mobile_steps.android_x64_native);
    ios_device_step.?.dependOn(mobile_steps.ios_device_native);
    ios_simulator_step.?.dependOn(mobile_steps.ios_simulator_native);

    const release_tool = hostTool(b, "fitset-release", "build/tools/release.zig");
    const source = releaseRun(b, release_tool);
    b.step("package-source", "Create reproducible source ZIP and local checksums").dependOn(&source.step);
    const release = releaseRun(b, release_tool);
    release.step.dependOn(packages);
    release.step.dependOn(wasm_step);
    b.step("package-release", "Build selected native/Wasm artifacts and create local release files")
        .dependOn(&release.step);
}

fn hostTool(b: *std.Build, name: []const u8, path: []const u8) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
}

fn releaseRun(b: *std.Build, tool: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addRunArtifact(tool);
    run.addArgs(&.{ b.pathFromRoot("."), b.getInstallPath(.prefix, "release"), b.install_prefix });
    // The source inventory comes from Git, including current untracked/nonignored files.
    run.has_side_effects = true;
    return run;
}
