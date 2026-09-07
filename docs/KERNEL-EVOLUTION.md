# Kernel evolution

This extension keeps the existing AC-3/MRV defaults and C options layout. New policies are opt-in
flags; their workspace storage is included in the existing size query. WFC uses the same policies.

## Milestones

- [x] Separate selection policy; add dom/wdeg, last-conflict and advisory value hints.
- [x] Separate binary propagation; add validated support residues and AC-4 support counters.
- [x] Qualify policy combinations, reset/backtracking, C/Wasm consumers and footprint.

## Contracts

Constraint weights start at one and increase, saturating at u32 maximum, when their propagation
detects failure. Binary constraints contribute once to weighted degree when both endpoints remain
unassigned; counts contribute when at least two scoped variables remain unassigned. Selection
minimizes domain size / weighted degree, using one for a zero degree and exact integer comparisons.
Weights survive backtracking and greedy retries; reset starts a fresh history.

Last-conflict remembers the most recent decision variable on a failed branch and prefers it when
still unassigned. Hints try a preferred value only while it remains in the domain; they never pin
variables or exclude alternatives. Setting hints replaces the complete hint map transactionally.
Hints survive reset, while failure history does not.

Cached AC-3 validates a remembered support against the current domain before reuse. Residues can
survive backtracking because relations are immutable and each support is rechecked. AC-4 maintains
per-directed-arc support counters and target-domain snapshots; removed target values update their
reverse supports. Counters are rebuilt lazily after backtracking, avoiding a second undo trail.
All initialization, rebuilding, selection and propagation scans inside step are resumable.

This is a batched AC-4 implementation: the existing task queue schedules arcs; per-arc snapshots
identify removed target values, and shared inverse relation bitsets index the counters to decrement.
It does not allocate a separate global list of every support pair. Rebuilding after undo trades
repeated work for bounded memory and simpler restoration. The counter/deletion method follows
[Mohr and Henderson, Arc and Path Consistency Revisited](https://users.cs.utah.edu/~tch/CS4300/resources/AC4.pdf).
It is not a claim that AC-4 is faster for every model or that this engine matches a mature CP solver.

Policy comparisons must distinguish logical fixed points from search order: propagation engines
must preserve solutions, but failure attribution can legitimately change heuristic decisions.
For any fixed policy and seed, quantum sizes must produce identical results and work totals.

## Validation

Use independent exhaustive enumeration on small rectangular, asymmetric, repeated/self and mixed
count models. Exercise all policies with quanta 1 and larger values, complete and greedy modes,
reset/pins/hints, resource exhaustion and cancellation. Add targeted tests proving policy behavior
and support reuse, not merely final satisfiability. Record workspace and artifact costs; keep
historical reports distinct from measurements of this revision.

## Usage

```c
fitset_options options;
fitset_options_default(&options);
options.flags = FITSET_DOM_WDEG | FITSET_LAST_CONFLICT | FITSET_VALUE_HINTS | FITSET_AC4;
/* Query workspace size and initialize the solver with these options. */
fitset_hint hints[] = {{0, 2}};
/* Check the returned status, as for all fallible API calls. */
uint32_t status = fitset_set_hints(solver, hints, 1);
```

```js
const solver = engine.createSolver(model, {
  variableOrder: "dom/wdeg",
  lastConflict: true,
  propagation: "cached", // or "ac3", "ac4"
  hints: [{ variable: 0, value: 2 }],
});
```

The C options struct remains 64 bytes and keeps its original field offsets. Hints use a separate
setter. Existing flags and default deterministic vectors retain their behavior. A build excluding
advanced propagation rejects its flags explicitly, rather than silently selecting another engine.

## Qualification results

- All three feature profiles in Debug, ReleaseSafe, ReleaseSmall and ReleaseFast pass the expanded
  152-command matrix. The policy suite covers 3,840 complete-search/quantum runs per artifact,
  plus greedy attempts with retries; count-enabled builds include mixed count/binary fixtures.
- A separate set-based reference checks 120 rectangular/multiword models against all three
  propagation engines at quanta 1 and 257. Targeted Zig tests exercise cache hits, counter updates,
  failure recovery, reset/pins/hints, exact/short workspace and cancellation in observed phases.
- Static/shared CMake consumers and native C/C++/Go/Java lifecycle fixtures pass. Chromium and
  Firefox workers exercise the new options. Platform builds and available final-link checks pass;
  physical devices, native Windows execution and remaining historical platform gates are not
  newly qualified by these checks.
- The advanced-propagation-free build passes Zig tests and native/browser policy checks.

`scripts/benchmark-kernel.py` records workspace and host fixture timings in
[`kernel-policies.json`](./evidence/kernel-policies.json). These four synthetic fixtures are small;
sub-millisecond timings include allocation and FFI overhead and are not application predictions.
Cached supports reduced work on the dense 65-value compatibility grid and the unsatisfiable clique.
AC-4 took more work and memory on all four fixtures. Lazy rebuilding and processing every lost
support can cost more than finding one surviving support with AC-3. No default policy was changed.

For the dense 5x5 fixture with MRV, measured 64-bit workspace is 401,032 bytes with AC-3,
423,752 with cached supports and 425,032 with AC-4, using the same 16,384 trail/256 frame capacities.
ReleaseSmall `wfc-small` Wasm with all engines included measures 31,511 raw bytes in the recorded
footprint run. See [`footprint.json`](./evidence/footprint.json) for other modes, profiles and complete
browser assets. This is the module size, not total app or runtime memory.
