"""Check WFC topology and mappings independently of the solver's propagators."""

import ctypes as C

from native_api import Allocator, Host, P, Q, U, bind, check, lib


class Variant(C.Structure):
    _fields_ = [("tile", U), ("rotation", U), ("weight", U), ("sockets", U * 6)]


class Grid(C.Structure):
    _fields_ = [(x, U) for x in ["width", "height", "depth", "dimensions", "periodic"]]


class Rule(C.Structure):
    _fields_ = [(x, U) for x in ["axis", "source", "destination"]]


bind(
    "wfc_compile",
    [
        C.POINTER(Allocator),
        C.POINTER(Variant),
        Q,
        C.POINTER(Grid),
        C.POINTER(Rule),
        Q,
        U,
        C.POINTER(P),
    ],
)
bind("wfc_variants", [P, C.POINTER(Variant), Q, C.POINTER(Q)])
host = Host()
variants = (Variant * 2)(
    Variant(10, 0, 1, (U * 6)(*([0] * 6))), Variant(20, 1, 2, (U * 6)(*([1] * 6)))
)
rules = (Rule * 6)(*(Rule(axis, x, 1 - x) for axis in range(3) for x in range(2)))
for width, height, depth, dimensions, periodic in [
    (8, 8, 1, 2, 0),
    (4, 4, 4, 3, 7),
    (1, 1, 1, 2, 1),
    (3, 1, 1, 2, 1),
    (1, 8, 1, 2, 0),
]:
    grid = Grid(width, height, depth, dimensions, periodic)
    model = P()
    used_rules = (Rule * (dimensions * 2))(*list(rules)[: dimensions * 2])
    for sockets in [0, 1]:
        check(
            lib.fitset_wfc_compile(
                C.byref(host.cb),
                variants,
                2,
                C.byref(grid),
                used_rules,
                len(used_rules),
                sockets,
                C.byref(model),
            )
        )
        try:
            metrics, values = host.solve(model, width * height * depth)
            impossible = bool(periodic & 1 and width % 2)
            assert metrics.state == (3 if impossible else 2)
            if not impossible:
                sizes = [width, height, depth]
                strides = [1, width, width * height]
                for index, value in enumerate(values):
                    for axis in range(dimensions):
                        coordinate = index // strides[axis] % sizes[axis]
                        if coordinate + 1 < sizes[axis]:
                            neighbor = index + strides[axis]
                        elif periodic & (1 << axis):
                            neighbor = index - (sizes[axis] - 1) * strides[axis]
                        else:
                            continue
                        assert value != values[neighbor]
                mapping = (Variant * 2)()
                required = Q()
                check(lib.fitset_wfc_variants(model, mapping, 2, C.byref(required)))
                assert [(v.tile, v.rotation) for v in mapping] == [(10, 0), (20, 1)]
        finally:
            lib.fitset_model_destroy(model)
model = host.build(
    [2] * 3,
    [[0, 1]] * 3,
    [(0, 1, {(0, 1), (1, 0)}), (1, 2, {(0, 1), (1, 0)}), (2, 0, {(0, 1), (1, 0)})],
)
try:
    for retries in [0, 2]:
        metrics, _ = host.solve(model, 3, mode=2, restarts=retries)
        assert metrics.state == (4 if retries == 0 else 5)
        assert metrics.restarts == retries
finally:
    lib.fitset_model_destroy(model)
assert not host.live
print(
    "WFC 2D/3D adjacency, sockets, periodic/self edges, mappings and greedy retries: PASS"
)
