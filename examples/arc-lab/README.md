# Propagation lab · DOM + SVG

From the repository root: `scripts/zig build serve-examples --release=safe -Dprofile=wfc-count`.
Open http://127.0.0.1:8080/examples/arc-lab/.

No frontend dependencies. Variables X, Y and Z have domains 0…4. Binary tables enforce X < Y,
Y < Z and X + Z = 4. Compare AC-3, cached supports and AC-4 at small work quanta. Restricting X to
2, 3 or 4 intentionally makes the problem impossible. Propagation without a restriction reaches
X={0,1}, Y={1,2,3}, Z={3,4}; complete search then chooses a valid assignment.

The visual log reports domain changes between snapshots, not explanations of individual pruning
operations. A fixed point with multiple values is STABLE, not a solved assignment.
