#!/usr/bin/env python3
"""Reproducible host correctness matrix. Platform execution is a separate gate."""

import argparse
import hashlib
import json
import os
import pathlib
import platform
import subprocess
import sys
import time

root = pathlib.Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument(
    "--modes",
    nargs="+",
    default=["Debug", "ReleaseSafe", "ReleaseSmall", "ReleaseFast"],
)
parser.add_argument("--profiles", nargs="+", default=["core", "wfc-small", "wfc-count"])
args = parser.parse_args()
zig = os.environ.get("FITSET_ZIG") or str(root / "scripts/zig")
records = []
vector_hash = None
try:
    for profile in args.profiles:
        for mode in args.modes:
            prefix = root / "zig-out/qualification" / profile / mode
            flags = ["-Dprofile=" + profile] + (
                []
                if mode == "Debug"
                else ["--release=" + mode.removeprefix("Release").lower()]
            )
            env = os.environ.copy()
            suffix = (
                "bin/fitset.dll"
                if sys.platform == "win32"
                else "lib/libfitset." + ("dylib" if sys.platform == "darwin" else "so")
            )
            env["FITSET_LIBRARY"] = str(prefix / suffix)
            env["FITSET_WASM"] = str(prefix / "bin/fitset.wasm")
            commands = [
                [zig, "build", "test", *flags],
                [zig, "build", *flags, "-Dshared=true", "--prefix", str(prefix)],
                [zig, "build", "wasm", *flags, "--prefix", str(prefix)],
            ]
            profile_tests = {
                "core": [],
                "wfc-small": ["wfc"],
                "wfc-count": ["counts"],
            }
            python_tests = [
                "boundaries",
                "semantic",
                "policies",
                "propagation",
                *profile_tests.get(profile, []),
                "vectors",
            ]
            commands += [
                [sys.executable, "tests/" + name + ".py"] for name in python_tests
            ]
            commands += [
                ["node", "tests/" + name + ".mjs"]
                for name in ["wasm-smoke", "web", "cross-wasm", "policies"]
            ]
            for command in commands:
                start = time.monotonic()
                process = subprocess.run(
                    command, cwd=root, env=env, text=True, capture_output=True
                )
                record = {
                    "profile": profile,
                    "mode": mode,
                    "command": command,
                    "passed": process.returncode == 0,
                    "seconds": round(time.monotonic() - start, 3),
                    "output": (process.stdout + process.stderr)[-8000:],
                }
                records.append(record)
                print(
                    profile,
                    mode,
                    "PASS" if record["passed"] else "FAIL",
                    " ".join(command[:3]),
                    flush=True,
                )
                if process.returncode:
                    print(record["output"])
                    process.check_returncode()
            assert (
                json.loads((prefix / "share/fitset/build.json").read_text())["mode"]
                == mode
            )
            if profile == "wfc-small" and mode != "Debug":
                assert (
                    prefix / "bin/fitset.wasm"
                ).stat().st_size <= 256 * 1024, "Wasm footprint target exceeded"
            digest = hashlib.sha256(
                (root / "zig-out/vectors.json").read_bytes()
            ).hexdigest()
            if vector_hash is None:
                vector_hash = digest
            assert digest == vector_hash, "cross-profile/mode native vectors changed"
finally:
    evidence = root / "docs/evidence"
    evidence.mkdir(exist_ok=True)
    report = {
        "platform": platform.platform(),
        "zig": "0.16.0",
        "cpu": "baseline",
        "vectors_sha256": vector_hash,
        "source_sha256": {
            str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for base in ["src", "include", "bindings", "tests"]
            for p in sorted((root / base).rglob("*"))
            if p.is_file()
            and not any(x in p.parts for x in ["__pycache__", ".zig-cache", "zig-out"])
        },
        "records": records,
    }
    # Keep one record per line so large qualification reports remain diffable.
    records = report.pop("records")
    (evidence / "qualification.json").write_text(
        json.dumps(report, indent=2)[:-2]
        + ',\n  "records": [\n'
        + ",\n".join("    " + json.dumps(r) for r in records)
        + "\n  ]\n}\n"
    )
