#!/usr/bin/env python3
"""100 fixed seeds/fixture; host-observed times include ctypes call overhead."""

import csv
import ctypes as C
import hashlib
import json
import pathlib
import platform
import statistics
import sys
import time

root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "tests"))
from native_api import (  # noqa: E402
    Allocator,
    Host,
    Metrics,
    Options,
    P,
    Q,
    U,
    bind,
    check,
    lib,
)


class Variant(C.Structure):
    _fields_ = [("tile", U), ("rotation", U), ("weight", U), ("sockets", U * 6)]


class Grid(C.Structure):
    _fields_ = [(x, U) for x in ["width", "height", "depth", "dimensions", "periodic"]]


class Rule(C.Structure):
    _fields_ = [(x, U) for x in ["axis", "source", "destination"]]


class Quota(C.Structure):
    _fields_ = [
        ("scope", C.POINTER(U)),
        ("scope_len", Q),
        ("members", C.POINTER(U)),
        ("member_len", Q),
        ("lo", U),
        ("hi", U),
    ]


class Restriction(C.Structure):
    _fields_ = [("variable", U), ("offset", U), ("len", U)]


bind(
    "wfc_compile_quotas",
    [
        C.POINTER(Allocator),
        C.POINTER(Variant),
        Q,
        C.POINTER(Grid),
        C.POINTER(Rule),
        Q,
        U,
        C.POINTER(Quota),
        Q,
        C.POINTER(P),
    ],
)
bind("reset", [P, C.POINTER(Restriction), Q, C.POINTER(U), Q, Q])
fixtures = [
    ("checkerboard-16", 16, 16, 1, 2, "different", False, 1),
    ("dense-8", 8, 8, 1, 8, "all", False, 1),
    ("3d-4", 4, 4, 4, 4, "different", False, 1),
    ("odd-greedy", 3, 1, 1, 2, "different", False, 2),
    ("exact-quota", 8, 8, 1, 2, "all", True, 1),
    ("contradictory-pins", 8, 8, 1, 2, "different", False, 1),
]
host = Host()
rows = []
for name, width, height, depth, variant_count, kind, quota, mode in fixtures:
    cell_count = width * height * depth
    dimensions = 3 if depth > 1 else 2
    grid = Grid(width, height, depth, dimensions, 1 if name == "odd-greedy" else 0)
    variants = (Variant * variant_count)(
        *(Variant(index, 0, index + 1, (U * 6)()) for index in range(variant_count))
    )
    pairs = [
        (a, b)
        for a in range(variant_count)
        for b in range(variant_count)
        if kind == "all" or a != b
    ]
    rules = (Rule * (len(pairs) * dimensions))(
        *(Rule(axis, a, b) for axis in range(dimensions) for a, b in pairs)
    )
    scope = (U * cell_count)(*range(cell_count))
    members = (U * 1)(1)
    quotas = (
        (Quota * 1)(
            Quota(scope, cell_count, members, 1, cell_count // 2, cell_count // 2)
        )
        if quota
        else None
    )
    for seed in range(100):
        start = time.perf_counter_ns()
        model = P()
        check(
            lib.fitset_wfc_compile_quotas(
                C.byref(host.cb),
                variants,
                variant_count,
                C.byref(grid),
                rules,
                len(rules),
                0,
                quotas,
                1 if quota else 0,
                C.byref(model),
            )
        )
        prepare = (time.perf_counter_ns() - start) / 1000
        model_bytes = sum(size for size, _ in host.live.values())
        options = Options()
        lib.fitset_options_default(C.byref(options))
        options.seed = seed
        options.flags = 3
        options.mode = mode
        options.work_limit = 500000
        options.restarts = 2
        options.restriction_capacity = 2
        options.value_capacity = 2
        if mode == 2:
            options.trail_capacity = 0
            options.frame_capacity = 1
        size = Q()
        alignment = U()
        check(
            lib.fitset_workspace_size(
                model, C.byref(options), C.byref(size), C.byref(alignment)
            )
        )
        start = time.perf_counter_ns()
        workspace = host.allocate(None, size.value, alignment.value)
        solver = P()
        check(
            lib.fitset_solver_init(
                model, C.byref(options), workspace, size, C.byref(solver)
            )
        )
        init = (time.perf_counter_ns() - start) / 1000
        reset_start = time.perf_counter_ns()
        if name == "contradictory-pins":
            check(
                lib.fitset_reset(
                    solver,
                    (Restriction * 2)(Restriction(0, 0, 1), Restriction(1, 1, 1)),
                    2,
                    (U * 2)(0, 0),
                    2,
                    seed,
                )
            )
        else:
            check(lib.fitset_reset(solver, None, 0, None, 0, seed))
        reset = (time.perf_counter_ns() - reset_start) / 1000
        durations = []
        metrics = Metrics()
        metrics.struct_size = C.sizeof(metrics)
        used = Q()
        calls = host.calls
        start = time.perf_counter_ns()
        while True:
            step_start = time.perf_counter_ns()
            check(lib.fitset_step(solver, 257, C.byref(used)))
            durations.append((time.perf_counter_ns() - step_start) / 1000)
            check(lib.fitset_metrics(solver, C.byref(metrics)))
            if metrics.state:
                break
        solve = (time.perf_counter_ns() - start) / 1000
        assert calls == host.calls
        values = (U * cell_count)()
        needed = Q()
        start = time.perf_counter_ns()
        if metrics.state == 2:
            check(
                lib.fitset_read_values(
                    solver, 0, cell_count, values, cell_count, C.byref(needed)
                )
            )
        copy = (time.perf_counter_ns() - start) / 1000
        start = time.perf_counter_ns()
        if metrics.state == 2:
            strides = [1, width, width * height]
            sizes = [width, height, depth]
            for i in range(cell_count):
                assert values[i] < variant_count
                for axis in range(dimensions):
                    coord = i // strides[axis] % sizes[axis]
                    if coord + 1 < sizes[axis]:
                        j = i + strides[axis]
                    elif grid.periodic & (1 << axis):
                        j = i - (sizes[axis] - 1) * strides[axis]
                    else:
                        continue
                    assert (values[i], values[j]) in pairs
            if quota:
                assert sum(value == 1 for value in values) == cell_count // 2
        validate = (time.perf_counter_ns() - start) / 1000
        start = time.perf_counter_ns()
        check(lib.fitset_reset(solver, None, 0, None, 0, seed))
        check(lib.fitset_cancel(solver))
        cancel = (time.perf_counter_ns() - start) / 1000
        start = time.perf_counter_ns()
        lib.fitset_solver_destroy(solver)
        host.release(None, workspace, size.value, alignment.value)
        lib.fitset_model_destroy(model)
        destroy = (time.perf_counter_ns() - start) / 1000
        assert not host.live
        rows.append(
            dict(
                fixture=name,
                seed=seed,
                state=metrics.state,
                prepare_us=prepare,
                workspace_allocate_init_us=init,
                reset_us=reset,
                solve_including_init_validation_us=solve,
                copy_us=copy,
                independent_validate_us=validate,
                reset_cancel_us=cancel,
                destroy_us=destroy,
                quantum_max_us=max(durations),
                model_bytes=model_bytes,
                workspace_bytes=size.value,
                trail_peak=metrics.trail_peak,
                work=metrics.work,
                decisions=metrics.decisions,
                failures=metrics.failures,
                restarts=metrics.restarts,
            )
        )
    print(name, "100 seeds", flush=True)


def stats(values):
    """Use the nearest-rank percentile consistently for each measured phase."""
    ordered = sorted(values)
    percentile_index = (95 * len(ordered) + 99) // 100 - 1
    return {
        "median": statistics.median(ordered),
        "p95": ordered[percentile_index],
        "max": max(ordered),
    }


summary = []
for fixture in fixtures:
    group = [r for r in rows if r["fixture"] == fixture[0]]
    summary.append(
        {
            "fixture": fixture[0],
            "samples": 100,
            "status_counts": {
                str(s): sum(r["state"] == s for r in group)
                for s in sorted({r["state"] for r in group})
            },
            "cold_first_solve_us": group[0]["solve_including_init_validation_us"],
            "measurements": {
                key: stats([r[key] for r in group])
                for key in group[0]
                if key not in ["fixture", "seed", "state"]
            },
        }
    )
evidence = root / "docs/evidence"
with (evidence / "runtime.csv").open("w") as output:
    writer = csv.DictWriter(output, fieldnames=rows[0], lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
(evidence / "runtime.json").write_text(
    json.dumps(
        {
            "platform": platform.platform(),
            "library_sha256": hashlib.sha256(
                pathlib.Path(lib._name).read_bytes()
            ).hexdigest(),
            "profile": "wfc-count",
            "mode": "ReleaseSafe",
            "zig": "0.16.0",
            "quantum": 257,
            "notes": (
                "Host-observed microseconds include ctypes overhead; bulk preparation and "
                "output checking measured separately. Incremental init and solver final "
                "validation included in solve. Desktop warm/cold samples, no thermal/mobile "
                "or hard-real-time guarantee. Default limits: 500000 work, 65536 trail "
                "entries, 1024 frames; greedy 0 trail/1 frame/2 retries."
            ),
            "fixtures": summary,
        },
        indent=2,
    )
    + "\n"
)
