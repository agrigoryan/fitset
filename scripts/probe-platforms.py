#!/usr/bin/env python3
"""Compile/link probes; never label a cross-built target executed."""

import json
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parents[1]
out = root / "zig-out/probes"
out.mkdir(parents=True, exist_ok=True)
zig = str(root / "scripts/zig")
results = []


def run(label, args):
    """Collect compiler/linker evidence without claiming target execution."""
    process = subprocess.run(args, cwd=root, capture_output=True, text=True)
    results.append(
        dict(
            check=label,
            command=args,
            passed=process.returncode == 0,
            output=(process.stdout + process.stderr)[-4000:],
        )
    )
    print(label, "PASS" if process.returncode == 0 else "FAIL")
    return process.returncode == 0


main = out / "main.c"
main.write_text("""extern unsigned fitset_probe(void);

int main(void) {
    return fitset_probe() != 1;
}
""")
for name, target, sdk, clang_target in [
    ("ios-device", "aarch64-ios", "iphoneos", "arm64-apple-ios15.0"),
    (
        "ios-simulator",
        "aarch64-ios-simulator",
        "iphonesimulator",
        "arm64-apple-ios15.0-simulator",
    ),
]:
    obj = out / (name + ".o")
    if run(
        name + "-object",
        [
            zig,
            "build-obj",
            "tests/probe.zig",
            "-target",
            target,
            "-O",
            "ReleaseSafe",
            "-femit-bin=" + str(obj),
        ],
    ):
        sdkpath = subprocess.check_output(
            ["xcrun", "--sdk", sdk, "--show-sdk-path"], text=True
        ).strip()
        run(
            name + "-link",
            [
                "xcrun",
                "--sdk",
                sdk,
                "clang",
                "-target",
                clang_target,
                "-isysroot",
                sdkpath,
                str(main),
                str(obj),
                "-o",
                str(out / name),
            ],
        )
ndks = sorted((pathlib.Path.home() / "Library/Android/sdk/ndk").glob("*"))
if ndks:
    clang = (
        ndks[-1]
        / "toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android26-clang"
    )
    obj = out / "android.o"
    if run(
        "android-object",
        [
            zig,
            "build-obj",
            "tests/probe.zig",
            "-target",
            "aarch64-linux-android",
            "-O",
            "ReleaseSafe",
            "-fPIC",
            "-femit-bin=" + str(obj),
        ],
    ):
        run(
            "android-link",
            [
                str(clang),
                str(main),
                str(obj),
                "-Wl,-z,max-page-size=16384",
                "-o",
                str(out / "android"),
            ],
        )
else:
    results.append(dict(check="android-ndk", passed=False, output="SDK unavailable"))
(root / "docs/evidence/platform-probes.json").write_text(
    json.dumps(results, indent=2) + "\n"
)
raise SystemExit(not all(x["passed"] for x in results))
