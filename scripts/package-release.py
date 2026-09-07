#!/usr/bin/env python3
"""Prepare local review artifacts/checksums. Never tag, push or publish."""

import hashlib
import json
import pathlib
import subprocess
import zipfile

root = pathlib.Path(__file__).resolve().parents[1]
out = root / "zig-out/release"
out.mkdir(parents=True, exist_ok=True)
# Honor ignore rules, include newly authored files before a milestone commit.
paths = (
    subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        cwd=root,
    )
    .decode()
    .split("\0")
)
archive = out / "fitset-0.1.0-source.zip"
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as source_zip:
    for name in sorted(set(paths)):
        path = root / name
        if not name or not path.is_file():
            continue
        # Fixed timestamps and permission bits make repeated packages reproducible.
        info = zipfile.ZipInfo("fitset/" + name, date_time=(2026, 9, 6, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = (
            0o100755 if path.stat().st_mode & 0o111 else 0o100644
        ) << 16
        source_zip.writestr(info, path.read_bytes())
files = [archive]
for folder in ["zig-out/packages", "zig-out/qualification"]:
    for path in sorted((root / folder).rglob("*")):
        if (
            path.is_file()
            and not any("previous-" in part for part in path.parts)
            and path.suffix
            in [
                ".a",
                ".so",
                ".dylib",
                ".dll",
                ".lib",
                ".h",
                ".wasm",
                ".mjs",
                ".ts",
                ".cmake",
                ".modulemap",
                ".plist",
            ]
        ):
            files.append(path)
manifest = {
    str(path.relative_to(root)): {
        "bytes": path.stat().st_size,
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }
    for path in files
}
(out / "checksums.json").write_text(json.dumps(manifest, indent=2) + "\n")
print(
    f"{archive}: {len(paths)-1} source entries; {len(manifest)} local artifacts checksummed; no publication"
)
