"""ctypes fixture for independent semantic tests, with tracked host allocations."""

import ctypes as C
import os
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parents[1]
U = C.c_uint32
Q = C.c_uint64
P = C.c_void_p
ALLOC = C.CFUNCTYPE(P, P, Q, U)
FREE = C.CFUNCTYPE(None, P, P, Q, U)


class Allocator(C.Structure):
    _fields_ = [("context", P), ("allocate", ALLOC), ("release", FREE)]


class Options(C.Structure):
    _fields_ = (
        [(x, U) for x in ["struct_size", "abi_version", "mode", "flags"]]
        + [(x, Q) for x in ["seed", "work_limit", "decision_limit"]]
        + [
            (x, U)
            for x in [
                "trail_capacity",
                "frame_capacity",
                "restarts",
                "restriction_capacity",
                "value_capacity",
                "reserved",
            ]
        ]
    )


class Metrics(C.Structure):
    _fields_ = (
        [(x, U) for x in ["struct_size", "abi_version", "state", "reason"]]
        + [(x, Q) for x in ["work", "decisions", "failures", "trail_peak"]]
        + [(x, U) for x in ["restarts", "reserved"]]
    )


Pair = U * 2


class Hint(C.Structure):
    _fields_ = [("variable", U), ("value", U)]


library_paths = {
    "darwin": "zig-out/shared/lib/libfitset.dylib",
    "win32": "zig-out/shared/bin/fitset.dll",
}
default_library = root / library_paths.get(
    sys.platform, "zig-out/shared/lib/libfitset.so"
)
lib = C.CDLL(os.environ.get("FITSET_LIBRARY", str(default_library)))


def bind(name, args, ret=U):
    """Declare the C signature before allowing ctypes to call an export."""
    function = getattr(lib, "fitset_" + name)
    function.argtypes = args
    function.restype = ret
    return function


bind("builder_create", [C.POINTER(Allocator), C.POINTER(P)])
for name in ["builder_destroy", "model_destroy", "solver_destroy"]:
    bind(name, [P], None)
bind("add_universe", [P, U, C.POINTER(U), C.POINTER(U)])
bind("add_variable", [P, U, C.POINTER(U), Q, U, C.POINTER(U)])
bind("add_relation", [P, U, U, C.POINTER(Pair), Q, C.POINTER(U)])
bind("add_count", [P, U, C.POINTER(U), Q, C.POINTER(U), Q, U, U])
bind("model_bytes", [P, C.POINTER(Q)])
bind("add_binary", [P, U, U, U])
bind("compile", [P, C.POINTER(P)])
bind("options_default", [C.POINTER(Options)], None)
bind("workspace_size", [P, C.POINTER(Options), C.POINTER(Q), C.POINTER(U)])
bind("solver_init", [P, C.POINTER(Options), P, Q, C.POINTER(P)])
bind("step", [P, Q, C.POINTER(Q)])
bind("metrics", [P, C.POINTER(Metrics)])
bind("read_values", [P, U, Q, C.POINTER(U), Q, C.POINTER(Q)])
bind("read_domain", [P, U, C.POINTER(Q), Q, C.POINTER(Q)])
bind("cancel", [P])
bind("set_hints", [P, C.POINTER(Hint), Q])
crt = C.CDLL("ucrtbase") if sys.platform == "win32" else C.CDLL(None)
if sys.platform == "win32":
    crt._aligned_malloc.argtypes = [C.c_size_t, C.c_size_t]
    crt._aligned_malloc.restype = P
    crt._aligned_free.argtypes = [P]
else:
    crt.posix_memalign.argtypes = [C.POINTER(P), C.c_size_t, C.c_size_t]
    crt.free.argtypes = [P]


