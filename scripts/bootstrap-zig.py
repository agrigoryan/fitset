#!/usr/bin/env python3
"""Install the exact checksum-pinned compiler locally; no system upgrade."""

import hashlib
import json
import pathlib
import platform
import subprocess
import tarfile
import tempfile
import zipfile

root = pathlib.Path(__file__).resolve().parents[1]
manifest = json.loads((root / "toolchain.json").read_text())
arch = {
    "arm64": "aarch64",
    "aarch64": "aarch64",
    "AMD64": "x86_64",
    "x86_64": "x86_64",
}[platform.machine()]
osname = {"Darwin": "macos", "Linux": "linux", "Windows": "windows"}[platform.system()]
key = arch + "-" + osname
spec = manifest["distributions"][key]
tools = root / ".tools"
tools.mkdir(exist_ok=True)
exe = (
    tools
    / ("zig-" + key + "-" + manifest["version"])
    / ("zig.exe" if osname == "windows" else "zig")
)
if not exe.exists():
    with tempfile.TemporaryDirectory(prefix="fitset-zig-") as tmp:
        archive = pathlib.Path(tmp) / "archive"
        subprocess.run(
            [
                "curl",
                "--fail",
                "--location",
                "--silent",
                "--show-error",
                "--output",
                str(archive),
                spec["tarball"],
            ],
            check=True,
        )
        assert (
            hashlib.sha256(archive.read_bytes()).hexdigest() == spec["shasum"]
        ), "compiler checksum mismatch"
        if spec["tarball"].endswith(".zip"):
            with zipfile.ZipFile(archive) as distribution:
                for name in distribution.namelist():
                    assert (tools / name).resolve().is_relative_to(tools.resolve())
                distribution.extractall(tools)
        else:
            with tarfile.open(archive) as distribution:
                distribution.extractall(tools, filter="data")
assert (
    subprocess.check_output([str(exe), "version"], text=True).strip()
    == manifest["version"]
)
print(exe)
