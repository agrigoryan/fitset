# Kernel evolution

This extension keeps the existing AC-3/MRV defaults and C options layout. New policies are opt-in
flags; their workspace storage is included in the existing size query. WFC uses the same policies.

## Milestones

- [x] Separate selection policy; add dom/wdeg, last-conflict and advisory value hints.
- [x] Separate binary propagation; add validated support residues and AC-4 support counters.
- [ ] Qualify policy combinations, reset/backtracking, C/Wasm consumers and footprint.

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
