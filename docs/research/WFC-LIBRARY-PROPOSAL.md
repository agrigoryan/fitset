# Proposal: an embeddable WFC library on a small CSP core

6 September 2026 · Evaluation and proposed scope; no implementation or language decision committed.

**Recommendation: build a small finite-domain constraint solver whose first application is WFC.** Expose variables, domains and constraints in the core. Provide tiles, sockets, patterns and grids through a separate modeling layer. Optimize the core for repeated binary relations, the main workload of tiled and overlapping WFC.

This gives the library useful semantics beyond tile generation while keeping the initial solver deliberately limited. It would support enumerated finite domains, adjacency relations and selected global constraints. Scheduling, general integer arithmetic, optimization and SAT clause learning would be separate future investments.

## Architecture choices

| Approach | Benefit | Cost / limitation | Assessment |
|---|---|---|---|
| Wrap an existing WFC library in CSP terminology | Fastest route to a small artifact | Renaming cells and tiles does not create arbitrary constraint scopes, domain types or extensible propagation | Useful if adjacency-only scope is sufficient |
| Build WFC directly, with a few extra constraints | Tight control over code and data | Easy to couple every new constraint to grid internals; reuse outside synthesis becomes harder | Viable, but less aligned with the requested semantics |
| **Build a small CSP core, then a WFC modeling layer** | Shared solving machinery; explicit semantics; selectable features | We own propagation correctness, search restoration and runtime control | **Best fit for this project** |
| Build WFC over Gecode/Pumpkin/CP-SAT | Reuse mature or existing solver capabilities | Dependency and integration costs; less control over step granularity and footprint | Retain as optional comparison/export paths |

