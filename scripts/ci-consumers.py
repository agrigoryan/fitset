"""Normal C/C++ compiler consumers of installed static and shared artifacts."""

import os
import pathlib
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[1]
zig = os.environ.get("FITSET_ZIG", str(root / "scripts/zig"))
for shared in [False, True]:
    out = root / "zig-out/ci-consumers" / ("shared" if shared else "static")
    subprocess.run(
        [
            zig,
            "build",
            "--release=safe",
            "-Dprofile=wfc-count",
            "-Dshared=" + str(shared).lower(),
            "--prefix",
            str(out),
        ],
        cwd=root,
        check=True,
    )
    windows = sys.platform == "win32"
    build = out / "consumer"
    subprocess.run(
        [
            "cmake",
            "-S",
            "tests/cmake",
            "-B",
            str(build),
            "-DCMAKE_PREFIX_PATH=" + str(out),
        ],
        cwd=root,
        check=True,
    )
    subprocess.run(["cmake", "--build", str(build), "--config", "Debug"], check=True)
    env = os.environ.copy()
    if windows:
        # The shared consumer must find the just-built DLL, not a system install.
        env["PATH"] = str(out / "bin") + os.pathsep + env["PATH"]
    subprocess.run(
        ["ctest", "--test-dir", str(build), "-C", "Debug", "--output-on-failure"],
        env=env,
        check=True,
    )
