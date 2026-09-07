"""Addressable malformed inputs, prefix compatibility and propagation soundness."""

import ctypes as C
import random

from native_api import (
    Host,
    Metrics,
    Options,
    P,
    Q,
    U,
    check,
    lib,
)
from oracle import solutions

host = Host()
out = P(123)
assert lib.fitset_builder_create(None, C.byref(out)) == 1 and not out.value
builder = P()
check(lib.fitset_builder_create(C.byref(host.cb), C.byref(builder)))
identifier = U()
assert lib.fitset_add_universe(builder, 0, None, C.byref(identifier)) == 1
assert lib.fitset_add_universe(builder, 2, (U * 2)(1, 0), C.byref(identifier)) == 1
check(lib.fitset_add_universe(builder, 2, None, C.byref(identifier)))
assert lib.fitset_add_variable(builder, 1, None, 0, 1, C.byref(identifier)) == 1
assert lib.fitset_add_variable(builder, 0, (U * 1)(2), 1, 0, C.byref(identifier)) == 1
assert lib.fitset_add_variable(builder, 0, None, 1, 0, C.byref(identifier)) == 1
assert lib.fitset_add_relation(builder, 0, 0, None, 2**64 - 1, C.byref(identifier)) == 4
check(lib.fitset_add_variable(builder, 0, None, 0, 1, C.byref(identifier)))
model = P()
check(lib.fitset_compile(builder, C.byref(model)))
lib.fitset_builder_destroy(builder)
measured = Q()
check(lib.fitset_model_bytes(model, C.byref(measured)))
assert measured.value == sum(size for size, _ in host.live.values())
options = Options()
lib.fitset_options_default(C.byref(options))
size = Q()
alignment = U()
for field, value in [
    ("abi_version", 2),
    ("mode", 3),
    ("flags", 0x80000000),
    ("flags", 96),
    ("reserved", 1),
    ("struct_size", 7),
]:
    old = getattr(options, field)
    setattr(options, field, value)
    assert (
        lib.fitset_workspace_size(
            model, C.byref(options), C.byref(size), C.byref(alignment)
        )
        == 1
    )
    setattr(options, field, old)
options.struct_size = 8
check(
    lib.fitset_workspace_size(
        model, C.byref(options), C.byref(size), C.byref(alignment)
    )
)
options.struct_size = C.sizeof(options)
workspace = host.allocate(None, size.value + 16, alignment.value)
solver = P(123)
assert (
    lib.fitset_solver_init(
        model, C.byref(options), workspace + 1, size, C.byref(solver)
    )
    == 1
    and not solver.value
)
assert (
    lib.fitset_solver_init(
        model, C.byref(options), workspace, size.value - 1, C.byref(solver)
    )
    == 5
    and not solver.value
)
check(lib.fitset_solver_init(model, C.byref(options), workspace, size, C.byref(solver)))
needed = Q()
sentinel = (U * 2)(0x12345678, 0xABCDEF01)
assert lib.fitset_read_values(solver, 0, 1, sentinel, 1, C.byref(needed)) == 6
metrics = Metrics()
metrics.struct_size = 8
assert lib.fitset_metrics(solver, C.byref(metrics)) == 5
used = Q()
metrics.struct_size = C.sizeof(metrics)
while True:
    check(lib.fitset_step(solver, 257, C.byref(used)))
    check(lib.fitset_metrics(solver, C.byref(metrics)))
    if metrics.state:
        break
assert lib.fitset_read_values(solver, 0, 1, sentinel, 0, C.byref(needed)) == 5
assert tuple(sentinel) == (0x12345678, 0xABCDEF01) and needed.value == 1
assert lib.fitset_read_values(solver, 2, 1, sentinel, 2, C.byref(needed)) == 1
check(lib.fitset_read_values(solver, 1, 0, None, 0, C.byref(needed)))
lib.fitset_solver_destroy(solver)
host.release(None, workspace, size.value + 16, alignment.value)
lib.fitset_model_destroy(model)
# Propagation must preserve every value participating in an enumerated solution.
rng = random.Random(94391)
for case in range(100):
    variable_count = 4
    sizes = [3] * variable_count
    domains = [[value for value in range(3) if rng.random() < 0.9] for _ in sizes]
    binaries = [
        (
            rng.randrange(variable_count),
            rng.randrange(variable_count),
            {(a, b) for a in range(3) for b in range(3) if rng.random() < 0.7},
        )
        for _ in range(4)
    ]
    expected = list(solutions(domains, binaries))
    model = host.build(sizes, domains, binaries)
    options = Options()
    lib.fitset_options_default(C.byref(options))
    options.mode = 0
    check(
        lib.fitset_workspace_size(
            model, C.byref(options), C.byref(size), C.byref(alignment)
        )
    )
    workspace = host.allocate(None, size.value, alignment.value)
    check(
        lib.fitset_solver_init(
            model, C.byref(options), workspace, size, C.byref(solver)
        )
    )
    while True:
        check(lib.fitset_step(solver, 1, C.byref(used)))
        check(lib.fitset_metrics(solver, C.byref(metrics)))
        if metrics.state:
            break
    assert metrics.state in (1, 2, 3)
    if metrics.state == 3:
        assert not expected
    else:
        for variable in range(variable_count):
            bits = (Q * 1)()
            check(lib.fitset_read_domain(solver, variable, bits, 1, C.byref(needed)))
            assert all(bits[0] & (1 << assignment[variable]) for assignment in expected)
    lib.fitset_solver_destroy(solver)
    host.release(None, workspace, size.value, alignment.value)
    lib.fitset_model_destroy(model)
assert not host.live
print(
    "ABI invalid inputs/prefixes/short buffers and 100 propagation-oracle fixtures: PASS"
)

# Fail each host allocation in turn; every partially built model must unwind.
for ordinal in range(200):
    failing = Host(fail_at=ordinal)
    try:
        model = failing.build(
            [65, 65], [[0, 64], [0, 64]], [(0, 1, {(0, 64), (64, 0)})]
        )
    except AssertionError as error:
        assert str(error) == "Fitset API status 2", error
    else:
        lib.fitset_model_destroy(model)
        assert not failing.live
        print(
            f"C callback allocation failure injection: {ordinal} allocation positions PASS"
        )
        break
    assert not failing.live, (ordinal, failing.live)
else:
    raise AssertionError("allocation failure loop did not reach success")
