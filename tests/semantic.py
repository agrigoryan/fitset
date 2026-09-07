"""Random tiny models checked against a separate exhaustive enumerator."""

import random

from native_api import Host, lib
from oracle import solutions

rng = random.Random(20260906)
host = Host()
checked = 0
for case in range(300):
    variable_count = rng.randrange(0, 7)
    sizes = [rng.randrange(1, 6) for _ in range(variable_count)]
    domains = [
        [value for value in range(size) if rng.random() < 0.85] for size in sizes
    ]
    binaries = []
    for _ in range(rng.randrange(variable_count * 3 + 1)):
        x, y = rng.randrange(variable_count), rng.randrange(variable_count)
        pairs = {
            (a, b)
            for a in range(sizes[x])
            for b in range(sizes[y])
            if rng.random() < 0.6
        }
        binaries.append((x, y, pairs))
    expected = set(solutions(domains, binaries))
    weights = [[rng.randrange(1, 100) for _ in range(size)] for size in sizes]
    model = host.build(sizes, domains, binaries, weights)
    try:
        baseline = None
        for quantum in [1, 7, 257]:
            metrics, assignment = host.solve(
                model, variable_count, quantum, flags=3, seed=case
            )
            assert metrics.state == (2 if expected else 3), (
                case,
                domains,
                binaries,
                metrics.state,
            )
            if expected:
                assert assignment in expected, (case, assignment, expected)
            # Pauses must not change choices, outcomes, or deterministic work counts.
            trace = (
                metrics.state,
                assignment,
                metrics.work,
                metrics.decisions,
                metrics.failures,
            )
            if baseline is None:
                baseline = trace
            else:
                assert trace == baseline, (case, trace, baseline)
        checked += 1
    finally:
        lib.fitset_model_destroy(model)
    assert not host.live
# Odd cycle: arc-consistent but impossible; requires complementary branches.
model = host.build(
    [2] * 3,
    [[0, 1]] * 3,
    [(0, 1, {(0, 1), (1, 0)}), (1, 2, {(0, 1), (1, 0)}), (2, 0, {(0, 1), (1, 0)})],
)
try:
    metrics, _ = host.solve(model, 3)
    assert metrics.state == 3 and metrics.failures > 0
    metrics, _ = host.solve(model, 3, trail_capacity=0)
    assert metrics.state == 6
    metrics, _ = host.solve(model, 3, frame_capacity=0)
    assert metrics.state == 6
    metrics, _ = host.solve(model, 3, work_limit=1)
    assert metrics.state == 5
finally:
    lib.fitset_model_destroy(model)
assert not host.live
print(
    f"{checked} random models x 3 quanta: exact oracle/status/work agreement; limits PASS"
)
# Satisfiable trap: X=0 forces Y!=Z, but another relation requires Y=Z.
model = host.build(
    [2] * 3,
    [[0, 1]] * 3,
    [
        (0, 1, {(0, 0), (1, 0), (1, 1)}),
        (0, 2, {(0, 1), (1, 0), (1, 1)}),
        (1, 2, {(0, 0), (1, 1)}),
    ],
    weights=[[2**32 - 1, 1]] * 3,
)
try:
    metrics, assignment = host.solve(model, 3, flags=2, seed=42)
    assert (
        metrics.state == 2
        and assignment[0] == 1
        and assignment[1] == assignment[2]
        and metrics.failures > 0
    )
    states = {host.solve(model, 3, mode=2, seed=seed)[0].state for seed in range(20)}
    assert states == {2, 4}, states
finally:
    lib.fitset_model_destroy(model)
assert not host.live
print("Satisfiable greedy failures and complete recovery to a low-weight value: PASS")
