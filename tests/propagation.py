"""Exact propagation fixed points from a separate set-based reference implementation."""

import ctypes as C
import random

from native_api import Host, Metrics, Options, P, Q, U, check, lib


def reference(domains, binaries):
    domains = [set(domain) for domain in domains]
    for x, y, pairs in binaries:
        if x == y:
            domains[x] &= {a for a, b in pairs if a == b}
    changed = True
    while changed:
        changed = False
        for x, y, pairs in binaries:
            left = {a for a, b in pairs if a in domains[x] and b in domains[y]}
            right = {b for a, b in pairs if a in domains[x] and b in domains[y]}
            if left != domains[x] or right != domains[y]:
                changed = True
                domains[x] = left
                domains[y] = right
    return domains


def propagate(host, model, sizes, flags, quantum):
    options = Options()
    lib.fitset_options_default(C.byref(options))
    options.mode = 0
    options.flags = flags
    options.trail_capacity = 0
    options.frame_capacity = 0
    size, alignment = Q(), U()
    check(
        lib.fitset_workspace_size(
            model, C.byref(options), C.byref(size), C.byref(alignment)
        )
    )
    workspace = host.allocate(None, size.value, alignment.value)
    solver = P()
    try:
        check(
            lib.fitset_solver_init(
                model, C.byref(options), workspace, size, C.byref(solver)
            )
        )
        calls = host.calls
        metrics = Metrics()
        metrics.struct_size = C.sizeof(metrics)
        used = Q()
        while True:
            check(lib.fitset_step(solver, quantum, C.byref(used)))
            assert used.value <= quantum and calls == host.calls
            check(lib.fitset_metrics(solver, C.byref(metrics)))
            assert metrics.work < 2000000
            if metrics.state:
                break
        domains = []
        if metrics.state != 3:
            for variable, universe in enumerate(sizes):
                words = (universe + 63) // 64
                bits, needed = (Q * words)(), Q()
                check(
                    lib.fitset_read_domain(
                        solver, variable, bits, words, C.byref(needed)
                    )
                )
                domains.append(
                    {v for v in range(universe) if bits[v // 64] & (1 << (v % 64))}
                )
        return metrics.state, domains, metrics.work
    finally:
        if solver:
            lib.fitset_solver_destroy(solver)
        host.release(None, workspace, size.value, alignment.value)


rng = random.Random(4042026)
host = Host()
policies = [0, 32, 64] if lib.fitset_capabilities() & 16 else [0]
for case in range(120):
    count = rng.randrange(1, 6)
    sizes = [rng.choice([2, 3, 65, 70]) for _ in range(count)]
    domains = [[v for v in range(size) if rng.random() < 0.5] for size in sizes]
    binaries = []
    for _ in range(rng.randrange(count * 2 + 1)):
        x, y = rng.randrange(count), rng.randrange(count)
        pairs = {
            (a, b)
            for a in range(sizes[x])
            for b in range(sizes[y])
            if rng.random() < 0.1
        }
        binaries.append((x, y, pairs))
    expected = reference(domains, binaries)
    impossible = any(not domain for domain in expected)
    model = host.build(sizes, domains, binaries)
    try:
        for policy in policies:
            previous = None
            for quantum in [1, 257]:
                result = propagate(host, model, sizes, policy, quantum)
                assert (result[0] == 3) == impossible, (case, policy, result, expected)
                if not impossible:
                    assert result[1] == expected, (case, policy, result, expected)
                if previous is not None:
                    assert result == previous
                previous = result
    finally:
        lib.fitset_model_destroy(model)
    assert not host.live
print(
    f"120 rectangular/multiword models x {len(policies)} engines x 2 quanta: exact reference fixed points"
)
