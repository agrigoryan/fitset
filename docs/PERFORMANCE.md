# Performance study — 2026-09-07

Historical prototype study. Subsequent implementation and fresh comparisons:
[optimization results](./OPTIMIZATION-RESULTS.md).

Directed arc scheduling is the best first optimization: less queue work, less model
memory, and no new solver state. A small AC4 counter mask also looks worthwhile.
Keep MRV and AC3 as defaults. Selection data structures need a separate evaluation.

These are **independent prototypes**, measured in temporary source copies. Production
`src/` is unchanged. The patches below are experiments, not qualified release changes;
their gains must not be multiplied together.

## Measurement conditions

- Apple M4 Pro, macOS 26.5, Zig 0.16.0, ReleaseSafe, baseline CPU, `wfc-count` profile.
- Source baseline: `22cca0d6abc800da3bcee8f495b5a7a186ec3fc1`. Source hashes and all
  comparisons: [summary.json](./evidence/performance-2026-09-07/summary.json).
- Native benchmark: seven fixtures × MRV or dom/wdeg with last-conflict × AC3,
  cached supports or AC4. Models share their universe and relation, as WFC grids do.
- Workspace reused; reset and complete solve timed together, including incremental
  initialization and final solver validation. Model construction, workspace allocation,
  external validation and output copying excluded. Seed 42; quantum 4096; fixed limits
  of 2048 frames, 65536 trail entries and 100 million work units.
- Two sequential passes per variant; eight warmups, then eleven batched samples per
  pass. Batch sizes adapt toward 2 ms, capped at 128 solves. Tables use the median of
  the two pass medians. Runs were not interleaved or randomized; small differences
  may be machine noise, not reliable improvements. No confidence intervals claimed.
- A separate `step(1)` pass counts phases and checks matching work, decisions,
  failures and result against quantum 4096. **Phase counts measure work units, not
  CPU-time percentages.** No sampling profiler was used.

This is a desktop study with mostly easy, low-conflict fixtures and one unsatisfiable
clique. It does not establish mobile thermal behavior, browser frame rates, hard
real-time bounds, or rankings on difficult CSP search. ReleaseFast/Small performance
and mobile/Wasm prototype performance were not measured.

## Native baseline

Median microseconds, MRV:

| Fixture | AC3 | Cached supports | AC4 |
| --- | ---: | ---: | ---: |
| Checkerboard, 16×16, 2 values | 59.3 | 74.1 | 113.2 |
| Dense inequality, 5×5, 65 values | 167.2 | 181.2 | 1445.0 |
| Equality chain, 32 variables, 130 values | 205.3 | 274.7 | 481.8 |
| Unsatisfiable 5-clique, 4 colors | 31.5 | 27.4 | 57.4 |
| Unconstrained relation, 16×16, 8 values | 320.5 | 379.9 | 643.2 |
| Unconstrained relation, 32×32, 8 values | 3181.0 | 3409.4 | 4465.7 |
| Inequality grid, 32×32, 8 values | 4034.5 | 3997.6 | 5245.9 |

Cached supports help the clique but do not consistently win. AC4 initialization
and deletion bookkeeping outweigh its benefits here. These results support keeping
the existing defaults; they do not establish that AC4 cannot win on other models.

Dom/wdeg with last-conflict takes roughly 12.7–14.8 ms on the two 32×32 low-conflict
grids, versus 3.2–4.0 ms for MRV/AC3. Degree scans cost work without avoiding failed
branches on those fixtures. Reserve the stronger heuristic for workloads where its
search reduction pays for that bookkeeping; this study does not isolate last-conflict
or value-hint effects.

## Small optimization candidates

### 1. Schedule only arcs whose support domain changed

The compiled incidence list currently associates both directed arcs of a binary
constraint with both endpoints. If `Y` shrinks, only `X ← Y` needs revising; shrinking
`X` does not invalidate the surviving values' support in unchanged `Y`.

The [directed-incidence patch](./evidence/performance-2026-09-07/directed-incidence.patch)
stores the appropriate directed arc at each endpoint. Dom/wdeg's incidence scan
then visits that one entry instead of filtering duplicated directions. Initial
queue seeding still covers every arc; self-constraints retain both entries.

| Fixture | Baseline AC3/MRV, µs | Prototype, µs | Speedup |
| --- | ---: | ---: | ---: |
| Checkerboard 16×16 | 59.3 | 50.3 | 1.18× |
| Dense 65-value grid | 167.2 | 99.1 | 1.69× |
| Equality 130-value chain | 205.3 | 161.2 | 1.27× |
| Unsatisfiable clique | 31.5 | 20.3 | 1.55× |
| Open 16×16 | 320.5 | 278.2 | 1.15× |
| Open 32×32 | 3181.0 | 2964.5 | 1.07× |
| Color 32×32 | 4034.5 | 3325.4 | 1.21× |

Complexity: low; fewer entries and less filtering, no extra state or step-time
allocation. Saves 8 model bytes per non-self binary constraint: 15.5 KiB on a
32×32 orthogonal grid. Workspace size is unchanged. Queue order, work counts and
possibly conflict-driven search paths change; preserve quantum determinism rather
than assuming old traces remain identical.

### 2. Skip AC4 counter updates for absent source values

The [live-counters patch](./evidence/performance-2026-09-07/live-counters.patch)
intersects a reverse-support word with the current source domain before enumerating
counter updates. One extra bitwise AND; no new storage. An absent source value cannot
return during the same propagation generation; undo invalidates and rebuilds counters.

On the dense 65-value fixture, AC4 drops from **1445.0 to 868.4 µs (1.66×)** and work
from 414251 to 252931. Other AC4 fixtures show much smaller differences, approximately
1.03–1.12×. It still trails AC3 on every measured fixture. The critical invariant for
adoption: every domain expansion must invalidate these partially stale counters.

