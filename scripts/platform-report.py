"""Capture local tool versions and foreign artifact dependencies, read-only."""

import json
import pathlib
import platform
import subprocess

root = pathlib.Path(__file__).resolve().parents[1]
ndk = (
    pathlib.Path.home()
    / "Library/Android/sdk/ndk/27.1.12297006/toolchains/llvm/prebuilt/darwin-x86_64/bin"
)
commands = [
    ["sw_vers"],
    ["xcrun", "clang", "--version"],
    ["xcrun", "swiftc", "--version"],
    ["xcodebuild", "-version"],
    ["xcrun", "--sdk", "iphoneos", "--show-sdk-version"],
    ["go", "version"],
    ["java", "-version"],
    ["node", "--version"],
    ["python3", "--version"],
    ["cmake", "--version"],
    ["adb", "version"],
    [
        str(ndk / "llvm-readobj"),
        "--coff-imports",
        "--coff-exports",
        "zig-out/packages/windows-x64/shared/bin/fitset.dll",
    ],
    [
        str(ndk / "llvm-readelf"),
        "-d",
        "zig-out/packages/linux-x64/shared/lib/libfitset.so",
    ],
    [
        str(ndk / "llvm-readelf"),
        "-d",
        "zig-out/packages/android-arm64/lib/libfitset.so",
    ],
]
records = []
for command in commands:
    process = subprocess.run(command, cwd=root, text=True, capture_output=True)
    records.append(
        {
            "command": command,
            "passed": process.returncode == 0,
            "output": process.stdout + process.stderr,
        }
    )
assert all(r["passed"] for r in records)
(root / "docs/evidence/toolchains.json").write_text(
    json.dumps(
        {
            "host": platform.platform(),
            "zig": "0.16.0",
            "backend": "Zig target/mode default; no backend or LTO override; native compiler_rt bundled",
            "android_ndk": "27.1.12297006",
            "android_api": 26,
            "android_build_tools": "36.0.0",
            "records": records,
        },
        indent=2,
    )
    + "\n"
)
