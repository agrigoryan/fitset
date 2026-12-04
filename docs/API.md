# API and embedding contract

The installed headers are the C ABI reference; `bindings/web/fitset.d.ts` describes the JS API. ABI major 1, package version 0.1.0, pre-release. Zig source consumers must use 0.16.0. Before 1.0, breaking source/API changes require a migration note and appropriate ABI version change; no stable serialized model format exists.

## Ownership and execution

1. Create a builder with both aligned allocation and release callbacks. Inputs are copied. The callback context must outlive its builders/models; callbacks cannot throw, unwind or reenter the operation.
2. Add positive-sized universes, variables and allowed-pair relations. Variable domains are subsets of their universe; empty domains are valid logical contradictions. Duplicate values/pairs are normalized. Multiple constraints between the same variables are conjoined; self-relations use their diagonal.
3. Compile an independent model, then destroy the builder. Treat the compiled model as immutable. Independent solvers may share it while it remains alive.
4. Initialize options with `fitset_options_default`. Query workspace size/alignment, allocate that block, and initialize a solver inside it. Default complete-search capacities are 65,536 trail entries and 1,024 frames; these reserve roughly 1.6 MiB on this 64-bit implementation before substantial model-dependent storage. Tune capacities explicitly for small jobs. Greedy jobs can request zero trail entries and one frame; propagation-only jobs can request zero of both.
5. Call `fitset_step` with a finite work quantum. The solver performs no allocation, callbacks or I/O in this call. A quantum measures primitive work, not milliseconds. Inspect state after each call and yield to the host scheduler as needed.
6. Read copied assignments only after `SOLVED`; read domain bitsets after initialization, remembering that running domains are provisional. Destroy the solver before freeing its workspace or model. Solver destruction does not free caller memory.

Builders and solvers each have one owner. Never overlap calls on a solver, including reads, cancel and destroy. A native worker checks a host-synchronized cancellation request between quanta. The host must wait for that worker to finish before releasing borrowed memory. Suspending a host between quanta preserves state; app-specific lifetime and result-delivery policy belongs to the host.

## States and limits

| State | Meaning |
|---|---|
| `RUNNING` | More work remains |
| `STABLE` | Propagation fixed point with unresolved variables |
| `SOLVED` | Complete assignment checked against every posted constraint |
| `UNSAT` | Root contradiction or complete search exhaustion; after enumeration, no more solutions |
| `ATTEMPT_FAILED` | Greedy choice failed with no retry allowance |
| `LIMIT_REACHED` | Work, decision or finite retry budget exhausted |
| `RESOURCE_LIMIT` | Trail/frame capacity exhausted |
| `CANCELLED` | Owner cancelled the run between quanta |
| `INTERNAL_ERROR` | Internal final-validation invariant failed |

Limit reasons are `NONE`, `WORK`, `DECISIONS`, `RESTARTS`, `TRAIL`, `FRAMES`. Limits and greedy failures do not prove impossibility. Resource failures retain inspectable state and allow reset/destruction. Work/decision limit zero means unlimited; retry zero means no retries. Quantum zero performs no work. Repeated terminal step consumes zero work; cancel is idempotent for terminal states.

`FITSET_RANDOM_TIES` randomizes MRV ties. `FITSET_WEIGHTED` chooses values using positive integer weights and exact bounded integer draws. Complete mode still explores complementary branches; weights do not exclude low-weight values. This does not promise a particular distribution over completed maps.

`FITSET_DOM_WDEG` selects the smallest domain/weighted-degree ratio instead of MRV. Constraint
weights start at one and increase on propagation failure; only constraints with at least two
unassigned variables contribute. Ties follow `FITSET_RANDOM_TIES`. `FITSET_LAST_CONFLICT` prefers
the last failed branch's decision variable when it is still unassigned. These policies compose.
Failure history survives backtracking and greedy retries, and is cleared by reset.

`FITSET_VALUE_HINTS` reserves one u32 per variable. `fitset_set_hints` copies a replacement map of
`{variable, value}` pairs; an empty map clears it. Variables must be unique and values must belong
to their universe, but need not remain in the current domain. Invalid calls leave previous hints
intact. A hint is tried before weighted/uniform selection only when still allowed; it never pins
a variable or removes the complementary branch. Hints survive reset. The setter is synchronous
preparation work, and must not overlap any call on the solver. Zig exposes `Solver.setHints`;
JavaScript accepts `variableOrder`, `lastConflict`, `valueHints` and `hints` in `createSolver`, and
offers `setHints` afterward. Supplying initial hints automatically reserves their storage.

