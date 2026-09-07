#!/usr/bin/env python3
"""Build native artifacts and verify platform link recipes; no publishing."""

import json
import pathlib
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[1]
out = root / "zig-out/packages"
out.mkdir(parents=True, exist_ok=True)
zig = str(root / "scripts/zig")
results = []
targets = {
    "macos-arm64": "aarch64-macos.13.0",
    "macos-x64": "x86_64-macos.13.0",
    "linux-arm64": "aarch64-linux-gnu.2.36",
    "linux-x64": "x86_64-linux-gnu.2.36",
    "windows-x64": "x86_64-windows-msvc",
    "ios-device": "aarch64-ios.15.0",
    "ios-simulator": "aarch64-ios.15.0-simulator",
    "android-arm64": "aarch64-linux-android",
    "android-x64": "x86_64-linux-android",
}


def run(label, args):
    """Record failures and continue so the report covers every selected target."""
    process = subprocess.run(args, cwd=root, capture_output=True, text=True)
    results.append(
        {
            "check": label,
            "command": args,
            "passed": process.returncode == 0,
            "output": (process.stdout + process.stderr)[-3000:],
        }
    )
    print(label, "PASS" if process.returncode == 0 else "FAIL", flush=True)
    return process.returncode == 0


for name, target in targets.items():
    if len(sys.argv) > 1 and name not in sys.argv[1:]:
        continue
    prefix = out / name
    run(
        name + "-static",
        [
            zig,
            "build",
            "--release=safe",
            "-Dprofile=wfc-count",
            "-Dtarget=" + target,
            "--prefix",
            str(prefix),
        ],
    )
    if name.startswith(("macos", "linux", "windows")):
        run(
            name + "-shared",
            [
                zig,
                "build",
                "--release=safe",
                "-Dprofile=wfc-count",
                "-Dshared=true",
                "-Dtarget=" + target,
                "--prefix",
                str(prefix / "shared"),
            ],
        )
    if name.startswith("ios"):
        sdk = "iphoneos" if name == "ios-device" else "iphonesimulator"
        sdkpath = subprocess.check_output(
            ["xcrun", "--sdk", sdk, "--show-sdk-path"], text=True
        ).strip()
        clang_target = "arm64-apple-ios15.0" + (
            "" if name == "ios-device" else "-simulator"
        )
        run(
            name + "-consumer",
            [
                "xcrun",
                "--sdk",
                sdk,
                "clang",
                "-target",
                clang_target,
                "-isysroot",
                sdkpath,
                "-Iinclude",
                "tests/model.c",
                str(prefix / "lib/libfitset.a"),
                "-o",
                str(prefix / "consumer"),
            ],
        )
    if name.startswith("android"):
        ndk = sorted((pathlib.Path.home() / "Library/Android/sdk/ndk").glob("*"))[-1]
        compiler = (
            "aarch64-linux-android26-clang"
            if name == "android-arm64"
            else "x86_64-linux-android26-clang"
        )
        cc = str(ndk / "toolchains/llvm/prebuilt/darwin-x86_64/bin" / compiler)
        run(
            name + "-consumer",
            [
                cc,
                "-Iinclude",
                "tests/model.c",
                str(prefix / "lib/libfitset.a"),
                "-Wl,-z,max-page-size=16384",
                "-o",
                str(prefix / "consumer"),
            ],
        )
        run(
            name + "-shared",
            [
                cc,
                "-shared",
                "-Wl,--whole-archive",
                str(prefix / "lib/libfitset.a"),
                "-Wl,--no-whole-archive",
                "-Wl,-z,max-page-size=16384",
                "-o",
                str(prefix / "lib/libfitset.so"),
            ],
        )
    # CMake imported target; binary consumers never invoke Zig.
    cmake = prefix / "lib/cmake/Fitset"
    cmake.mkdir(parents=True, exist_ok=True)
    archive = "fitset.lib" if name.startswith("windows") else "libfitset.a"
    (cmake / "FitsetConfig.cmake").write_text(
        'get_filename_component(_fitset_root "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)\n'
        "add_library(fitset::fitset STATIC IMPORTED)\n"
        "set_target_properties(fitset::fitset PROPERTIES\n"
        f'    IMPORTED_LOCATION "${{_fitset_root}}/lib/{archive}"\n'
        '    INTERFACE_INCLUDE_DIRECTORIES "${_fitset_root}/include")\n'
    )
evidence = root / "docs/evidence/native-packages.json"
if len(sys.argv) > 1 and evidence.exists():
    replaced = {r["check"] for r in results}
    results = [
        r for r in json.loads(evidence.read_text()) if r["check"] not in replaced
    ] + results
evidence.write_text(json.dumps(results, indent=2) + "\n")
sys.exit(not all(r["passed"] for r in results))
