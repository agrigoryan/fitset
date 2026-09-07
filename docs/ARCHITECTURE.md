# Fitset: Zig CSP + WFC architectural technical design

Status: v0.1 implementation present; local qualification recorded in [evidence/STATUS.md](./evidence/STATUS.md). Physical-device, Safari and Windows execution gates remain open.
This standalone Zig design is the active implementation specification. Earlier language evaluations are background only.
Project name: **Fitset**. Existing `csp` API/module identifiers below are draft labels; finalize public spelling in M0.
Date: 2026-09-06. Audience: library implementers and native/browser binding authors.
TDD means technical design document; verification is specified in [VALIDATION.md](./VALIDATION.md).

## 1. Decisions and scope

The user-selected direction is **Zig, a generic finite-domain CSP core, and WFC built on that core**, for desktop/mobile applications and games, including browser Wasm. Keep a public C ABI for foreign consumers. The language choice favors lower implementation and maintenance cost through standard utilities, typed generics, explicit allocation and error handling. It does not mandate any particular container or allocator, or claim a speed/size advantage over C17.

Initial compiler baseline: Zig 0.16.0, pinned exactly with distribution checksums when builds are introduced. Upgrades are deliberate changes with regression and packaging qualification. Standard-library and build API changes are a maintenance cost; source compatibility with arbitrary Zig releases is not promised. [Zig 0.16.0 release notes](https://ziglang.org/download/0.16.0/release-notes.html).

| ID | Decision |
|---|---|
| D01 | One Zig implementation; public C ABI; static/shared native builds and a Zig source module |
| D02 | Generic enumerated domains, variables and scoped constraints; the core has no grid or asset concepts |
| D03 | WFC compiles topology and compatibility into the same core model; no second solving engine |
| D04 | Shared binary tables with bitset-based arc revision; optional count constraints |
| D05 | Explicit-stack chronological backtracking; greedy/retry and propagation-only modes |
| D06 | Immutable compiled models; independent, single-owner mutable solver instances |
| D07 | Caller-provided solver workspace; no allocation or host callbacks in solver stepping |
| D08 | Resumable internal work, with cooperative host scheduling and cancellation |
| D09 | Direct Zig wasm32-freestanding build, ES-module wrapper and worker adapter; no required Wasm threads |
| D10 | Stable integer execution mode; defined RNG; no floating-point dependency in the baseline |
| D11 | Zig standard utilities preferred where suitable; data layout and allocation strategy chosen per subsystem |
| D12 | Pinned Zig build; C headers and prebuilt packages isolate foreign consumers from Zig source/toolchain changes |

The first release is a useful finite-domain solver and authored-tile generator. General linear arithmetic, optimization, scheduling, SAT learning, arbitrary public propagator plugins, overlapping-sample extraction, connectivity propagation, output repair and stable on-disk model serialization are later capabilities. Their omission is explicit; unsupported constraints must be rejected, never silently dropped.

## 2. Requirements

| ID | Requirement |
|---|---|
| R01 | Solve arbitrary finite variable graphs with reusable binary relations and differing domains |
| R02 | Return only validated solutions; distinguish proof of infeasibility from failed/limited search |
| R03 | Generate authored 2D/3D tile assignments with rotations, compatibility, weights and pins |
| R04 | Add optional count bounds over explicit variable scopes |
| R05 | Bound solver storage; handle valid allocation/capacity failures without aborting the process |
| R06 | Pause/resume inside expensive solver phases; expose consumed work and explicit state |
| R07 | Have no mandatory engine, file, network, logging, threading, managed runtime or third-party library dependency |
| R08 | Provide documented C ABI ownership, error and concurrency contracts |
| R09 | Package and verify Windows/macOS/Linux, Android/iOS and browser Wasm consumers |
| R10 | Reproduce deterministic-mode results across supported targets for a pinned release and inputs |
| R11 | Measure final artifact footprint and representative runtime memory/latency |
| R12 | Compile optional constraint families out, with runtime capability discovery |

## 3. Layers and dependency direction

```mermaid
flowchart TD
    Native[Native host / language wrapper] --> ABI[C ABI adapter]
    Web[JS wrapper / worker adapter] --> Bridge[Wasm ABI adapter]
    ZigHost[Zig host] --> WFC[WFC module]
    ZigHost --> Core[CSP core module]
    ABI --> WFC
    ABI --> Core
    Bridge --> WFC
    Bridge --> Core
    WFC --> Core
    Core --> Model[Immutable compiled model]
    Core --> Solver[Solver workspace and state machine]
    Solver --> Model
    Solver --> Prop[Binary / optional count propagation]
    Solver --> Search[Search, trail and selection policies]
```

Proposed source boundaries (not files implemented by this design):

| Boundary | Responsibility |
|---|---|
| `build.zig`, `build.zig.zon` | Modules, feature options, artifacts, test and install steps |
| `src/core/` | Model construction, domains, binary/count propagation, scheduling, trail, search and RNG |
| `src/wfc/` | Rules, topology, tile variants and output mapping |
| `src/abi/` | C-compatible types, checked conversion, allocator adapter and exported functions |
| `include/csp.h`, `include/csp_wfc.h` | Reviewed C consumer contract |
| `src/wasm/`, `bindings/web/` | Linear-memory allocation/ABI bridge, JS ownership and worker scheduling |
| `tests/`, `examples/` | Independent oracles and real consumer fixtures |

Files stay below 700 lines. Core imports neither WFC nor ABI adapters. WFC calls the same internal core API as the C adapter; it need not cross FFI internally. Do not implement a second solver in any binding.

Build modules: `csp_core` and `csp_wfc`. Native delivery: core-only and combined WFC artifacts, each self-contained for its advertised exports, with clear mutually exclusive link instructions. Do not link both copies of the core into one host. Optional shared builds use explicit export allowlists. Zig source consumers import modules directly; their source API is versioned separately from the C ABI.

Standard containers, bit operations and algorithms are available implementation tools. Choose them against capacity, lifetime and access-pattern requirements. `MultiArrayList`, arenas and pools are examples, not architectural requirements. Keep useful standard APIs visible internally; add wrappers only for a domain invariant or shared policy. Compile-time feature selection must remove disabled implementations without duplicating the solver for every runtime heuristic combination.

Content decoding and engine adapters live outside those targets. Runtime APIs consume numeric data. Models can be prepared off the frame loop and reused; no bitmap codec or JSON parser is needed to solve. Core compilation, WFC preprocessing and workspace allocation are explicitly blocking preparation operations in v0.1, excluded from the bounded-step guarantee.

## 4. Model semantics

### 4.1 IDs, universes and domains

Public IDs are C `uint32_t`, represented internally as Zig `u32`; `UINT32_MAX` is reserved as invalid. A universe defines values `0..value_count-1`; IDs have no arithmetic semantics. Variable domains are subsets of one universe, stored as 64-bit-word bitsets with unused high bits cleared. Different variables can use different universes. Equality across universes requires an explicit mapping relation.

Builders copy array inputs. Registration order defines stable IDs. Unknown IDs, incompatible universes, malformed lengths and overflow are input errors. Duplicate allowed pairs are normalized; duplicate variables in a count scope are rejected. Model mutation is transactional on error: prior successful additions remain valid and output handles are not published. Compound builder operations validate and reserve all needed storage before committing changes.

An empty initial domain is a valid unsatisfiable model, not malformed input. A zero-variable model with no violated constraints has the empty solution. A binary constraint whose endpoints are the same variable is normalized to the unary condition `R(a,a)`; ordinary two-variable support checking would be unsound for this case.

### 4.2 Constraints

| Type | Meaning | Representation |
|---|---|---|
| Initial restriction / pin | Variable belongs to a subset / equals one value | Initial domain intersected with the restriction |
| Binary allowed table | `(X,Y)` belongs to relation R | Shared immutable forward/reverse support bitsets |
| Equality / inequality helper | Equal / unequal values within one universe | Compiled binary relation; no new solver machinery |
| Optional count | `lo <= number of scoped variables whose values belong to S <= hi` | Unique variable scope, shared universe and membership bitset |

Binary tables may be asymmetric and rectangular. Compile both propagation directions; sharing is per relation, not per constraint instance. Post all required constraints even if several relate the same variables. Empty relations express impossibility; missing WFC topology edges impose no binary relation.

For count constraints, `lo > hi` is malformed; `lo > scope_size` implies unsatisfiability, while `hi > scope_size` is redundant. Initially require one universe per count scope. Empty domains are contradictions. Let `min_count` count nonempty domains wholly inside S, and `max_count` count domains intersecting S; the latter includes definite members. Contradiction occurs when `min_count > hi` or `max_count < lo`. If `min_count == hi`, remove S from uncertain domains. If `max_count == lo`, restrict every intersecting domain to S.

The count propagator scans its scope in resumable phases. Domain mutation from other tasks cannot interleave with one active scan. After pruning, reschedule affected constraints; recompute count summaries when needed instead of storing complex reversible counters in v0.1.

### 4.3 Compiled model and lifetimes

Compiled models own all immutable arrays and contain relation tables, variables, constraint scopes, incidence lists and optional weights. They can be shared read-only by multiple solver instances. Model destruction is legal only after all dependent solvers have been destroyed; the host manages this lifetime. No hidden reference counting or global model registry.

Compilation is synchronous and may allocate; use a loading phase or worker. It reports fixed model bytes and workspace sizing inputs. Compiled structures are process-local objects, not a portable serialized format. Validation of a file format is outside v0.1.

## 5. Solver storage and invariants

The host queries workspace requirements using a compiled model and options, then supplies a block with the reported alignment and capacity. A convenience allocator wrapper may be offered outside the core hot path. Requirements include fixed arrays plus explicit trail and decision capacities; no promise that a configured budget suffices to exhaust every search tree.

All sizes use checked arithmetic before allocation, slicing, narrowing or pointer arithmetic, in every optimization mode. Public byte sizes are `uint64_t`, converted only after verifying representability as internal `usize`; wasm32 rejects oversized requests. Workspace alignment is the maximum required by its internal types and is exposed by the sizing API. Never infer internal alignment from a C header or `max_align_t`. Validate the supplied block before constructing aligned Zig pointers/slices. SIMD over-alignment is deferred until measured.

Construction accepts an explicit `std.mem.Allocator` internally. Model and builder storage retain their allocator and context lifetime; solver runtime arrays borrow the host workspace. Standard containers may allocate during preparation, but stepping cannot grow them or invoke an allocator. Container choice must preserve this rule. Temporary storage cannot escape compilation into a persistent model. Bulk lifetime allocation does not replace the backtracking trail. Allocation-failure tests cover partial construction and failed reservations. [Zig allocation guidance](https://ziglang.org/documentation/0.16.0/#Choosing-an-Allocator).

Workspace contents:

- Domain bitsets, cardinalities and incremental initialization cursors.
- Fixed-capacity task ring plus queued flags; capacity for each propagation task at most once, plus the separately active task.
- Trail entries recording a changed domain word and its previous value.
- Explicit search frames, phase cursors and pending decision data.
- Pre-reserved root-restriction entries/value IDs and their application cursors.
- PRNG state, work/decision/failure counters and result state.

During branch search, reserve a trail entry **before** changing a domain word. Initialization and root propagation need no undo log because reset reconstructs their inputs; complete root propagation establishes trail marker zero. If branch-trail capacity is unavailable, stop with `RESOURCE_LIMIT` while state remains internally valid. The terminal instance can be inspected, destroyed or reset; it cannot resume with a larger block in place. The host creates a new solver for a larger budget.

Restore domain cardinalities alongside restored words; avoid global recounts. Selection uses resumable scans in v0.1, avoiding a reversible priority heap. Propagation queues/cursors are transient: a contradiction clears them through bounded cleanup, restores to a fixed-point decision checkpoint and seeds the next branch. No partially processed task may survive rollback against different domains.

Invariant set:

1. Every non-root domain removal is reversible before mutation becomes visible.
2. Domain values are always a subset of the current root restrictions during forward solving.
3. Branch decisions occur only after propagation reaches a fixed point.
4. Every affected constraint is queued or actively being processed before the next fixed point.
5. Cached cardinalities equal domain popcounts at each observable boundary.
6. No `SOLVED` state is published before full constraint validation completes.

Memory planning must separate immutable tables, per-instance domains, topology, queues and search history. For 65,536 variables with 256 values, domain bits alone are 2 MiB. A dense six-direction array of 32-bit support counters would be 384 MiB; this motivates the initial bitset revision design. Neither calculation includes the trail or other storage. [Prior memory evaluation](./research/WFC-LIBRARY-PROPOSAL.md).

## 6. Propagation and search

### 6.1 Binary propagation

Use AC-3-style directed-arc revision. For each candidate value in X, intersect its relation support row with Y's domain. If no support remains, remove the value and schedule dependent tasks. Track value/word cursors so a budget can expire inside an intersection. Use portable 64-bit operations first; SIMD and compiler intrinsics are optional measured improvements later.

This is a specialized propagator with generic semantics: it operates on any scoped binary relation, independent of WFC grids. AC-4 is deferred; adding it must preserve the same constraint/result contract and include its counter/trail costs in workspace queries. [Original WFC counter-based implementation](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/Model.cs).

### 6.2 Search modes

| Mode | Contract |
|---|---|
| `PROPAGATE` | Reach a fixed point; report `STABLE`, or validate a complete solution if all variables are assigned |
| `COMPLETE` | Chronological depth-first search with propagation after every decision; complete if resource limits do not stop it |
| `GREEDY` | One chosen branch at each decision, with a finite configured restart count |

Complete search branches on `X=a` and its complementary branch `X!=a`. This avoids storing a shuffled copy of every domain and ensures low-weight values remain reachable. Search frames retain variable/value, branch phase and trail marker. Restore before the alternative branch. No recursion proportional to model size.

Root propagation contradiction proves `UNSAT` in every mode. A contradiction after a greedy choice does not. A greedy run with zero restarts reports `ATTEMPT_FAILED`; exhausted configured retries report `LIMIT_REACHED` with reason `RESTARTS`. Complete exhaustion of all branches reports `UNSAT`. Work/decision caps and workspace limits never imply infeasibility.

Greedy restarts restore the same root restrictions and advance the defined RNG stream; they do not loosen constraints. Complete mode has no automatic restart policy in v0.1.

### 6.3 Selection and randomness

Minimum remaining values is the default variable heuristic. Offer stable-ID ties and seeded random ties. Value selection is uniform or weighted by positive `uint32_t` weights over the variable's universe. Zero weights are rejected; use a domain restriction to forbid a value. Weights guide search and do not promise output frequencies or uniform sampling of solutions.

Use a versioned PCG32 XSH-RR sequence, fixed seeding/stream procedure, explicit wrapping arithmetic for the RNG only, and rejection sampling for unbiased bounded draws. Publish golden vectors and exact seed encoding before implementing the RNG. Expose the 64-bit seed as two 32-bit words in the browser wrapper to avoid implicit JavaScript-number truncation. Weighted sums and random rejection work are budgeted and checked for overflow. [PCG reference](https://www.pcg-random.org/using-pcg-c-basic.html).

Deterministic mode promises identical solutions and final operation counts across the qualified targets for the same release, canonical ordered input, options and seed, irrespective of step-quantum sizes. Different releases, heuristic modes or cancellation points need not produce identical results. Entropy using floating-point logarithms is deferred to an explicitly separate mode.

## 7. Execution state machine

```mermaid
stateDiagram-v2
    [*] --> INITIALIZING
    INITIALIZING --> PROPAGATING
    PROPAGATING --> SELECTING: Fixed point, search enabled
    PROPAGATING --> STABLE: Fixed point, propagation only
    PROPAGATING --> VALIDATING: All assigned
    SELECTING --> PROPAGATING: Apply decision
    PROPAGATING --> RESTORING: Branch contradiction
    RESTORING --> PROPAGATING: Alternative or retry
    RESTORING --> UNSAT: Complete tree exhausted
    VALIDATING --> SOLVED: All constraints satisfied
```

The diagram omits early error/limit/cancel exits from each active phase. A failed final assignment validation in the built-in v0.1 constraint set is an `INTERNAL_ERROR`, because propagation on singleton domains should already enforce those constraints. Internally include separate cursors for clearing state, initialization, applying a multiword decision, task scheduling, restoring words, restarting and validating. Instance creation lays out workspace and initializes a small header; large copies/clears occur during `step`.

Separate API errors from solver outcomes:

| API error examples | Meaning |
|---|---|
| `INVALID_ARGUMENT`, `OUT_OF_MEMORY`, `BUFFER_TOO_SMALL`, `UNSUPPORTED_FEATURE`, `BAD_STATE` | The requested operation could not be performed; inspect the documented unchanged/terminal state |

| Solver state | Meaning |
|---|---|
| `RUNNING` | More work pending; the last quantum yielded |
| `STABLE` | Propagation-only fixed point, still partially assigned |
| `SOLVED`, `UNSAT` | Valid complete assignment / sound infeasibility result |
| `ATTEMPT_FAILED`, `LIMIT_REACHED` | Incomplete search result; reason field identifies retry/work/decision cap |
| `RESOURCE_LIMIT` | Workspace capacity exhausted; no infeasibility claim |
| `CANCELLED` | Host stopped the run |
| `INTERNAL_ERROR` | A checked implementation invariant failed; terminal, without a solution or infeasibility claim |

Terminal and `STABLE` states permit queries, reset and destruction. v0.1 does not support switching search mode mid-run; reset with new options or create a new instance. Repeated `step` in a terminal state is an idempotent query consuming zero work. A zero quantum is a no-op query in every state. Cap exhaustion records a terminal result; quantum exhaustion simply yields `RUNNING`.

Work units are versioned internal primitives: one bitset-word operation, one trail-entry restoration, one variable/constraint incidence visit or one RNG draw. Every potentially large loop must consume units and retain its cursor. Specify precise accounting in implementation tests; diagnostics and query copies are outside this quantum and separately bounded by requested lengths.

The contract is bounded algorithmic work, not hard real time. Host scheduling, memory paging and machine speed affect wall time. Compile models, size/allocate workspace and copy large outputs on loading paths or workers. Run small quanta on a frame loop only after measuring tail duration on target hardware.

## 8. Ownership, ABI and errors

Exported Zig functions use the target C calling convention and C-compatible boundary types; Zig error unions, slices, ordinary structs, allocators and containers never cross that boundary. Opaque pointers represent object handles; buffers use pointer plus explicit length. Header declarations are the reviewed public contract. Mirror layouts with Zig `extern struct` and verify size, alignment and field offsets against real C compilers. No assumption that Zig automatically generates a complete stable header. [Exporting a C library](https://ziglang.org/documentation/0.16.0/#Exporting-a-C-Library).

Public headers include C++ `extern "C"` guards and visibility/calling-convention macros. Export prefixed functions; use fixed-width scalar types for statuses and IDs instead of relying on enum size. Avoid bitfields, packed structs, variadics and exposing internal layouts. Use `cdecl` where a Windows calling convention needs to be explicit. ABI compatibility is per platform/architecture, not a universal binary file.

Extensible input structs start with `struct_size` and `abi_version`; reserved fields must be zero. Read only the supplied known prefix; reject incompatible major ABI versions and unknown flag bits. Output structs have caller-declared capacity. Publish generated layout checks for supported consumers. Pre-1.0 API changes require a versioned migration note; freezing v1 ABI is a release decision.

Lifecycle surface, to be finalized during the first milestone:

| Operation family | Intended behavior |
|---|---|
| Builder create/add universe/add variables/add relation/add constraints | Copy inputs, validate, preserve prior model on failure |
| Compile / destroy model | Transfer into independent immutable storage; successful model survives builder destruction |
| Workspace query / solver initialize | Validate options and capacity; borrow model and caller block |
| Step / cancel / reset | Single-owner state changes; reset rebuilds root state incrementally |
| Read values / read domains / query metrics | Copy caller-selected ranges; report required size without partial output on short buffers |
| Destroy solver | End instance lifetime; caller retains ownership of workspace |

Memory never crosses allocators: the caller frees its workspace; model/builder allocations use their captured allocator. This also avoids incompatible C-runtime heaps across Windows DLL boundaries. [Microsoft allocator-boundary guidance](https://learn.microsoft.com/en-us/cpp/c-runtime-library/potential-errors-passing-crt-objects-across-dll-boundaries?view=msvc-170). C allocation callbacks use allocate/free with byte size and alignment; the library does not request zero-size allocations and freeing null is a no-op. Alignment must be satisfied or allocation fails. The baseline requires a complete callback pair for allocating C API constructors; absent/partial callbacks are input errors. A separately selected libc convenience adapter may provide defaults, but the core must not introduce an implicit libc or OS allocator dependency. The adapter implements the internal Zig allocator contract; unsupported in-place resize/remap returns failure so allocating callers can handle fallback, without inventing a cross-ABI realloc requirement. Callbacks are construction/destruction facilities, never hot-loop propagator callbacks. Allocator context must outlive every object using it. Allocation callbacks must not reenter the same builder/model operation or unwind through Zig frames.

On create/compile failure, output handles are null and temporary allocations are released. Library code does not intentionally abort/exit on validated capacity or OOM errors. Debug assertions check internal invariants. Arbitrary invalid pointers, use-after-free or unsynchronized concurrent mutation violate the C API preconditions; the library cannot promise to recover from them.

Internal typed errors map explicitly to stable C status codes; never expose compiler-assigned error numbers. Expected OOM, malformed addressable input and capacity failures return errors in every build mode. `defer`/`errdefer` support cleanup but do not imply rollback of already-mutated builders; transactional commit rules still apply.

Panic is not an error transport: checked invariant failures may return `INTERNAL_ERROR` where state permits, but a Zig safety panic, trap or undefined behavior from a defect is not universally recoverable. Do not promise catch-and-continue at the FFI boundary. Debug/ReleaseSafe builds retain safety checks; ReleaseFast/ReleaseSmall disable many checks by default. Explicit public input and arithmetic checks remain mandatory in all modes. [Zig build modes and errors](https://ziglang.org/documentation/0.16.0/#Build-Mode).

No exceptions, `longjmp`, signals or language runtime failures may cross callback/API boundaries. No process-global last-error string or implicit logging. Return structured codes and fixed diagnostic IDs; text formatting can be an optional host utility.

## 9. Concurrency and cancellation

A model can be shared read-only while alive. Each builder and solver has one owner at a time; the same solver cannot be called concurrently, including reads during stepping. A host can transfer ownership with its own synchronization. Allocators shared by construction threads must themselves be safe for that use.

The baseline has no atomic cancel flag or internal thread dependency. To cancel a native worker job, the host puts a request in its own synchronized queue; the worker checks between quanta and invokes cancel. Browser workers process cancel messages between scheduled tasks. Destruction waits until the worker relinquishes ownership; never free an active workspace.

Cancellation is observed between quanta. A request may wait for the remaining current quantum and the next host scheduling opportunity; no wall-clock maximum is promised. The cancel call marks a nonterminal run cancelled without proportional rollback; cancelling an already terminal run is an idempotent no-op. Reducing quantum size trades throughput for responsiveness. Cross-thread interruption within a quantum is a possible later native extension, not implied by the cancellation API.

## 10. WFC layer

An authored tileset maps application tile IDs to concrete variant IDs. Variant IDs include rotation; explicit allowed rotation transforms are supplied in deterministic order. Start with orthogonal square/cube grids and the specified transforms; no engine mesh inspection. Equivalent visual variants remain distinct unless the author explicitly aliases them. Weights apply per variant; expanding rotations must not silently multiply a base tile's intended total weight—expose the policy and validate it in the authoring API.

Support explicit adjacency tables as the primitive and sockets as a convenience compiler. Connections are directional rules, not inferred equality of arbitrary labels. Build/check inverse traversal consistently. The default boundary has no neighbor outside the grid; wrap only explicitly periodic axes. Border restrictions are separate pins/subsets. A periodic axis of length one creates self-constraints and uses core diagonal normalization.

WFC compilation returns an opaque WFC model owning both a core model and immutable mapping from cell indices to variables and variant IDs to application tile/rotation IDs. It may outlive the builder. A read-only core-model accessor is borrowed: callers must not destroy that core model independently. Destroy all dependent solvers before destroying the WFC model, which frees both owned parts. Grid edges reference shared relations. The core accepts arbitrary graphs from day one, while convenience topology builders initially cover orthogonal 2D/3D grids.

Pins and domain restrictions are root assumptions for one run. Workspace options reserve root-restriction entry and value capacities. Each entry identifies a unique variable and an allowed-value list; repeated variable entries are rejected, repeated values are normalized. Reset validates all inputs and synchronously copies the replacement set into those buffers; insufficient capacity or invalid input leaves the existing run unchanged. Caller inputs may be released after return. This copy is outside the step quantum and belongs on a worker/loading path for large edits. Domain reconstruction then occurs incrementally during stepping. Empty intersections produce `UNSAT`. v0.1 applies every edit through reset, including unpinning; it does not promise incremental output preservation or repair. A map revision number in host jobs prevents old results from overwriting newer edits.

Count profiles can enforce quotas over selected cells using variant sets mapped from tile IDs. Overlapping synthesis is deferred because pattern variables and output positions differ; output-level counts need a sound mapping rather than naive pattern counts. [DeBroglie mapping and extension experience](https://boristhebrave.github.io/DeBroglie/articles/developing.html).

## 11. Build profiles and delivery

`zig build` is the authoritative source build, with a pinned compiler and a dependency manifest. No third-party shipping dependencies or build-time network fetches are required by the baseline. Standard-library code used by the library and compiler support routines count toward artifact size. Consumer CMake/package metadata imports installed native artifacts; it does not translate Zig to C or remove the compiler requirement for source builds. [Zig build system](https://ziglang.org/learn/build-system/).

Separate feature profiles from optimization modes. Debug and ReleaseSafe are the initial correctness configurations; ReleaseSafe is the default native/browser shipping candidate. ReleaseSmall is a separately qualified footprint candidate; ReleaseFast requires measured benefit. Do not disable public checks to meet a size goal. Record backend, target CPU features, optimization, libc policy and LTO per artifact; default to the advertised baseline CPU rather than the build machine.

Public packages contain C headers, libraries and link/dependency metadata. Foreign consumers of those binaries do not need Zig installed. Source consumers do. A Zig module package is an additional delivery surface; pin its supported compiler. Compiler upgrades must repeat correctness, ABI, footprint and target probes, especially mobile SDK linking.

Build options select `core`, `wfc-small` or `wfc-count`, linkage and diagnostic policy. Exact option spelling is frozen in M0. Disabled public constraint operations return `UNSUPPORTED_FEATURE`; they must not retain disabled propagators through registries. Baseline builds need no internal threads, I/O, OS entropy or libc allocator.

| Profile | Contents | Footprint gate |
|---|---|---|
| `core` | Domains, binary relations, search, RNG, C ABI | Report separately |
| `wfc-small` | Core + authored tiles/topology/mapping | Initial target: <=128 KiB stripped static-host increment; <=256 KiB raw Wasm |
| `wfc-count` | Small + count propagator | Separate measured increment; no guessed limit |
| `development` | Tests, diagnostics, allocator checks, available instrumentation and fixtures | Excluded from shipping-size claims |

These byte limits are provisional acceptance targets, not measured achievements. Report per architecture, pinned toolchain, export surface and optimization profile. Include retained statically linked runtime code; report remaining dynamic dependencies. Wasm JS and compressed transfer are additional reported metrics. Include a representative API-using host and a full-public-export artifact so dead stripping cannot hide required features.

| Target | Planned deliverable | Qualification |
|---|---|---|
| Windows x64 | Static `.lib`, optional DLL + import library + headers | MSVC and a real C/C++ consumer |
| macOS ARM64/x64 | Static libraries; optional dylib | Actual consumer execution per advertised architecture |
| Linux x64 | Static archive; optional `.so` | GCC/Clang consumer; documented libc baseline |
| Android ARM64 | NDK static/shared library + minimal JNI consumer | Emulator plus physical device; page-size compatibility checks |
| iOS ARM64 + simulator ARM64 | Static-library XCFramework + C module/header | Device and simulator consumer; host app signing |
| Browser wasm32 | ES module + `.wasm`, typed wrapper and worker adapter | Chrome, Firefox, Safari, mobile Safari/Chrome |

Android x86-64 emulator slices can support CI; Windows/Linux ARM64 and Intel iOS simulator slices are follow-ups unless demanded by initial consumers. Minimum OS/browser versions are fixed from tested environments before release; they are not inferred from Zig target availability or an architecture name. Apple packages require distinct device and simulator slices; Android ABI and page-size requirements belong in packaging gates. [Apple XCFramework guidance](https://developer.apple.com/documentation/xcode/creating-a-multi-platform-binary-framework-bundle), [Android ABIs](https://developer.android.com/ndk/guides/abis), [Android page sizes](https://developer.android.com/guide/practices/page-sizes).

Mobile packaging is an early feasibility gate, not a benefit assumed from cross-compilation. Zig 0.16 lists iOS ARM64 at Tier 3, without upstream CI qualification; our SDK/link/device evidence must close that gap. Android objects must match the NDK ABI/API level and final link requirements, not merely ARM64 Linux. Where needed, emit native objects/archive with Zig and use the platform toolchain for final linkage. Package machine code for foreign consumers; do not require cross-toolchain LLVM bitcode/LTO compatibility. [Zig target support](https://ziglang.org/download/0.16.0/release-notes.html#Support-Table).

Unity, Unreal and Godot can consume the C library through host-specific adapters. v0.1 verifies generic native/mobile consumers; it does not claim every engine exporter is supported. Engine packages, editor UI and console platforms have their own qualification work.

## 12. Browser contract

The planned baseline is a direct `wasm32-freestanding` module from Zig plus a small explicit ES-module wrapper. No WASI, Emscripten runtime, filesystem, threads, Asyncify or JSPI dependency is required by this design. The state machine returns between quanta. Direct Wasm code generation is documented; the usable allocator/ABI/browser package still requires our M0 and M6 probes. [Zig WebAssembly](https://ziglang.org/documentation/0.16.0/#WebAssembly).

A dedicated bridge exposes scalar arguments, checked linear-memory offsets and buffer lengths rather than asking JS to implement arbitrary native C struct/callback conventions. It adapts to the same core/WFC operations, with explicit input staging and release operations. Public browser handles record module identity and disposal. Opaque IDs prevent JS callers from treating native addresses as portable objects.

The default package uses fixed linear memory with documented initial/maximum pages and stack reservation, configured at module creation. Distinguish stack/static data, allocation heap, immutable model storage, input staging and solver workspace. The bridge owns a bounded allocation strategy for construction and staging, reusable across repeated model/job destruction; it must neither silently grow memory nor retain all past jobs. Select and test its concrete allocator, heap initialization and memory import/export contract in M0 before core implementation. Standard-library candidates are preferred when they satisfy those requirements; a custom allocator is not mandated. Failure to establish this bridge blocks the direct-browser path. Any Emscripten fallback requires a documented design change and full asset accounting.

The optional growth profile has separate qualification. Growth failure becomes a recoverable allocation error; successful growth requires reacquiring JS views. Neither profile overrides solver workspace capacities. Inputs/results are copied, no durable borrowed heap views are exposed, and native-size/64-bit values use checked conversion (BigInt where needed). Seeds retain the two-word convenience form. [WebAssembly memory growth semantics](https://developer.mozilla.org/en-US/docs/WebAssembly/Reference/JavaScript_interface/Memory/grow).

JS range checks precede any memory access. The bridge must not truncate 64-bit lengths to wasm32 offsets. Verify all required exports/imports and retained compiler helpers. A trap is an instance/job failure handled by the wrapper, never converted into `UNSAT` or treated as a safely resumable solver status. Failed module creation is a wrapper error.

Worker protocol: initialize model, start job with revision/seed/options, run one bounded quantum, schedule the next task, emit throttled progress or terminal results. Use task scheduling that lets message events run; an endless Promise/microtask chain would starve cancellation. Model preparation is on the worker/loading path. In-worker synchronous preparation remains non-interruptible in v0.1; hard worker termination is the host's exceptional escape hatch and discards that worker's models/jobs.

Native apps or browser main-thread hosts can use the same step interface with their own schedulers. No browser API is referenced from the core. Result transfer/copy time is measured separately from solving. Node Wasm tests are supplemental and do not establish browser support.

## 13. Deferred decisions and evolution

Resolved now: Zig with a public C ABI, module boundaries, finite-domain semantics, bounded workspace, search modes and host-driven scheduling. Implementation milestones finalize struct layouts, exact PCG vectors/work accounting, Wasm heap/bridge details, native SDK link recipes, minimum platform versions, release licensing and public API/package spelling. None requires starting a larger solver subsystem.

Add AC-4 only after equivalent-model memory/time comparisons. Add connectivity after defining terminals, traversable values and directed movement. Add sample extraction after designing output/pattern mappings. Add public custom propagators after the internal subscription, restoration and validation interface has survived real constraints. Serialization needs an independently versioned format with bounds validation.

The implementation sequence and acceptance gates are in [IMPLEMENTATION-PLAN.md](./IMPLEMENTATION-PLAN.md). Required correctness and deployment evidence is in [VALIDATION.md](./VALIDATION.md).
