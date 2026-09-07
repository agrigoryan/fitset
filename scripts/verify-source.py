"""Build/test the extracted source package, then link with the host C compiler."""

import os
import pathlib
import subprocess
import tempfile
import zipfile

root = pathlib.Path(__file__).resolve().parents[1]
zig = pathlib.Path(
    os.environ.get(
        "FITSET_ZIG",
        subprocess.check_output(
            ["python3", "scripts/bootstrap-zig.py"], cwd=root, text=True
        ).strip(),
    )
)
with tempfile.TemporaryDirectory(prefix="fitset-consumer-") as tmp:
    with zipfile.ZipFile(root / "zig-out/release/fitset-0.1.0-source.zip") as archive:
        archive.extractall(tmp)
    source = pathlib.Path(tmp) / "fitset"
    for args in [
        ["build", "test", "--release=safe", "-Dprofile=wfc-count"],
        ["build", "--release=safe", "-Dprofile=wfc-count"],
    ]:
        subprocess.run([str(zig), *args], cwd=source, check=True)
    subprocess.run(
        [
            "clang",
            "-std=c17",
            "-Iinclude",
            "tests/model.c",
            "zig-out/lib/libfitset.a",
            "-o",
            "zig-out/consumer",
        ],
        cwd=source,
        check=True,
    )
    subprocess.run([str(source / "zig-out/consumer")], cwd=source, check=True)
print("Extracted source: unit tests, install and normal C17 consumer PASS")
