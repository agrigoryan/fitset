# Implemented propagation optimizations

Plan: [milestones](./OPTIMIZATION-PLAN.md). Prototype background:
[performance study](./PERFORMANCE.md).

Measurements: Apple M4 Pro, Zig 0.16.0, ReleaseSafe, baseline CPU, `wfc-count`.
Fresh native baseline at `f569ffe`; unchanged `bench/kernel.zig` driver, two serial
passes per stage (three for milestones 2 and 3), eleven batched samples after eight warmups,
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

## Milestone 3: skip cleared domain bits

Implemented on top of milestones 1 and 2 for AC3 and cached supports. Present
values keep the existing fast path; absent values in two-value universes retain
scalar advancement. Other absent values jump to the next set bit in the same word,
or advance one empty word per tick. No additional persistent state or workspace.

MRV/AC3 timings in microseconds:

| Fixture | Before scanning | Final | Incremental speedup | Speedup vs baseline |
| --- | ---: | ---: | ---: | ---: |
| Checkerboard 16×16 | 48.7 | 48.4 | 1.00× | 1.14× |
| Dense 65-value grid | 102.4 | 85.1 | 1.20× | 1.94× |
| Equality 130-value chain | 168.6 | 156.0 | 1.08× | 1.29× |
| Unsatisfiable clique | 20.2 | 17.6 | 1.15× | 1.76× |
| Open 16×16 | 273.8 | 262.2 | 1.04× | 1.21× |
| Open 32×32 | 2926.6 | 2877.7 | 1.02× | 1.11× |
| Color 32×32 | 3375.3 | 3211.9 | 1.05× | 1.21× |

The immediate predecessor's AC3 code was unchanged by milestone 2; its measured
times still differ from milestone 1 because of run variability. A third scan pass
checked first-fixture startup variability again (62.7 µs then 48.4 µs for the
checkerboard); all three passes are retained and included. This avoids treating a
single early sample as evidence of a tiny-domain regression. Small reported gains
remain uncertain, particularly the open 32×32 incremental result.

Validation: all 38 ReleaseSafe qualification commands passed. The new regression
failed with scalar scanning, then passed with the optimization. It covers sizes
2, 8, 64, 65, 130 and 193, empty words, final-word padding, AC3/cached fixed points,
one-word-per-tick advancement and deterministic reset at quanta 1, 7 and 4096.

## Final qualification and application measurements

All 152 qualification commands passed across three profiles and four build modes,
including enumeration oracles, limits, counts, policies, WFC, C ABI and native/Wasm
determinism. Installed static and shared C17/C++17 consumers passed. An additional
ten checks passed for AC3-only builds/propagation, Wasm policy parity and the raylib
example's headless model checks. Formatting and diff checks passed. Mobile device
execution and browser rendering performance were not rerun for these changes.

The final native aggregate is faster than baseline in all 42 measured combinations,
but small differences should not be interpreted as statistically established gains.
MRV and AC3 remain the defaults; these mostly low-conflict fixtures do not justify
changing solver policy. No API changes, dependencies, new solver state, or step-time
allocations were introduced. The directed incidence change reduces model storage;
the other two changes leave storage sizes unchanged.

The WFC C ABI runtime benchmark was rerun with 100 seeds per fixture. Baseline below
is the preceding same-day study's original-library run, preserved in the evidence
folder; it was not rerun during these milestones. Median host-observed microseconds,
including ctypes calls and incremental solver initialization/validation:

| Fixture | Baseline | Final | Final p95 |
| --- | ---: | ---: | ---: |
| Checkerboard 16×16 | 109.5 | 100.3 | 116.3 |
| Dense 8-value | 110.0 | 91.8 | 103.0 |
| 3D, 4-value | 146.1 | 106.1 | 121.1 |
| Exact quota | 111.5 | 109.6 | 128.7 |
| Contradictory pins | 3.75 | 4.17 | 5.21 |
| Odd cycle, greedy retries | 2.92 | 2.79 | 3.04 |

The count-dominated quota fixture barely changes; early contradictory pins are
slightly slower in this run. The optimizations do not improve every end-to-end
measurement. Greedy retries end in LIMIT, not an UNSAT proof.

Fresh before/after Wasm snapshot runs used the real example models, cached supports,
Node/V8, three warmups and eleven samples; no rendering:

| Model | Baseline reset + solve, ms | Final, ms | Speedup |
| --- | ---: | ---: | ---: |
| Roads, 280 cells | 0.804 | 0.518 | 1.55× |
| Voxels, 700 cells | 0.497 | 0.389 | 1.28× |

Final per-domain snapshot copies still cost about 0.129 ms and 0.278 ms respectively;
bulk solved assignments take about 0.002 ms and 0.001 ms. Wrapper snapshot cost remains
a separate application concern. This is one before/after Node study, not a browser
FPS or mobile performance claim.

Reproduce native timing with:

```sh
scripts/zig build benchmark --release=safe -Dprofile=wfc-count 2> native.jsonl
```

