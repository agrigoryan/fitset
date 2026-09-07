const std = @import("std");

pub fn build(b: *std.Build) void {
    const dependency = b.dependency("fitset", .{
        .target = b.standardTargetOptions(.{}),
        .optimize = .ReleaseSafe,
    });
    const module = b.createModule(.{
        .root_source_file = b.path("main.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseSafe,
    });
    module.addImport("fitset", dependency.module("fitset"));

    const executable = b.addExecutable(.{ .name = "zig-consumer", .root_module = module });
    b.installArtifact(executable);
    b.step("run", "Run source consumer").dependOn(&b.addRunArtifact(executable).step);
}
