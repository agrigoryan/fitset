# Implemented propagation optimizations

Plan: [milestones](./OPTIMIZATION-PLAN.md). Prototype background:
[performance study](./PERFORMANCE.md).

Measurements: Apple M4 Pro, Zig 0.16.0, ReleaseSafe, baseline CPU, `wfc-count`.
Fresh native baseline at `f569ffe`; unchanged `bench/kernel.zig` driver, two serial
passes per stage, eleven batched samples after eight warmups, seed 42. Times are
medians of the two pass medians for reset plus solve in reused workspace. Small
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

## Remaining milestones

AC4 live-counter masking and present-value scanning are next; each will be measured
against its immediate predecessor as well as the baseline. Final qualification will
cover all build modes and installed consumers.
