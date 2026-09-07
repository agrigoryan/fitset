#!/usr/bin/env python3
"""Repack Zig archives using Apple's archiver; preserve 8-byte Mach-O alignment."""

import pathlib
import subprocess
import sys
import tempfile


def repack(source, output):
    with tempfile.TemporaryDirectory(prefix="fitset-archive-") as temporary:
        subprocess.run(["/usr/bin/ar", "-x", str(source)], cwd=temporary, check=True)
        objects = sorted(str(path) for path in pathlib.Path(temporary).glob("*.o"))
        # Zig's archive members can lack read permissions after extraction.
        for name in objects:
            pathlib.Path(name).chmod(0o600)
        if not objects:
            raise RuntimeError("archive contains no objects")
        subprocess.run(
            ["/usr/bin/libtool", "-static", "-o", str(output), *objects], check=True
        )


if __name__ == "__main__":
    repack(pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve())
