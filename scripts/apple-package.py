"""Package device/simulator slices and run the Swift consumer in a booted simulator."""

import json
import pathlib
import subprocess
import time

root = pathlib.Path(__file__).resolve().parents[1]
packages = root / "zig-out/packages"
framework = packages / "Fitset.xcframework"
if framework.exists():
    framework.rename(
        packages / ("Fitset.previous-" + str(time.time_ns()) + ".xcframework")
    )
if not framework.exists():
    subprocess.run(
        [
            "xcodebuild",
            "-create-xcframework",
            "-library",
            str(packages / "ios-device/lib/libfitset.a"),
            "-headers",
            str(root / "include"),
            "-library",
            str(packages / "ios-simulator/lib/libfitset.a"),
            "-headers",
            str(root / "include"),
            "-output",
            str(framework),
        ],
        check=True,
    )
sdk = subprocess.check_output(
    ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True
).strip()
obj = packages / "ios-simulator/fixture.o"
exe = packages / "ios-simulator/swift-consumer"
subprocess.run(
    [
        "xcrun",
        "clang",
        "-target",
        "arm64-apple-ios15.0-simulator",
        "-isysroot",
        sdk,
        "-Iinclude",
        "-Dmain=fitset_fixture",
        "-c",
        "tests/model.c",
        "-o",
        str(obj),
    ],
    cwd=root,
    check=True,
)
subprocess.run(
    [
        "xcrun",
        "swiftc",
        "-target",
        "arm64-apple-ios15.0-simulator",
        "-sdk",
        sdk,
        "-I",
        str(framework / "ios-arm64-simulator/Headers"),
        "examples/consumer.swift",
        str(obj),
        str(framework / "ios-arm64-simulator/libfitset.a"),
        "-o",
        str(exe),
    ],
    cwd=root,
    check=True,
)
udid = (root / "zig-out/simulator-id").read_text()
process = subprocess.run(
    ["xcrun", "simctl", "spawn", udid, str(exe)], capture_output=True, text=True
)
result = {
    "executed": process.returncode == 0,
    "runtime": "iOS 26.4 simulator",
    "consumer": "Swift importing XCFramework headers and executing C lifecycle fixture",
    "output": process.stdout + process.stderr,
}
(root / "docs/evidence/ios-simulator.json").write_text(
    json.dumps(result, indent=2) + "\n"
)
print(result)
assert process.returncode == 0
