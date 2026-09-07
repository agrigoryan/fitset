//! Browser artifacts and static example installation.

const std = @import("std");
const native = @import("native.zig");
const builtin = @import("builtin");

pub fn add(
    b: *std.Build,
    settings: native.Settings,
    growth: bool,
    strip: bool,
) *std.Build.Step {
    const module = b.createModule(.{
        .root_source_file = b.path("src/wasm.zig"),
        .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }),
        .optimize = settings.optimize,
        .strip = strip,
    });
    module.addOptions("config", native.options(b, settings, growth));
    const wasm = b.addExecutable(.{
        .name = if (growth) "fitset-growth" else "fitset",
        .root_module = module,
    });
    wasm.entry = .disabled;
    wasm.rdynamic = true;
    wasm.stack_size = 1024 * 1024;
    wasm.initial_memory = 16 * 1024 * 1024;
    wasm.max_memory = (if (growth) @as(u64, 64) else 16) * 1024 * 1024;
    const step = b.step("wasm", "Build browser WebAssembly and bindings");
    step.dependOn(&b.addInstallArtifact(wasm, .{}).step);
    for ([_][]const u8{ "fitset.mjs", "fitset.d.ts", "worker.mjs" }) |name| {
        step.dependOn(&b.addInstallFile(
            b.path(b.fmt("bindings/web/{s}", .{name})),
            b.fmt("bin/{s}", .{name}),
        ).step);
    }
    return step;
}

/// Browser examples remain optional: ordinary library builds never invoke npm.
pub fn addExamples(b: *std.Build, wasm: *std.Build.Step, settings: native.Settings, growth: bool) void {
    const examples = b.step("examples", "Build Wasm and the visual browser examples");
    const checks = b.step("test-examples", "Check example models against the real Wasm solver");
    const valid = settings.profile != .core and settings.advanced_propagation and !growth;
    if (!valid) {
        const reject = b.addFail("examples require a WFC profile and -Dadvanced-propagation=true");
        const step = if (growth) &b.addFail("examples require -Dwasm-growth=false").step else &reject.step;
        examples.dependOn(step);
        checks.dependOn(step);
    } else {
        examples.dependOn(wasm);
        for ([_][]const u8{
            "examples/check-wfc.mjs",
            "examples/graph-react/tools/check-models.mjs",
            "examples/sudoku-svelte/scripts/test-model.mjs",
        }) |path| {
            const check = b.addSystemCommand(&.{ "node", path });
            check.setCwd(b.path("."));
            check.setEnvironmentVariable("FITSET_WASM", b.getInstallPath(.bin, "fitset.wasm"));
            check.step.dependOn(wasm);
            checks.dependOn(&check.step);
        }
    }
    const frameworks = b.option(bool, "framework-examples", "Build React and Svelte examples with npm") orelse true;
    if (frameworks and valid) {
        for ([_][]const u8{ "graph-react", "sudoku-svelte" }) |name| {
            const npm: []const []const u8 = if (builtin.os.tag == .windows) &.{ "cmd.exe", "/d", "/c", "npm" } else &.{"npm"};
            const install = b.addSystemCommand(npm);
            install.addArgs(&.{ "ci", "--ignore-scripts" });
            install.setCwd(b.path(b.fmt("examples/{s}", .{name})));
            const build = b.addSystemCommand(npm);
            build.addArgs(&.{ "run", "build" });
            build.setCwd(b.path(b.fmt("examples/{s}", .{name})));
            build.setEnvironmentVariable("FITSET_WASM", b.getInstallPath(.bin, "fitset.wasm"));
            build.step.dependOn(&install.step);
            build.step.dependOn(wasm);
            examples.dependOn(&build.step);
        }
    }
    const server = b.addSystemCommand(&.{ "node", "examples/serve.mjs" });
    server.setCwd(b.path("."));
    server.setEnvironmentVariable("FITSET_WASM_DIR", b.getInstallPath(.bin, ""));
    server.step.dependOn(examples);
    if (b.args) |args| server.addArgs(args);
    b.step("serve-examples", "Build examples and serve the gallery on localhost:8080")
        .dependOn(&server.step);
}