Binary propagation is selected independently: no propagation flag uses AC-3,
`FITSET_CACHED_SUPPORTS` enables validated support residues, and `FITSET_AC4` selects support
counters. The two flags are mutually exclusive. Zig uses `Options.propagation = .ac3`, `.cached`
or `.ac4`; JavaScript uses `propagation: "ac3" | "cached" | "ac4"`. All three compose with counts,
search modes and heuristics. They reach the same binary-consistency fixed point when propagation
does not fail, but may detect failures in a different order and therefore train different weights.
Work units are reproducible for a fixed policy, not directly comparable CPU instructions across
policies.

The size query includes all extra arrays. Let A be the number of directed binary arcs, S the sum
of their source universe sizes, and W the sum of their target domain word counts. Cached AC-3 adds
S u32 residues and A metadata records. AC-4 adds S u32 counters, W u64 snapshots and A metadata
records. Metadata stores two native-size offsets and a u64 generation; alignment is platform
dependent. Every solver reserves a u64 bitset word per group of up to 64 variables to track
non-singleton domains. Dom/wdeg adds one u32 per binary/count constraint and eight degree-cache
bytes per variable. On models spanning multiple groups,
deterministic variable selection caches one winner per group: two u32 fields for MRV, or three
u32 fields and a u64 for dom/wdeg. Hints add one u32 per variable.
Last-conflict uses constant-size state. For count propagation, workspace includes a bounds
record and two bitsets per count scope. They track still-mixed domains and domains to reclassify.
Undo invalidates the bounds record. Solver header and padding are included in the query.

AC-4 counters and cached supports are populated lazily; no support undo trail is reserved.
Cached supports are checked against the current domain before reuse. A domain expansion retires
the current generation before restored values can use either cache. Every policy can skip binary
revision if the target cardinality alone guarantees a support. If a singleton target does not
already have current AC-4 counters, its inverse relation row gives the support mask. All scans
are incremental inside `step`. Build with `-Dadvanced-propagation=false` to omit the advanced
engines; their flags then return `UNSUPPORTED_FEATURE`. Capability bits
`FITSET_CAP_CACHED_SUPPORTS` and `FITSET_CAP_AC4` advertise their availability. Default builds
include them, but the default runtime policy remains AC-3.

## Enumerating solutions

```c
uint32_t fitset_next(fitset_solver *solver);
```

Use `FITSET_COMPLETE`. Step until `FITSET_SOLVED`, copy the assignment with
`fitset_read_values`, then call `fitset_next` and step again. On `FITSET_OK`, the previous
assignment is no longer readable. The solver becomes `FITSET_RUNNING`, or goes directly to
`FITSET_UNSAT` if the solution did not require a decision. `fitset_next` does not allocate,
call the host, or consume work; restoration and further search run in bounded `fitset_step`
quanta. Calling it in any other state or mode returns `FITSET_BAD_STATE` without changing
state. A null solver returns `FITSET_INVALID_ARGUMENT`.

This walks the remaining branches of the same search, keeping root restrictions, the RNG and
search history. A solution is not counted as a failure. Each assignment is produced exactly
once if the search runs to exhaustion. The order is deterministic for a fixed model, options,
restrictions and seed, regardless of step quantum. It need not match a series of solves with
new restrictions. Counts and all supported propagation policies can be used.

Work and decision limits, metrics, and workspace capacities apply to the whole run. They do
not reset between solutions. `FITSET_UNSAT` means enumeration is complete, including an empty
list if nothing was found. `FITSET_LIMIT_REACHED` (for example, `FITSET_REASON_WORK`),
`FITSET_RESOURCE_LIMIT`, and cancellation leave the list incomplete. To distinguish exactly N
solutions from more than N, keep the first N and request one more: another `SOLVED` proves the
cap was exceeded, `UNSAT` proves completeness, and a limit or cancellation is inconclusive.
Use `fitset_reset` to start a fresh enumeration with a fresh budget.

