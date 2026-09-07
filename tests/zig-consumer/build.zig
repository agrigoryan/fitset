const std = @import("std");
pub fn build(b: *std.Build) void {
    const dep = b.dependency("fitset", .{ .target = b.standardTargetOptions(.{}), .optimize = .ReleaseSafe });
    const module = b.createModule(.{ .root_source_file = b.path("main.zig"), .target = b.graph.host, .optimize = .ReleaseSafe });
    module.addImport("fitset", dep.module("fitset"));
    const exe = b.addExecutable(.{ .name = "zig-consumer", .root_module = module });
    b.installArtifact(exe);
    b.step("run", "Run source consumer").dependOn(&b.addRunArtifact(exe).step);
}