class Host:
    """Own callback lifetimes and check every native allocation's size/alignment."""

    def __init__(self, fail_at=None):
        self.live = {}
        self.calls = 0
        self.attempts = 0

        def allocate(_, size, alignment):
            ordinal = self.attempts
            self.attempts += 1
            if ordinal == fail_at:
                return None
            pointer = P()
            if sys.platform == "win32":
                pointer = P(crt._aligned_malloc(size, max(alignment, C.sizeof(P))))
                if not pointer:
                    return None
            elif crt.posix_memalign(
                C.byref(pointer), max(alignment, C.sizeof(P)), size
            ):
                return None
            self.live[pointer.value] = (size, alignment)
            self.calls += 1
            return pointer.value

        def release(_, pointer, size, alignment):
            assert self.live.pop(pointer) == (size, alignment)
            if sys.platform == "win32":
                crt._aligned_free(pointer)
            else:
                crt.free(pointer)

        self.allocate = ALLOC(allocate)
        self.release = FREE(release)
        self.cb = Allocator(None, self.allocate, self.release)

    def build(self, sizes, domains, binaries, weights=None, counts=None):
        """Compile a fixture; count fixtures put all variables in universe zero."""
        builder = P()
        check(lib.fitset_builder_create(C.byref(self.cb), C.byref(builder)))
        try:
            identifier = U()
            for index, size in enumerate(sizes):
                value_weights = (U * size)(*weights[index]) if weights else None
                check(
                    lib.fitset_add_universe(
                        builder, size, value_weights, C.byref(identifier)
                    )
                )
            for index, domain in enumerate(domains):
                check(
                    lib.fitset_add_variable(
                        builder,
                        0 if counts is not None else index,
                        (U * len(domain))(*domain),
                        len(domain),
                        0,
                        C.byref(identifier),
                    )
                )
            for x, y, pairs in binaries:
                rows = (Pair * len(pairs))(*(Pair(*p) for p in sorted(pairs)))
                check(
                    lib.fitset_add_relation(
                        builder,
                        0 if counts is not None else x,
                        0 if counts is not None else y,
                        rows,
                        len(pairs),
                        C.byref(identifier),
                    )
                )
                check(lib.fitset_add_binary(builder, x, y, identifier.value))
            for scope, members, lo, hi in counts or []:
                check(
                    lib.fitset_add_count(
                        builder,
                        0,
                        (U * len(scope))(*scope),
                        len(scope),
                        (U * len(members))(*sorted(members)),
                        len(members),
                        lo,
                        hi,
                    )
                )
            model = P()
            check(lib.fitset_compile(builder, C.byref(model)))
            return model
        finally:
            lib.fitset_builder_destroy(builder)

    def solve(self, model, variable_count, quantum=257, mode=1, hints=None, **changes):
        """Run to a terminal state while checking the work and allocation contracts."""
        options = Options()
        lib.fitset_options_default(C.byref(options))
        options.mode = mode
        for key, value in changes.items():
            setattr(options, key, value)
        size = Q()
        alignment = U()
        check(
            lib.fitset_workspace_size(
                model, C.byref(options), C.byref(size), C.byref(alignment)
            )
        )
        workspace = self.allocate(None, size.value, alignment.value)
        try:
            solver = P()
            check(
                lib.fitset_solver_init(
                    model, C.byref(options), workspace, size, C.byref(solver)
                )
            )
            if hints is not None:
                entries = (Hint * len(hints))(*(Hint(*hint) for hint in hints))
                check(lib.fitset_set_hints(solver, entries, len(entries)))
            metrics = Metrics()
            metrics.struct_size = C.sizeof(metrics)
            used = Q()
            calls = self.calls
            while True:
                check(lib.fitset_step(solver, quantum, C.byref(used)))
                assert used.value <= quantum
                check(lib.fitset_metrics(solver, C.byref(metrics)))
                assert self.calls == calls
                if metrics.state:
                    break
                assert metrics.work < 5000000, "test work watchdog"
            values = None
            if metrics.state == 2:
                out = (U * variable_count)()
                needed = Q()
                check(
                    lib.fitset_read_values(
                        solver, 0, variable_count, out, variable_count, C.byref(needed)
                    )
                )
                values = tuple(out)
            lib.fitset_solver_destroy(solver)
            return metrics, values
        finally:
            self.release(None, workspace, size.value, alignment.value)


def check(code):
    assert code == 0, f"Fitset API status {code}"
