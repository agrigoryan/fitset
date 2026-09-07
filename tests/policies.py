"""Search policies checked against exhaustive solutions, independently of selection code."""

import random

from native_api import Host, lib
from oracle import solutions

rng = random.Random(20260907)
host = Host()
checked = 0
for case in range(160):
    count = rng.randrange(1, 7)
    sizes = [rng.randrange(2, 6) for _ in range(count)]
    domains = [[v for v in range(size) if rng.random() < 0.9] for size in sizes]
    binaries = []
    for _ in range(rng.randrange(count * 3 + 1)):
        x, y = rng.randrange(count), rng.randrange(count)
        pairs = {
            (a, b)
            for a in range(sizes[x])
            for b in range(sizes[y])
            if rng.random() < 0.65
        }
        binaries.append((x, y, pairs))
    expected = set(solutions(domains, binaries))
    model = host.build(sizes, domains, binaries)
    hints = [(v, rng.randrange(size)) for v, size in enumerate(sizes)]
    try:
        for policy in [0, 4, 8, 12]:
            baseline = None
            for quantum in [1, 257]:
                metrics, assignment = host.solve(
                    model, count, quantum, flags=policy | 19, hints=hints, seed=case
                )
                assert metrics.state == (2 if expected else 3), (case, policy)
                assert not expected or assignment in expected, (case, policy, assignment)
                trace = (metrics.state, assignment, metrics.work, metrics.failures, metrics.decisions)
                if baseline is not None:
                    assert trace == baseline, (case, policy, trace, baseline)
                baseline = trace
                checked += 1
    finally:
        lib.fitset_model_destroy(model)
    assert not host.live

print(f"{checked} policy/quantum runs: exact oracle and deterministic trace agreement")
