"""Compare mixed binary/count models and WFC quotas with exhaustive solutions."""

import ctypes as C
import random

from native_api import Allocator, Host, P, Q, U, bind, check, lib
from oracle import solutions

rng = random.Random(76543)
host = Host()
for case in range(250):
    variable_count = rng.randrange(1, 7)
    size = rng.choice([2, 3, 4])
    domains = [
        [value for value in range(size) if rng.random() < 0.9]
        for _ in range(variable_count)
    ]
    counts = []
    for _ in range(rng.randrange(1, 5)):
        scope = sorted(
            rng.sample(range(variable_count), rng.randrange(variable_count + 1))
        )
        members = {value for value in range(size) if rng.random() < 0.5}
        lo = rng.randrange(variable_count + 2)
        hi = rng.randrange(lo, variable_count + 3)
        counts.append((scope, members, lo, hi))
    binaries = []
    for _ in range(rng.randrange(variable_count + 1)):
        x, y = rng.randrange(variable_count), rng.randrange(variable_count)
        pairs = {(a, b) for a in range(size) for b in range(size) if rng.random() < 0.8}
        binaries.append((x, y, pairs))
    expected = set(solutions(domains, binaries, counts))
    model = host.build([size] * variable_count, domains, binaries, counts=counts)
    try:
        previous = None
        for quantum in [1, 7, 257]:
            metrics, values = host.solve(
                model, variable_count, quantum, flags=3, seed=case
            )
            assert metrics.state == (2 if expected else 3), (
                case,
                domains,
                binaries,
                counts,
                metrics.state,
            )
            if values is not None:
                assert values in expected
            result = (metrics.state, values, metrics.work, metrics.failures)
            if previous is not None:
                assert previous == result
            previous = result
    finally:
        lib.fitset_model_destroy(model)
    assert not host.live
print("250 mixed count/binary models x 3 quanta agree with enumeration")
# WFC quota compiles into the same generic count constraint.
# Importing these ABI fixtures also runs the topology checks used by this suite.
from wfc import Grid, Rule, Variant  # noqa: E402


class Quota(C.Structure):
    _fields_ = [
        ("scope", C.POINTER(U)),
        ("scope_len", Q),
        ("members", C.POINTER(U)),
        ("member_len", Q),
        ("lo", U),
        ("hi", U),
    ]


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
variants = (Variant * 2)(Variant(1, 0, 1, (U * 6)()), Variant(2, 0, 1, (U * 6)()))
rules = (Rule * 8)(
    *(Rule(axis, a, b) for axis in range(2) for a in range(2) for b in range(2))
)
scope = (U * 4)(0, 1, 2, 3)
members = (U * 1)(1)
quota = Quota(scope, 4, members, 1, 2, 2)
grid = Grid(2, 2, 1, 2, 0)
model = P()
check(
    lib.fitset_wfc_compile_quotas(
        C.byref(host.cb),
        variants,
        2,
        C.byref(grid),
        rules,
        8,
        0,
        C.byref(quota),
        1,
        C.byref(model),
    )
)
try:
    metrics, values = host.solve(model, 4)
    assert metrics.state == 2 and sum(values) == 2
finally:
    lib.fitset_model_destroy(model)
assert not host.live
print("WFC exact tile quota: PASS")
