"""Export deterministic native results for the JavaScript/Wasm parity test."""

import json
import pathlib
import random

from native_api import Host, lib

rng = random.Random(54321)
host = Host()
vectors = []
for i in range(40):
    seed = [0, 42, 2**32 + 1, 2**63 + 17, 2**64 - 1][i % 5]
    variable_count = 5
    sizes = [3] * variable_count
    domains = [list(range(3)) for _ in range(variable_count)]
    binaries = [
        (
            rng.randrange(variable_count),
            rng.randrange(variable_count),
            {(a, b) for a in range(3) for b in range(3) if rng.random() < 0.7},
        )
        for _ in range(5)
    ]
    weights = [[2**32 - 1, 2**31 + 1, 1] for _ in sizes]
    compiled = host.build(sizes, domains, binaries, weights=weights)
    try:
        metrics, values = host.solve(compiled, variable_count, flags=3, seed=seed)
        model = {
            "universes": [{"size": x, "weights": w} for x, w in zip(sizes, weights)],
            "variables": [{"universe": i, "values": v} for i, v in enumerate(domains)],
            "relations": [{"x": x, "y": y, "pairs": sorted(p)} for x, y, p in binaries],
            "binaries": [
                {"x": x, "y": y, "relation": i} for i, (x, y, _) in enumerate(binaries)
            ],
        }
        # Encode full-width integers as strings so JavaScript never rounds them.
        vectors.append(
            {
                "model": model,
                "seed": str(seed),
                "state": metrics.state,
                "values": values,
                "work": str(metrics.work),
            }
        )
    finally:
        lib.fitset_model_destroy(compiled)
assert not host.live
pathlib.Path("zig-out/vectors.json").write_text(json.dumps(vectors))