The conceptual decomposition is established: DeBroglie translates tiles and overlapping patterns into adjacency problems, stores domains separately, and supports additional constraints. Its documentation also identifies design difficulties around abstractions and state restoration. This is evidence that the approach works, not a recommendation to copy its entire architecture. [DeBroglie internals](https://boristhebrave.github.io/DeBroglie/articles/developing.html).

## What the core would mean

| Concept | Proposed contract |
|---|---|
| Value | An opaque finite identifier. An ID of 7 has no implicit arithmetic relationship to ID 8 |
| Domain | Explicit finite set of allowable values; variables may start with different sets |
| Variable | An ID plus its domain; no required position, mesh or game object |
| Constraint | Relation over an explicit scope of variables, with defined satisfaction semantics |
| Binary relation | Reusable allowed-pairs table, referenced by many constraints |
| Compiled model | Immutable variables, initial domains, relations and constraint definitions |
| Solver instance | Mutable domains, propagation queue, trail, search decisions, RNG and budgets |
| Solution | Assignment checked against every enabled constraint |

Relations must declare compatible value universes and preserve direction: a relation from X to Y need not be symmetric. Internally, forward and reverse support representations allow propagation in both directions. Never duplicate an entire compatibility table for each grid edge.

For example, a dungeon model could contain a variable for each location, values for wall/floor/door, binary neighbor relations, pins for entrances, and a count bound for treasures. The same core could solve a graph-coloring model using node variables and inequality constraints. This is meaningful CSP reuse with a small constraint vocabulary.

The WFC layer would compile:

- Authored tiles and rotations into value IDs.
- Sockets or explicit neighbor rules into binary relations.
- A grid or topology into variable pairs referencing those relations.
- Pins and forbidden regions into initial domain restrictions.
- Sampled overlapping patterns into values with overlap-compatible relations.

Overlapping WFC needs special care: internal pattern variables and output tiles are different objects. A constraint counting output treasures must count output positions, not every treasure occurrence across overlapping patterns. Begin with authored tiled synthesis; add the pattern/output mapping as an explicit later feature. [DeBroglie’s tile-to-pattern mapping](https://boristhebrave.github.io/DeBroglie/articles/developing.html).

## Package boundaries

```mermaid
flowchart TD
  Host[Game or application] --> ABI[C ABI / language bindings]
  ABI --> WFC[WFC modeling layer]
  ABI --> Core[Finite-domain CSP core]
  WFC --> Core
  Prep[Optional sample / tile preparation tools] --> WFC
  Core --> Binary[Binary table propagation]
  Core --> Search[Search and reversible state]
  Core --> Globals[Optional count / connectivity constraints]
```

Keep image codecs, file I/O, JSON, engine SDKs, GUI, threads and logging outside the required runtime. The core accepts already-decoded IDs and arrays. A content-preparation tool can create reusable rule data offline; runtime compilation remains available for applications that need it.

The lower core should know constraint dependencies, so a domain change schedules affected propagators. Start with variable-level notifications; add fine-grained removal events only where measurements justify them. DeBroglie’s documented custom-constraint interface checks constraints after steps without knowing their cell scopes; we can choose a more explicit dependency model. [Custom constraint execution](https://boristhebrave.github.io/DeBroglie/articles/developing.html).

## Algorithms and heuristics

These are separate axes. Changing a cell-selection heuristic is not adding an independent solving algorithm.

| Axis | Initial choice | Later option |
|---|---|---|
| Propagation | **AC-3-style directed-arc revision with support bitsets** | AC-4 support counters; sparse-table representations where beneficial |
| Search | **Maintaining arc consistency with chronological backtracking** | Conflict-directed methods after workload evidence |
| Fast generation mode | Greedy weighted choices with bounded restarts | Local repair policies |
| Variable order | Minimum remaining values; stable or seeded tie breaking | Weighted entropy; user priorities; degree tie breaking |
| Value order | Positive integer weights or uniform selection | Least-constraining-value selection |
| Inspection | Propagation-only operation | Richer explanations and visualization |

In the initial propagator, a value remains possible if its allowed-neighbor bitset intersects the other variable’s current domain. Domain changes enqueue affected arcs until a fixed point. Shared relation data and contiguous domains avoid object allocation per value or constraint pair.

AC-4 can avoid repeated support searches, but its state and restoration requirements are substantial. The original WFC implementation maintains counters for each cell, pattern and direction. Treat the two propagators as options to measure against sparse/dense rules and backtracking workloads; neither is universally preferable. [Original WFC core](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/Model.cs).

Use an explicit search stack and reversible trail. Restore domains and all derived mutable state after backtracking; recomputation is acceptable for some caches if simpler. Complete search must eventually consider every remaining value, even if its selection weight is very small. Weights affect order; explicit domain restrictions express prohibition.

Only exhausted complete search or a sound contradiction proof may return `UNSAT`. A greedy attempt can return `ATTEMPT_FAILED`; retry exhaustion returns a limit result. Other outcomes include `SOLVED`, `IN_PROGRESS`, `CANCELLED`, `RESOURCE_LIMIT` and `INVALID_MODEL`. A paused domain state is not a valid complete output.

## Memory: the consequential design tradeoff

Illustrative dense 3D model: 64 × 64 × 16 cells, 256 values, six neighbor directions.

| Structure | Calculation | Raw storage |
|---|---|---:|
| Domain bitsets | 65,536 × 256 bits | **2 MiB** |
| Dense per-cell/value/direction support counters, 32-bit | 65,536 × 256 × 6 × 4 bytes | **384 MiB** |
| Six shared dense directional compatibility tables | 6 × 256 × 256 bits | **48 KiB** |

These are calculated storage examples, not measured totals for an implementation. Boundaries, counter widths and sparse layouts change the result. Queues, topology, trail, search stack, weights and metadata add memory. A bitset-based AC-3 implementation can avoid the illustrated counter array, with potentially more propagation work. Its trail can still become large.

Design for a caller-selected working-memory cap. Model preparation should estimate required fixed storage with checked arithmetic; dynamic search storage must remain bounded. On trail or queue exhaustion, return a resource-limit status while preserving a documented valid state. Proving a small binary is easier than guaranteeing small peak search memory.

## C or Rust?

| Criterion | C17 | Rust |
|---|---|---|
| Integration | Direct C ABI; straightforward source vendoring | Export C ABI; ship `staticlib` or `cdylib` |
| Memory discipline | Explicit allocator/arena use; allocation failure can be handled throughout | Ownership helps internal correctness; deliberate allocation/error policy still required |
| Small deployment | Minimal language runtime; final size still depends on features/toolchain | Small native/Wasm output feasible; panic, formatting, dependencies and code generation affect size |
| Maintenance | Manual memory and state-lifetime audits | Stronger compiler checks; FFI and shared mutable state remain engineering work |
| Consumer build | C toolchain | Rust toolchain for source builds; prebuilt artifacts avoid that requirement |

**Tentative preference: C17 for this particular small, easily vendored embedding library.** Choose a normal public header plus a few implementation units; a single-header distribution can be generated later if useful. This preference follows the stated integration priorities, not a claim that Rust cannot meet the footprint target.

Rust is a credible alternative if ownership checking and a native Rust API carry more weight. Use a thin unsafe FFI boundary, opaque handles and concrete internal representations. `no_std + alloc` is a possible portability boundary, not an allocation-free guarantee. Rust officially supports native library artifact forms; unwinding across the foreign boundary needs an explicit policy. [Rust linkage](https://doc.rust-lang.org/reference/linkage.html), [FFI guidance](https://doc.rust-lang.org/nomicon/ffi.html).

Recoverable allocation failure must cover every allocation path. Rust’s `try_reserve` supports fallible reservation, but ordinary allocation and panic-abort behavior cannot simply be relabeled as an error-returning API. Preallocation or bounded arenas simplify either language’s search-time behavior. [Rust fallible reservation](https://doc.rust-lang.org/alloc/vec/struct.Vec.html#method.try_reserve).

Do not maintain independent C and Rust solver implementations. Pick one core and bind it.

## Embedding contract

Proposed requirements:

- Opaque handles and explicit destruction; fixed-width IDs; checked buffer lengths.
- Immutable compiled model shareable across independent solver instances; each solver has its own RNG and mutable state.
- Caller-owned output buffers and bulk operations. No callback across FFI for every value removal.
- No mandatory global initialization, signal handlers, internal worker pool or background activity.
- Resumable work measured in internal operations, including propagation, variable selection and backtracking. Checking time only between cell collapses is too coarse.
- Cancellation observed at documented checkpoints. Operation budgets support cooperative scheduling, without promising a hard real-time deadline across allocation or host scheduling.
- State lifetime rules for borrowed buffers; default model construction should copy caller data unless ownership transfer is explicit.

A resumable core also fits browser workers without requiring an asynchronous transformation of an unbounded solve call. Browser bindings still need Wasm memory marshalling and lifetime handling. Threading can be added by the host around independent solver instances. [Emscripten C/JavaScript interoperability](https://emscripten.org/docs/porting/connecting_cpp_and_javascript/Interacting-with-code.html).

Reproducibility should initially mean identical results for a pinned library version, options, model ordering and deterministic execution mode. Specify the PRNG and stable tie breaking. Integer weights plus MRV simplify this contract. Floating-point entropy introduces another cross-platform consistency concern; make it optional and validate it before promising bit-identical outputs.

Edits that only remove possibilities can propagate forward. Unpinning or expanding domains requires restoration/recomputation; simply adding a bit back is insufficient. Initial edit behavior should rebuild solver state from the immutable model plus current pins. Preserving as much of the previous output as possible is a distinct later repair feature.

## Proposed release scope

| Stage | Deliverable | Evidence required |
|---|---|---|
| **Core feasibility prototype** | Finite domains, shared binary tables, graph scopes, bitset propagation, trail/backtracking, explicit statuses, C ABI | Exhaustive small-instance comparison; valid UNSAT claims; bounded-memory behavior; minimal host size |
| **First WFC release** | Authored 2D/3D tiles, rotations, explicit adjacency/sockets, pins, positive weights, stepped execution, bounded greedy retries and complete search | Representative tile sets; pause/resume equivalence; cancellation and native/Wasm integration |
| **Additional constraints** | Count bounds over explicit scopes; equality/inequality helpers | Propagation and backtracking correctness; specified value-membership semantics |
| **Synthesis extensions** | Overlapping samples, optional AC-4, connectivity | Pattern/output mapping; memory/time comparison; precise movement semantics |
| **Later integration** | Repair, engine tooling, diagnostics, serialization, optional solver adapters | Demonstrated product demand and measured cost |

If exact tile quotas are essential for the first product, move count bounds into the first release. Connectivity deserves its own design: which values permit movement, whether connections are directed, which terminals must connect, and whether all walkable cells or only selected terminals belong to one component. A final validator is simple but may cause many retries; a propagating connectivity constraint requires more work.

Keep arbitrary public custom-propagator callbacks out of the first stable ABI. Establish a narrow internal interface first, including scope subscriptions, pruning, restoration and final satisfaction checks. Built-in constraints and generic binary tables provide extension points without freezing an unsafe or expensive plugin contract prematurely.

## Footprint targets and go/no-go checks

The earlier local libwfc probe added **18,400 bytes** to one minimal macOS ARM64 executable. It omitted several proposed capabilities, so it is an existence proof for a small WFC implementation, not a forecast for this design. [Measured sizes and exclusions](./GAMEDEV-ADOPTION-AND-SIZE-RESEARCH.md).

Suggested starting acceptance budgets, **proposals rather than estimates**:

- Default core + authored-tile runtime: **at most 128 KiB added stripped native code/file footprint** in an agreed minimal static host, per architecture.
- Same feature profile: **at most 256 KiB raw Wasm**, with compressed transfer and required JS reported separately.
- No mandatory third-party runtime dependencies; include any statically linked runtime code in the measured delta.
- Separate optional-profile size reports for sample preparation, AC-4 and global constraints.

Use equal feature sets and the same exported surface when comparing languages/builds. Record compiler, optimization, LTO, stripping and baseline host; measure final linked artifacts, not source or archive size. Rust and Emscripten both expose size-related build controls, whose effects require actual measurement. [Cargo profiles](https://doc.rust-lang.org/cargo/reference/profiles.html), [Emscripten optimization](https://emscripten.org/docs/optimizing/Optimizing-Code.html).

Correctness checks matter as much as footprint: compare tiny models against exhaustive enumeration; verify propagation never deletes a value used by a real solution; check every returned assignment; compare uninterrupted and paused runs; test restoration, unsatisfiable instances and allocation exhaustion. Test an actual browser and mobile target before claiming those platforms supported. Measure median and tail solve time, peak memory, retries and output diversity on real tile sets.

The main risk is expansion into a full general-purpose solver. Keep the generic semantics, but grow the constraint catalog only when a WFC/game workload justifies it. Reconsider an existing solver backend if arithmetic-heavy or optimization-heavy models become the dominant use case.
