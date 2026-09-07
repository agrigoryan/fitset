#!/usr/bin/env python3
"""Small reproducible policy comparison; synthetic fixtures are not application benchmarks."""

import ctypes as C
import hashlib
import json
import pathlib
import platform
import statistics
import subprocess
import sys
import time

root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "tests"))
from native_api import Host, Options, Q, U, check, lib  # noqa: E402


def fixtures():
    def grid(width, values):
        edges = []
        pairs = {(a, b) for a in range(values) for b in range(values) if a != b}
        for y in range(width):
            for x in range(width):
                cell = y * width + x
                if x + 1 < width:
                    edges.append((cell, cell + 1, pairs))
                if y + 1 < width:
                    edges.append((cell, cell + width, pairs))
        return (
            [values] * (width * width),
            [list(range(values))] * (width * width),
            edges,
        )

    yield "checkerboard-8x8", grid(8, 2)
    yield "dense-compatibility-5x5", grid(5, 65)
    pairs = {(v, v) for v in range(130)}
    yield "equality-chain-32", (
        [130] * 32,
        [list(range(130))] * 32,
        [(v, v + 1, pairs) for v in range(31)],
    )
    pairs = {(a, b) for a in range(4) for b in range(4) if a != b}
    yield "unsat-clique-5", (
        [4] * 5,
        [list(range(4))] * 5,
        [(a, b, pairs) for a in range(5) for b in range(a + 1, 5)],
    )


def main():
    host = Host()
    records = []
    for name, (sizes, domains, binaries) in fixtures():
        model = host.build(sizes, domains, binaries)
        try:
            for heuristic, heuristic_flags in [
                ("mrv", 0),
                ("dom/wdeg+last-conflict", 12),
            ]:
                for propagation, propagation_flags in [
                    ("ac3", 0),
                    ("cached", 32),
                    ("ac4", 64),
                ]:
                    options = Options()
                    lib.fitset_options_default(C.byref(options))
                    options.flags = heuristic_flags | propagation_flags
                    options.trail_capacity = 16384
                    options.frame_capacity = 256
                    size, alignment = Q(), U()
                    check(
                        lib.fitset_workspace_size(
                            model, C.byref(options), C.byref(size), C.byref(alignment)
                        )
                    )
                    times = []
                    for _ in range(5):
                        start = time.perf_counter_ns()
                        metrics, _ = host.solve(
                            model,
                            len(sizes),
                            4096,
                            flags=options.flags,
                            trail_capacity=16384,
                            frame_capacity=256,
                        )
                        times.append((time.perf_counter_ns() - start) / 1e6)
                    assert metrics.state == (3 if name.startswith("unsat") else 2)
                    records.append(
                        {
                            "fixture": name,
                            "heuristic": heuristic,
                            "propagation": propagation,
                            "workspace_bytes": size.value,
                            "state": metrics.state,
                            "work": metrics.work,
                            "decisions": metrics.decisions,
                            "failures": metrics.failures,
                            "median_host_ms": round(statistics.median(times), 3),
                        }
                    )
        finally:
            lib.fitset_model_destroy(model)
        assert not host.live
    report = {
        "description": "Synthetic host fixture including workspace allocation and C ABI calls; five runs, fixed seed 42",
        "platform": platform.platform(),
        "base_commit": subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=root, text=True
        ).strip(),
        "library_sha256": hashlib.sha256(
            pathlib.Path(lib._name).read_bytes()
        ).hexdigest(),
        "source_sha256": {
            str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sorted((root / "src").rglob("*.zig"))
        },
        "records": records,
    }
    (root / "docs/evidence/kernel-policies.json").write_text(
        json.dumps(report, indent=2) + "\n"
    )
    for record in records:
        print(record)


if __name__ == "__main__":
    main()
