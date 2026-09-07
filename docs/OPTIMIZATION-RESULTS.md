# Implemented propagation optimizations

Plan: [milestones](./OPTIMIZATION-PLAN.md). Prototype background:
[performance study](./PERFORMANCE.md).

Measurements: Apple M4 Pro, Zig 0.16.0, ReleaseSafe, baseline CPU, `wfc-count`.
Fresh native baseline at `f569ffe`; unchanged `bench/kernel.zig` driver, two serial
passes per stage (three for milestone 2), eleven batched samples after eight warmups,
seed 42. Times are medians of pass medians for reset plus solve in reused workspace. Small
differences may be noise; these are not randomized trials or mobile measurements.
Work counts measure primitives, not CPU-time percentages. All raw passes, source
hashes and qualification records live in [the evidence folder](./evidence/optimizations-2026-09-07/).

## Milestone 1: directed incidence

Implemented: each endpoint schedules only the arc whose support domain changed;
self edges retain both directions. Weighted-degree selection counts the single
incident binary entry. No new solver state or allocation; saves 8 model bytes per
non-self binary constraint, with unchanged workspace.

MRV/AC3 timings in microseconds:

| Fixture | Baseline | Directed | Speedup |
| --- | ---: | ---: | ---: |
| Checkerboard 16×16 | 55.2 | 47.1 | 1.17× |
| Dense 65-value grid | 165.0 | 98.3 | 1.68× |
| Equality 130-value chain | 201.3 | 169.2 | 1.19× |
| Unsatisfiable clique | 30.9 | 20.1 | 1.54× |
| Open 16×16 | 318.5 | 277.3 | 1.15× |
| Open 32×32 | 3195.9 | 2900.9 | 1.10× |
| Color 32×32 | 3885.8 | 3343.2 | 1.16× |

Validation: all 38 ReleaseSafe qualification commands passed across core, wfc-small
and wfc-count, including Zig unit tests, native C ABI oracles and Wasm comparisons.
New regressions cover reversed asymmetric chains, self constraints, reset in both
propagation directions, quantum determinism and self-edge degree exclusion.
Work counts change; public ABI and same-version quantum/platform determinism remain.

## Milestone 2: AC4 live-counter masking

Implemented on top of directed incidence: intersect each reverse-support word with
the source domain before updating counters. No added storage. Counters for absent
values may be stale; backtracking starts a new generation before restored values
can be propagated.

MRV/AC4 timings in microseconds; incremental speedup is against milestone 1:

| Fixture | Directed | + Live mask | Incremental speedup | Speedup vs baseline |
| --- | ---: | ---: | ---: | ---: |
| Checkerboard 16×16 | 94.4 | 95.1 | 0.99× | 1.15× |
| Dense 65-value grid | 1373.0 | 823.6 | 1.67× | 1.68× |
| Equality 130-value chain | 432.1 | 425.4 | 1.02× | 1.09× |
| Unsatisfiable clique | 40.5 | 39.6 | 1.02× | 1.44× |
| Open 16×16 | 618.7 | 526.2 | 1.18× | 1.24× |
| Open 32×32 | 4245.2 | 3940.8 | 1.08× | 1.15× |
| Color 32×32 | 4697.3 | 4393.5 | 1.07× | 1.20× |

A third pass checked startup noise: the unchanged checkerboard AC3 control took
72.8 µs in pass 1 and 48.7 µs in pass 2. All three passes are retained and included
in the aggregate. The checkerboard AC4 difference is negligible; the dense-grid
and open-grid improvements support retaining this small change.

Validation: all 38 ReleaseSafe qualification commands passed again. The new
regression failed before the mask, then passed: it observes actual skipped absent
values, checks exact live counters after restoration, and repeats the solve after
reset with different quanta.

## Remaining milestone

Present-value scanning is next, compared against both predecessors. Final
qualification will cover all build modes and installed consumers.
