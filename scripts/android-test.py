"""Install an already-built smoke APK and verify its fixture on an Android device.

Build first: zig build build-android --release=safe -Dprofile=wfc-count
Requires an already-running device; never builds or launches an emulator.
"""

import argparse
import json
import os
import pathlib
import platform
import subprocess
import time


def latest_directory(parent):
    candidates = [
        path
        for path in parent.iterdir()
        if path.is_dir() and all(part.isdecimal() for part in path.name.split("."))
    ]
    return max(candidates, key=lambda path: tuple(map(int, path.name.split("."))))


def run(*args):
    process = subprocess.run(
        [str(argument) for argument in args], capture_output=True, text=True
    )
    if process.returncode:
        print(process.stdout, process.stderr)
        process.check_returncode()
    return process.stdout


def main():
    root = pathlib.Path(__file__).resolve().parents[1]
    default_sdk = pathlib.Path.home() / (
        "Library/Android/sdk" if platform.system() == "Darwin" else "Android/Sdk"
    )
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--serial", default=os.environ.get("FITSET_ANDROID_SERIAL", "emulator-5554")
    )
    parser.add_argument(
        "--sdk",
        type=pathlib.Path,
        default=os.environ.get(
            "ANDROID_SDK_ROOT", os.environ.get("ANDROID_HOME", default_sdk)
        ),
    )
    parser.add_argument(
        "--ndk", type=pathlib.Path, default=os.environ.get("ANDROID_NDK_HOME")
    )
    parser.add_argument("--build-tools", help="Android build-tools version")
    parser.add_argument("--output", type=pathlib.Path, default=root / "zig-out/android-app")
    args = parser.parse_args()
    apk = args.output / "FitsetSmoke.apk"
    if not apk.is_file():
        parser.error("APK missing; run zig build build-android first")
    tools = (
        args.sdk / "build-tools" / args.build_tools
        if args.build_tools
        else latest_directory(args.sdk / "build-tools")
    )
    ndk = args.ndk or latest_directory(args.sdk / "ndk")
    host = "darwin-x86_64" if platform.system() == "Darwin" else "linux-x86_64"
    readelf = ndk / "toolchains/llvm/prebuilt" / host / "bin/llvm-readelf"
    adb = args.sdk / "platform-tools/adb"

    run(tools / "zipalign", "-c", "-P", "16", "4", apk)
    headers = run(readelf, "-lW", args.output / "libfitset_jni.so")
    loads = [line for line in headers.splitlines() if line.strip().startswith("LOAD")]
    if not loads or any(int(line.split()[-1], 16) < 16384 for line in loads):
        raise RuntimeError("JNI library LOAD segments are not 16 KiB aligned")

    device = [adb, "-s", args.serial]
    run(*device, "install", "--no-incremental", "-r", apk)
    run(*device, "shell", "am", "force-stop", "com.fitset.smoke")
    run(*device, "logcat", "-c")
    run(*device, "shell", "am", "start", "-n", "com.fitset.smoke/.SmokeActivity")
    deadline = time.monotonic() + 30
    while True:
        log = run(*device, "logcat", "-d", "-s", "FitsetSmoke:I", "*:S")
        if "PASS native model and WFC" in log:
            break
        if "FAIL" in log or time.monotonic() > deadline:
            raise RuntimeError("Android Activity did not report PASS: " + log)
        time.sleep(0.5)

    result = {
        "executed": True,
        "serial": args.serial,
        "runtime": run(*device, "shell", "getprop", "ro.build.version.release").strip(),
        "log": log,
        "apk_16k_alignment": True,
        "elf_loads": loads,
        "device_page_size": run(*device, "shell", "getconf", "PAGESIZE").strip(),
    }
    (root / "docs/evidence/android-app.json").write_text(
        json.dumps(result, indent=2) + "\n"
    )
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
