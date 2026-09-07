//! SDK packaging is opt-in; ordinary builds need neither Xcode nor Android tools.
const std = @import("std");
const builtin = @import("builtin");

pub const Config = struct {
    ios_device: ?std.Build.LazyPath = null,
    ios_simulator: ?std.Build.LazyPath = null,
    android_arm64: ?std.Build.LazyPath = null,
    android_x64: ?std.Build.LazyPath = null,
};

pub const Steps = struct {
    xcframework: *std.Build.Step,
    android: *std.Build.Step,
    ios_consumer: *std.Build.Step,
    ios_device_native: *std.Build.Step,
    ios_simulator_native: *std.Build.Step,
    android_native: *std.Build.Step,
    android_arm64_native: *std.Build.Step,
    android_x64_native: *std.Build.Step,
    android_arm64_shared: ?std.Build.LazyPath = null,
    android_x64_shared: ?std.Build.LazyPath = null,
};

pub fn add(b: *std.Build, config: Config) Steps {
    var steps: Steps = .{
        .xcframework = b.step("build-xcframework", "Package iOS device and simulator XCFramework"),
        .android = b.step("build-android", "Build the development JNI smoke APK without running a device"),
        .ios_consumer = b.step("build-ios-consumer", "Build the Swift simulator consumer without running it"),
        .ios_device_native = b.step("build-ios-device-consumer", "Link the iOS device C consumer"),
        .ios_simulator_native = b.step("build-ios-simulator-consumer", "Link the iOS simulator C consumer"),
        .android_native = b.step("build-android-native", "Link Android shared libraries and C consumers"),
        .android_arm64_native = b.step("build-android-arm64-native", "Link Android ARM64 shared library and C consumer"),
        .android_x64_native = b.step("build-android-x64-native", "Link Android x64 shared library and C consumer"),
    };
    if (config.ios_device) |device| {
        if (config.ios_simulator) |simulator| addApple(b, steps, device, simulator);
    }
    if (config.ios_device) |archive| addIosNative(b, steps.ios_device_native, archive, false);
    if (config.ios_simulator) |archive| addIosNative(b, steps.ios_simulator_native, archive, true);
    addAndroid(b, &steps, config);
    return steps;
}

fn addApple(b: *std.Build, steps: Steps, device: std.Build.LazyPath, simulator: std.Build.LazyPath) void {
    const framework = b.addSystemCommand(&.{ "xcodebuild", "-create-xcframework", "-library" });
    framework.addFileArg(device);
    framework.addArg("-headers");
    framework.addDirectoryArg(b.path("include"));
    framework.addArg("-library");
    framework.addFileArg(simulator);
    framework.addArg("-headers");
    framework.addDirectoryArg(b.path("include"));
    framework.addArg("-output");
    const output = framework.addOutputDirectoryArg("Fitset.xcframework");
    const install = b.addInstallDirectory(.{
        .source_dir = output,
        .install_dir = .prefix,
        .install_subdir = "packages/Fitset.xcframework",
    });
    steps.xcframework.dependOn(&install.step);

    // xcrun supplies SDKROOT for both Clang and Swift; no configure-time SDK query.
    const fixture = b.addSystemCommand(&.{
        "xcrun",                         "--sdk",                 "iphonesimulator", "clang", "-target",
        "arm64-apple-ios15.0-simulator", "-Dmain=fitset_fixture", "-I",
    });
    fixture.addDirectoryArg(b.path("include"));
    fixture.addArg("-c");
    fixture.addFileArg(b.path("tests/model.c"));
    fixture.addArg("-o");
    const object = fixture.addOutputFileArg("fixture.o");

    const swift = b.addSystemCommand(&.{
        "xcrun",                         "--sdk", "iphonesimulator", "swiftc", "-target",
        "arm64-apple-ios15.0-simulator", "-I",
    });
    swift.addDirectoryArg(output.path(b, "ios-arm64-simulator/Headers"));
    swift.addFileArg(b.path("examples/consumer.swift"));
    swift.addFileArg(object);
    swift.addFileArg(output.path(b, "ios-arm64-simulator/libfitset.a"));
    swift.addArg("-o");
    const consumer = swift.addOutputFileArg("swift-consumer");
    steps.ios_consumer.dependOn(&b.addInstallFile(consumer, "packages/ios-simulator/swift-consumer").step);
}

