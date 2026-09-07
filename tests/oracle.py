"""Independent tiny CSP oracle. Never calls Fitset propagation or search."""

from itertools import product


def solutions(domains, binaries=(), counts=()):
    """Enumerate the Cartesian product and check constraints directly."""
    for assignment in product(*domains):
        if not all(
            (assignment[x], assignment[y]) in allowed for x, y, allowed in binaries
        ):
            continue
        if not all(
            lo <= sum(assignment[x] in members for x in scope) <= hi
            for scope, members, lo, hi in counts
        ):
            continue
        yield assignment


if __name__ == "__main__":
    assert list(solutions([[0, 1], [0, 1]], [(0, 1, {(0, 1), (1, 0)})])) == [
        (0, 1),
        (1, 0),
    ]
    assert list(solutions([[0]], [(0, 0, set())])) == []
    assert list(solutions([])) == [()]
