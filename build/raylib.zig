//! Optional C17 desktop consumer. Headless model tests do not require raylib.

const std = @import("std");
const native = @import("native.zig");

pub fn add(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    settings: native.Settings,
    fitset: native.Artifact,
) void {
    const tests = cExecutable(b, target, settings.optimize, fitset.binary, "fitset-spectrum-test", &.{
        "test.c", "puzzle.c",
    });
    b.step("test-raylib", "Run the native example's headless CSP tests (no raylib dependency)")
        .dependOn(&b.addRunArtifact(tests).step);

    const build_step = b.step("raylib-example", "Build the optional native Spectrum application");
    const run_step = b.step("run-raylib", "Run the optional native Spectrum application");
    const enabled = b.option(bool, "raylib-example", "Fetch raylib and enable its native C17 example") orelse false;
    if (!enabled) {
        const disabled = b.addFail("enable this example with -Draylib-example=true");
        build_step.dependOn(&disabled.step);
        run_step.dependOn(&disabled.step);
        return;
    }
    if (!desktopTarget(target.result)) {
        const unsupported = b.addFail("the raylib example supports desktop macOS, Linux and Windows targets");
        build_step.dependOn(&unsupported.step);
        run_step.dependOn(&unsupported.step);
        return;
    }

    // The release's build script carries GLFW and the platform link dependencies.
    // Avoid audio, 3D model loaders and raygui in this small 2D application.
    const dependency = b.lazyDependency("raylib", .{
        .target = target,
        .optimize = settings.optimize,
        .linkage = .static,
        .raudio = false,
        .rmodels = false,
        .raygui = false,
    }) orelse return;
    const application = cExecutable(b, target, settings.optimize, fitset.binary, "fitset-spectrum", &.{
        "main.c", "puzzle.c", "view.c",
    });
    application.root_module.linkLibrary(dependency.artifact("raylib"));
    const install = b.addInstallArtifact(application, .{});
    build_step.dependOn(&install.step);
    const run = b.addRunArtifact(application);
    if (b.args) |args| run.addArgs(args);
    run_step.dependOn(&run.step);
}

fn cExecutable(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    fitset: std.Build.LazyPath,
    name: []const u8,
    sources: []const []const u8,
) *std.Build.Step.Compile {
    const module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addIncludePath(b.path("include"));
    module.addIncludePath(b.path("examples/raylib-spectrum"));
    if (target.result.os.tag == .linux) module.linkSystemLibrary("m", .{});
    module.addCSourceFiles(.{
        .root = b.path("examples/raylib-spectrum"),
        .files = sources,
        .flags = &.{ "-std=c17", "-Wall", "-Wextra", "-Wpedantic" },
    });
    // Use the normalized static archive, including on Apple and with -Dshared=true.
    module.addObjectFile(fitset);
    return b.addExecutable(.{ .name = name, .root_module = module });
}

fn desktopTarget(target: std.Target) bool {
    return switch (target.os.tag) {
        .macos, .windows => true,
        .linux => !target.abi.isAndroid(),
        else => false,
    };
}