fn addIosNative(b: *std.Build, step: *std.Build.Step, archive: std.Build.LazyPath, simulator: bool) void {
    const command = b.addSystemCommand(&.{
        "xcrun",                                                                   "--sdk", if (simulator) "iphonesimulator" else "iphoneos", "clang", "-target",
        if (simulator) "arm64-apple-ios15.0-simulator" else "arm64-apple-ios15.0", "-I",
    });
    command.addDirectoryArg(b.path("include"));
    command.addFileArg(b.path("tests/model.c"));
    command.addFileArg(archive);
    command.addArg("-o");
    const executable = command.addOutputFileArg("consumer");
    const name = if (simulator) "ios-simulator" else "ios-device";
    step.dependOn(&b.addInstallFile(executable, b.fmt("packages/{s}/consumer", .{name})).step);
}

fn addAndroid(b: *std.Build, steps: *Steps, config: Config) void {
    const sdk = b.option([]const u8, "android-sdk", "Android SDK directory (or ANDROID_SDK_ROOT/ANDROID_HOME)") orelse
        b.graph.environ_map.get("ANDROID_SDK_ROOT") orelse
        b.graph.environ_map.get("ANDROID_HOME") orelse defaultSdk(b);
    const ndk = b.option([]const u8, "android-ndk", "Android NDK directory (or ANDROID_NDK_HOME)") orelse
        b.graph.environ_map.get("ANDROID_NDK_HOME") orelse
        newestDirectory(b, b.pathJoin(&.{ sdk, "ndk" }), "missing-ndk-use-Dandroid-ndk");
    const version = b.option([]const u8, "android-build-tools", "Android build-tools version") orelse
        newestDirectoryName(b, b.pathJoin(&.{ sdk, "build-tools" }), "36.0.0");
    const tools = b.pathJoin(&.{ sdk, "build-tools", version });
    const platform = b.option([]const u8, "android-platform", "Android compile SDK version") orelse "36";
    const android_jar = b.pathJoin(&.{ sdk, "platforms", b.fmt("android-{s}", .{platform}), "android.jar" });
    const host = switch (builtin.os.tag) {
        .macos => "darwin-x86_64",
        .windows => "windows-x86_64",
        else => "linux-x86_64",
    };
    const compiler_directory = b.pathJoin(&.{ ndk, "toolchains", "llvm", "prebuilt", host, "bin" });
    const cc = b.pathJoin(&.{ compiler_directory, "aarch64-linux-android26-clang" });
    if (config.android_arm64) |archive| {
        steps.android_arm64_shared = addAndroidNative(b, steps.android_arm64_native, cc, archive, "android-arm64");
        steps.android_native.dependOn(steps.android_arm64_native);
    }
    if (config.android_x64) |archive| {
        const x64_cc = b.pathJoin(&.{ compiler_directory, "x86_64-linux-android26-clang" });
        steps.android_x64_shared = addAndroidNative(b, steps.android_x64_native, x64_cc, archive, "android-x64");
        steps.android_native.dependOn(steps.android_x64_native);
    }
    const native = config.android_arm64 orelse return;
    const step = steps.android;
    const fixture = compileAndroid(b, cc, "tests/model.c", "fitset_fixture", "fixture.o");
    const wfc = compileAndroid(b, cc, "examples/checkerboard.c", "fitset_checkerboard", "wfc.o");
    const link = b.addSystemCommand(&.{ cc, "-shared" });
    link.addFileArg(b.path("examples/android/jni.c"));
    link.addFileArg(fixture);
    link.addFileArg(wfc);
    link.addFileArg(native);
    link.addArgs(&.{ "-Wl,-z,max-page-size=16384", "-o" });
    const library = link.addOutputFileArg("libfitset_jni.so");

    const javac = b.addSystemCommand(&.{ "javac", "-source", "8", "-target", "8", "-bootclasspath", android_jar, "-d" });
    const classes = javac.addOutputDirectoryArg("classes");
    javac.addFileArg(b.path("examples/android/SmokeActivity.java"));
    const jar = b.addSystemCommand(&.{ "jar", "--create", "--file" });
    const class_jar = jar.addOutputFileArg("classes.jar");
    jar.addArg("-C");
    jar.addDirectoryArg(classes);
    jar.addArg(".");
    const dex = b.addSystemCommand(&.{ b.pathJoin(&.{ tools, "d8" }), "--lib", android_jar, "--min-api", "26", "--output" });
    const dex_directory = dex.addOutputDirectoryArg("dex");
    dex.addFileArg(class_jar);

    const resources = b.addSystemCommand(&.{ b.pathJoin(&.{ tools, "aapt2" }), "link", "--manifest" });
    resources.addFileArg(b.path("examples/android/AndroidManifest.xml"));
    resources.addArgs(&.{ "-I", android_jar, "-o" });
    const base_apk = resources.addOutputFileArg("base.apk");
    const payload = b.addWriteFiles();
    _ = payload.addCopyFile(dex_directory.path(b, "classes.dex"), "classes.dex");
    _ = payload.addCopyFile(library, "lib/arm64-v8a/libfitset_jni.so");
    const helper = b.addExecutable(.{
        .name = "fitset-mobile-tool",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/mobile_tool.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
    const assemble = b.addRunArtifact(helper);
    assemble.addFileArg(base_apk);
    assemble.addDirectoryArg(payload.getDirectory());
    const unsigned = assemble.addOutputFileArg("unsigned.apk");
    const alignment = b.addSystemCommand(&.{ b.pathJoin(&.{ tools, "zipalign" }), "-f", "-P", "16", "4" });
    alignment.addFileArg(unsigned);
    const aligned = alignment.addOutputFileArg("aligned.apk");

    // Development-only identity, generated in the build cache. No release keys are read.
    const key = b.addSystemCommand(&.{ "keytool", "-genkeypair", "-keystore" });
    const keystore = key.addOutputFileArg("debug.keystore");
    key.addArgs(&.{
        "-storepass", "android",               "-keypass", "android", "-alias",    "fitset",
        "-dname",     "CN=Fitset Development", "-keyalg",  "RSA",     "-validity", "3650",
    });
    const sign = b.addSystemCommand(&.{ b.pathJoin(&.{ tools, "apksigner" }), "sign", "--ks" });
    sign.addFileArg(keystore);
    sign.addArgs(&.{ "--ks-pass", "pass:android", "--key-pass", "pass:android", "--out" });
    const apk = sign.addOutputFileArg("FitsetSmoke.apk");
    sign.addFileArg(aligned);
    const verify = b.addSystemCommand(&.{ b.pathJoin(&.{ tools, "zipalign" }), "-c", "-P", "16", "4" });
    verify.addFileArg(apk);
    step.dependOn(&verify.step);
    step.dependOn(&b.addInstallFile(apk, "android-app/FitsetSmoke.apk").step);
    step.dependOn(&b.addInstallFile(library, "android-app/libfitset_jni.so").step);
}

fn addAndroidNative(b: *std.Build, step: *std.Build.Step, cc: []const u8, archive: std.Build.LazyPath, name: []const u8) std.Build.LazyPath {
    const shared = b.addSystemCommand(&.{ cc, "-shared", "-Wl,--whole-archive" });
    shared.addFileArg(archive);
    shared.addArgs(&.{ "-Wl,--no-whole-archive", "-Wl,-z,max-page-size=16384", "-o" });
    const library = shared.addOutputFileArg("libfitset.so");
    step.dependOn(&b.addInstallFile(library, b.fmt("packages/{s}/lib/libfitset.so", .{name})).step);

    const consumer = b.addSystemCommand(&.{ cc, "-I" });
    consumer.addDirectoryArg(b.path("include"));
    consumer.addFileArg(b.path("tests/model.c"));
    consumer.addFileArg(archive);
    consumer.addArgs(&.{ "-Wl,-z,max-page-size=16384", "-o" });
    const executable = consumer.addOutputFileArg("consumer");
    step.dependOn(&b.addInstallFile(executable, b.fmt("packages/{s}/consumer", .{name})).step);
    return library;
}

fn compileAndroid(b: *std.Build, cc: []const u8, source: []const u8, entry: []const u8, name: []const u8) std.Build.LazyPath {
    const command = b.addSystemCommand(&.{ cc, "-fPIC", "-I" });
    command.addDirectoryArg(b.path("include"));
    command.addArg(b.fmt("-Dmain={s}", .{entry}));
    command.addArg("-c");
    command.addFileArg(b.path(source));
    command.addArg("-o");
    return command.addOutputFileArg(name);
}

fn defaultSdk(b: *std.Build) []const u8 {
    const home = b.graph.environ_map.get("HOME") orelse ".";
    return b.pathJoin(&.{ home, if (builtin.os.tag == .macos) "Library/Android/sdk" else "Android/Sdk" });
}

fn newestDirectory(b: *std.Build, parent: []const u8, fallback: []const u8) []const u8 {
    return b.pathJoin(&.{ parent, newestDirectoryName(b, parent, fallback) });
}

fn newestDirectoryName(b: *std.Build, parent: []const u8, fallback: []const u8) []const u8 {
    var directory = std.Io.Dir.cwd().openDir(b.graph.io, parent, .{ .iterate = true }) catch return fallback;
    defer directory.close(b.graph.io);
    var iterator = directory.iterate();
    var newest: ?[]const u8 = null;
    while (iterator.next(b.graph.io) catch null) |entry| {
        if (entry.kind != .directory) continue;
        const candidate = std.SemanticVersion.parse(entry.name) catch continue;
        if (newest) |previous| {
            const current = std.SemanticVersion.parse(previous) catch unreachable;
            if (candidate.order(current) != .gt) continue;
        }
        newest = b.dupe(entry.name);
    }
    return newest orelse fallback;
}