### 3. Jump over cleared domain bits

The [active-values patch](./evidence/performance-2026-09-07/active-values.patch)
uses a masked word and trailing-zero count to find the next present value during
AC3/cached revision. Empty words consume one bounded work unit each; no unbounded
scan is introduced.

AC3/MRV speedups: 1.17× on the dense 65-value fixture, 1.16× on the 130-value chain,
1.26× on the clique, and 1.10–1.15× on open/color grids. The two-value checkerboard
slows from 59.3 to 61.5 µs in the aggregate. Complexity is low, but the extra operations
do not always pay off. Evaluate a small-domain fast path before adopting universally.

## Larger optimization to defer

On the open 32×32 grid, selection accounts for 83.0% of work units; 524800 of its
1050625 selection visits inspect already-assigned variables. Selection is 69.5% of
work on the color grid. Repeated full scans are a clear scaling concern.

An active-variable list or priority structure could reduce that work. It also needs
correct undo/reset behavior, deterministic tie handling, random selection semantics,
and extra bounded workspace. Entropy and dom/wdeg require different key updates.
Profile representative game models before adding this machinery. First adopt and
remeasure the simpler propagation changes; do not start with a general indexed heap.

## WFC through the C ABI

The existing runtime benchmark was rerun: six fixtures, 100 seeds each, quantum 257.
These host-observed solve times include ctypes overhead and incremental initialization
and validation; preparation, allocation and copying are measured separately.

| Fixture | Median, µs | p95, µs | Outcome |
| --- | ---: | ---: | --- |
| Checkerboard 16×16 | 109.5 | 116.8 | SOLVED |
| Dense 8-value | 110.0 | 116.9 | SOLVED |
| 3D, 4-value | 146.1 | 157.0 | SOLVED |
| Exact quota | 111.5 | 124.7 | SOLVED |
| Contradictory pins | 3.75 | 4.75 | UNSAT |
| Odd cycle, greedy | 2.92 | 3.12 | LIMIT after retries |

Greedy exhaustion is not an UNSAT proof. Raw samples and preparation/memory metrics:
[runtime.csv](./evidence/runtime.csv), [runtime.json](./evidence/runtime.json).
The older small-fixture policy benchmark was also rerun:
[kernel-policies.json](./evidence/kernel-policies.json). Its allocation and Python
overhead differ from the native benchmark; do not compare the absolute times directly.

## Wasm wrapper cost

The actual roads and voxel example models, Node 26.8.1/V8, ReleaseSafe Wasm, cached
supports, three warmups and eleven samples:

| Model | Reset + solve, ms | Copy every domain, ms | Bulk assignment copy, ms |
| --- | ---: | ---: | ---: |
| Roads, 280 cells | 0.742 | 0.139 | 0.0019 |
| Voxels, 700 cells | 0.477 | 0.288 | 0.0012 |

These snapshots were taken after SOLVED. Use the existing bulk `values()` API for
finished output; copy domains only when the visualization needs them. While RUNNING,
throttle domain snapshots independently of solve quanta. A bulk domain API is a later
option if measured wrapper overhead warrants it. No rendering or actual browser
frame rate was measured. [Raw evidence](./evidence/performance-2026-09-07/web-snapshots.json).

## Validation and adoption order

Each prototype separately passed ReleaseSafe Zig unit tests and the existing
`semantic.py`, `propagation.py`, `policies.py`, `counts.py` and `wfc.py` suites:
random enumeration oracles, rectangular/multiword propagation fixed points,
policy/quantum determinism, mixed counts and WFC topology checks. The benchmark
also checked expected terminal states and equal work across quanta 1 and 4096.

Recommended order:

1. Directed incidence, with focused asymmetric/self-edge and degree-count regressions.
2. AC4 live-counter mask, with explicit remove/undo/rebuild regression coverage.
3. Remeasure both together across real WFC models and multiple seeds.
4. Consider value bit scans only if their tiny-domain cost can be avoided simply.
5. Pursue selection indexing only after CPU profiling on a target application.

Before merging kernel changes, run the existing complete profile/mode, C ABI and
Wasm qualification gates. The prototype checks above are not a substitute for those
gates. No ABI change or new dependency is needed for the first three candidates.

## Reproduce

From the repository root; run timing commands serially on an otherwise quiet machine:

```sh
scripts/zig build benchmark --release=safe -Dprofile=wfc-count 2> native.jsonl
scripts/zig build wasm --release=safe -Dprofile=wfc-count
node bench/web-snapshots.mjs > web-snapshots.json
scripts/zig build --release=safe -Dprofile=wfc-count -Dshared=true --prefix zig-out/performance
FITSET_LIBRARY="$PWD/zig-out/performance/lib/libfitset.dylib" python3 scripts/benchmark-kernel.py
FITSET_LIBRARY="$PWD/zig-out/performance/lib/libfitset.dylib" python3 scripts/benchmark.py
```

Use the appropriate shared-library filename on other hosts. Native timing JSONL is
written to stderr; check the command exit status before parsing. The native benchmark
also supports `-Dadvanced-propagation=false`, skipping excluded engines. The Wasm
snapshot benchmark needs the count-enabled profile and advanced propagation enabled;
`FITSET_WASM` can select a different artifact. It imports the example fixtures.

To reproduce a prototype, use a separate checkout containing these benchmark files,
apply **one** saved patch, and rerun the same native command. Recorded prototypes
used standalone temporary build graphs with the same baseline CPU, optimization and
feature configuration. Preserve the unmodified baseline for comparison. Raw native
JSONL files retain each pass's median, minimum, maximum, workspace and phase counts;
individual batched sample durations are not retained.