Use the commands in [the original study](./PERFORMANCE.md#reproduce) for WFC/Wasm
measurements, rebuilding the selected artifact first. Qualification runs through
`python3 scripts/qualify.py`; installed consumers through `python3 scripts/ci-consumers.py`.

## Follow-up: repeated solve latency

A later search on `autoresearch/solver-latency` compared against `7185e5b`, which already contains
all three milestones above. The unchanged 42-case native matrix measures reset plus solve, not
model construction or workspace allocation. At `54bb5e1`, paired ReleaseSafe measurements on this
Apple Silicon host gave a normalized geometric mean of 17.2 µs versus the 396.5 µs starting scale
(95.7% lower). This is a synthetic workload result, not an application-wide speedup. A final
verification used the same pinned Zig 0.16.0 compiler in both worktrees.

The largest changes avoid work rather than changing search policy: skip arcs when the target
cardinality exceeds every row's excluded-set size; intersect against the inverse relation row
for singleton supports; reuse deterministic best candidates in unchanged variable blocks; and
avoid repeated phase dispatch. Weighted-degree caching accounts for assignment and undo; random
variable ties keep their original draw order. The size query includes the new caches. Summed
workspace across the matrix grew by about 0.1%; the relative change depends on the model and
its configured trail and frame capacities.

Independent measurements (Wasm and C ABI at `8735378`; asymmetric CSPs at `54bb5e1`):

| Held-out measurement | Observed latency reduction |
| --- | ---: |
| Roads model, Wasm/V8 reset plus solve | 65% |
| Voxels model, Wasm/V8 reset plus solve | 55% |
| Six C ABI workloads, 100 seeds each | 21–60% |
| Three seeded asymmetric CSP families, ReleaseSafe | 50–80% |
| Same asymmetric families, ReleaseFast | 36–72% |

The C ABI runs include weighted draws, exact quotas, contradictory pins and greedy retries.
The generated CSP runs vary domain widths and densities, use both search heuristics and all
three propagation policies, and compare assignments and search counters across two quanta.
The Wasm runs exclude rendering. The full 152-command qualification matrix and the AC3-only
native test passed. Work totals can decrease as primitives are eliminated; work and search
results are still deterministic across quanta within a build.

At `253bc34`, a fresh native run measured 15.9 µs on the same normalized scale. Compared
with the original baseline, the six C ABI cases were 26–71% faster; installed static and shared
C/C++ consumers passed. On a paired Wasm run against `8735378`, this later revision was 26%
slower on roads and 28% faster on voxels. Both were still substantially faster than the original
baseline (56% and 67% lower latency, respectively). The Wasm examples were not used to select
native experiments.

## Quota-heavy follow-up

The `autoresearch/count-latency` branch starts at `1b41ab7`, after the general solver pass. Its
separate native suite covers exact, sparse multiword, overlapping, mixed binary/count,
contradictory, and propagation-only workloads. Each case uses two solver policy configurations
and three seeds. The harness verifies result signatures and search counters against the pinned
baseline, and checks deterministic work and assignments at quanta 1, 23 and 4096.

At `9d80ae1`, a recheck measured a paired geometric mean of 6.6 µs versus 22.1 µs (70% lower).
The original binary-heavy matrix stayed within its regression guard. In an independent 100-seed
run of the existing native WFC benchmark, the exact-quota case took 53% less time than at the
start of the quota pass. Three more holdouts with shuffled overlapping scopes, unequal weights,
and mixed binary constraints improved 17–53% across ReleaseSafe and ReleaseFast. Assignments and
search counters matched the reference. These native holdouts include ctypes and incremental
initialization overhead, but not model construction. Static and shared C/C++ consumers passed.

Count propagators now reclassify only changed members whose domains still straddle the quota
membership set. Bounds stay conservative while unclassified changes cannot make an inequality
tight; the FIFO order is preserved for tasks that could prune. Undo invalidates cached bounds.
Weighted-degree selection also caches scope activity and invalidates the last affected candidate
when a quota changes from active to inactive. Both C and Zig callers continue to obtain the exact
workspace size through the existing query.

## All-solutions enumeration

`fitset_next` resumes a complete search at a solved leaf. The comparison below uses eight
5×5 ternary fixtures with exact row and column quotas per value and 3–12 fixed cells. The
restart baseline partitions on the first differing free square, as in The Missing Coast's
shim, and runs on the same solver core. Both methods include reset and copying assignments.
The timed job ends at exhaustion or the 97th solution (one lookahead for a cap of 96).

Apple M4 Pro, Zig 0.16.0, ReleaseSafe `wfc-count`. These are medians over three runs of the
benchmark; each run collects eleven batches per method. Throughput includes lookahead.

| Fixture | Outcome | Restart µs/job | Continue µs/job | Restart solutions/s | Continue solutions/s |
|---|---|---:|---:|---:|---:|
| balanced-3 | Over cap | 1,255.38 | 169.07 | 77,268 | 573,727 |
| varied-4 | 43 solutions | 775.11 | 76.53 | 55,476 | 561,871 |
| varied-5 | Over cap | 1,029.03 | 161.48 | 94,264 | 600,694 |
| balanced-6 | 85 solutions | 1,178.45 | 150.93 | 72,129 | 563,160 |
| exact-cap-7 | 96 solutions | 1,234.09 | 165.74 | 77,790 | 579,231 |
| unsat-7 | No solutions | 3.49 | 3.54 | 0 | 0 |
| balanced-8 | 6 solutions | 102.20 | 10.44 | 58,706 | 574,988 |
| unique-12 | 1 solution | 11.91 | 2.37 | 83,977 | 421,763 |

Across one job per fixture, average latency went from **698.7 to 92.5 µs** (7.55×), and
throughput from **76,000 to 574,000 solutions/s**. Work fell from 1,440,418 to 214,503
units. These are synthetic fixture results, not end-to-end game timings. Exhausted
solution sets matched; capped runs can return different subsets because their search order differs.

```sh
scripts/zig build benchmark-enumeration --release=safe -Dprofile=wfc-count
```