`FITSET_CAP_ENUMERATION` (mask `0x20`) advertises the new symbol in every profile; ABI major 1 and
existing struct layouts are unchanged. Zig exposes `Solver.next()` and JavaScript exposes
`Fitset.next(solver)` with the same lifecycle.

## Preparation, reset and queries

Model construction, WFC compilation, workspace allocation, reset input validation/copy, output copying and destruction are synchronous preparation/host operations. Use workers/loading paths for large inputs. Step includes resumable domain initialization, root restrictions, queue work, propagation, selection, restoration/restarts and final validation.

Reserve `restriction_capacity` and `value_capacity` in options before initialization. Reset replaces all root restrictions, seed and run counters. Each restriction identifies one variable and a span in a flat values array. Duplicate variables are invalid; duplicate values normalize to a set; an empty value subset makes that variable impossible. An empty restriction list removes all runtime pins. Reset restrictions intersect compiled domains; they cannot restore values excluded by the compiled model. Invalid or oversized reset inputs leave the previous run unchanged. Reset inputs must not alias the workspace.

Output capacities count elements, not bytes. A short buffer returns `BUFFER_TOO_SMALL` and the required length without partial output. Null pointers are permitted for zero-length inputs and supported size queries; nonempty inputs require valid, aligned, addressable memory. Unknown IDs, flags, ABI versions and modes are errors. Constructors null unpublished output handles on failure. An options prefix must contain at least the size/version fields; omitted trailing fields use defaults. Reserved fields must be zero.

`fitset_model_bytes` reports requested live allocation bytes, including the C handle and WFC mapping, excluding allocator bookkeeping/granularity. It scans metadata without allocation; query during preparation. Workspace size includes the solver header and reserved capacities. Metrics expose work, decisions, failures, retries and trail peak. Detailed phase cursors are internal Zig state, not stable C diagnostics.

## WFC and profiles

| Profile | Included capability |
|---|---|
| `core` | Generic binary finite-domain CSP |
| `wfc-small` | Core plus authored 2D/3D tile compilation |
| `wfc-count` | WFC plus generic count bounds and quotas |

All profiles expose the same named C functions; disabled features return `UNSUPPORTED_FEATURE`, with implementations removed at compile time. Query capability bits before feature use.

WFC variables are cells, values are concrete variants, and neighbor compatibility is a generic binary relation. Cell index is `x + width * (y + height * z)`. Directions in socket arrays are `+x,-x,+y,-y,+z,-z`. Adjacency rules specify the positive axis; inverse traversal uses transposed supports. Missing outside neighbors impose no constraint. Periodic axes wrap, including genuine self-constraints at length one. Border conditions and forbidden subsets use root restrictions.

C and JS callers supply explicit variants and retrieve/map tile and rotation IDs. Zig authoring helpers additionally expand validated proper orthogonal rotations with explicit per-variant or preserved-total integer weights. Count quotas apply to variant IDs in an explicit cell scope; include every relevant rotation when counting a base tile. See `examples/quota.mjs`. Overlapping sample extraction, connectivity, entropy selection and incremental repair remain follow-on scope. AC-4 and cached supports are now available through the generic solver options.

## Browser and failure boundaries

`zig build wasm` installs `fitset.wasm`, `fitset.mjs`, `worker.mjs` and development-only `fitset.d.ts` together. Runtime assets have no external imports or package dependencies. The fixed module has 16 MiB linear memory, including a 1 MiB stack and an 8 MiB heap starting after static/stack storage. The separate growth artifact allows a 32 MiB heap within 64 MiB linear memory. The reusable allocator uses 256-byte blocks; small-allocation overhead is visible in practical capacity limits.

JS inputs/results are copied. Handles are instance-bound, seeds/counters support BigInt, and views are refreshed after calls that may grow memory. Wrapper staging allocations are outside the allocation-free core `step` contract. Dispose dependent solvers before models, or dispose the instance. Workers acknowledge final disposal, schedule work through tasks, throttle progress and attach increasing revision IDs to results.

Expected invalid input, OOM and capacity failures are recoverable errors. An internal Zig panic traps without logging/unwinding. A Wasm trap invalidates the entire wrapper instance; cleanup never reenters its allocator. Create a fresh instance afterward. Arbitrary bad pointers, dangling objects and data races violate the C contract; no recovery promise applies to them.
