//! Browser artifacts and static example installation.

const std = @import("std");
const native = @import("native.zig");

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
