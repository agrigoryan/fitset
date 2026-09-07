# Fitset validation specification: Zig CSP + WFC

Status: acceptance specification with implemented test suites. Actual passes and remaining gaps: [QUALIFICATION.md](./QUALIFICATION.md). Date: 2026-09-06.
Applies to [ARCHITECTURE.md](./ARCHITECTURE.md) and [IMPLEMENTATION-PLAN.md](./IMPLEMENTATION-PLAN.md).

## 1. Evidence standard

Semantic correctness is checked independently of implementation. Tiny-model exhaustive enumeration is the primary oracle; a mature external solver can supplement it without becoming a shipping dependency. A solver that matches itself after refactoring has not independently established correctness.

Every recorded result includes source revision, feature profile, compiler/SDK, flags, architecture, OS/browser, fixture hash, options and seed. Distinguish planned, compiled, executed and qualified targets. A Node run is not a Safari run; a simulator is not a physical mobile device.

## 2. Requirement traceability

| Suite | Requirements | Main milestones |
|---|---|---|
| T01 ABI and consumers | R07, R08, R09 | M0, M7 |
| T02 Validation and arithmetic | R01, R05, R08 | M0, M1 |
| T03 Independent model semantics | R01, R02, R04 | M1, M2, M5 |
| T04 Allocation and workspace | R05, R07 | M1, M2 |
| T05 Propagation and restoration | R01, R02, R06 | M2, M3, M5 |
| T06 Search outcomes | R02, R03 | M3, M4 |
| T07 Determinism | R06, R10 | M3, M5 |
| T08 Lifecycle and responsiveness | R05, R06, R08 | M2–M7 |
| T09 WFC mapping | R03 | M4 |
| T10 Optional features | R04, R12 | M5 |
| T11 Browser behavior | R06, R08, R09 | M6 |
| T12 Native/mobile integration | R08, R09 | M7 |
| T13 Footprint and runtime | R05, R06, R11 | M0, M4, M6, M8 |
| T14 Zig build modes and boundaries | R05, R07, R08, R09, R10, R12 | M0, M1, M7, M8 |

## 3. Semantic and memory suites

### T01 — ABI and consumer compatibility

Compile installed headers in C17 and supported C++ hosts against Zig-produced artifacts. Compare C `sizeof`, alignment and field offsets with Zig boundary types, including callbacks and extensible prefixes. Reject missing/partial allocator callbacks in the baseline constructors; qualify the optional libc adapter separately. Link static and shared consumers; compare symbol exports with an allowlist. Exercise options struct sizes, ABI version mismatch, unknown bits, reserved fields and short output buffers. Check every advertised layout on x64, ARM64 and wasm32. Verify Windows construction/destruction uses matching allocator ownership across the DLL boundary.

### T02 — Validation and checked arithmetic

Exercise unknown IDs, invalid universe mapping, oversized lengths, count/size multiplication overflow, invalid alignment, undersized workspace and narrowing to wasm32 `usize` and C `size_t`. Test domains at 1/63/64/65/255/256/257 values to catch padding and word-boundary errors. Verify malformed bounds fail while valid impossible domains/relations remain logical UNSAT cases.

Fuzz valid addressable buffers and their contents/lengths within the harness contract. Deliberately dereferencing arbitrary invalid caller pointers is not a promised recoverable API behavior.

### T03 — Independent semantics

Enumerate all assignments for bounded small models. Include differing universes, rectangular/asymmetric relations, repeated constraints on one pair, disconnected components, empty domains, empty relations and zero variables. Test self-equality and self-inequality explicitly. For counts, include empty scopes, redundant upper bounds, impossible lower bounds, duplicate-scope rejection and membership covering none/all/subsets of values. Mix definite and uncertain members to verify that the possible total includes definite members.

For each enumerated solution, verify the compiled relation/domain representation preserves it. Every reported solution must satisfy the original input constraints using an independent validator. Every `UNSAT` claim must agree with the oracle.

### T04 — Allocation and workspace discipline

Fail each construction allocation ordinal; verify null unpublished outputs, unchanged prior builder state and no leaks. Count allocations/frees around every step call: expected zero. Test exact workspace minimum, one byte below capacity, misalignment, undersized trail/frames and repeated reset/destruction.

Use Zig testing allocators for leak detection and deliberate OOM, including adapter fallback paths. Place canaries around workspace regions and verify explicit narrowing/alignment/overflow checks in every shipped optimization mode. Qualify available memory instrumentation on the pinned compiler/target using deliberate defects; C-harness-only ASan/UBSan is not evidence of full Zig instrumentation. Record unsupported coverage honestly. Record fixed bytes and high-water usage. Capacity failure must leave all invariants valid and the object inspectable/destroyable; it must not masquerade as `UNSAT`.

### T05 — Pruning and restoration

After each propagation phase, ensure no value used in a solution of the current assumptions was pruned. In debug execution, compare cardinalities to popcounts, queued flags to actual queued tasks and restored domain state to checkpoint snapshots. Exercise failure while applying multiword decisions, high-degree task scheduling, count scans and alternative-branch restoration.

Force quantum exhaustion at every internal phase and, for tiny fixtures, at every work-unit boundary. Compare with an uninterrupted run. Inject resource failure before a required trail append; verify mutation did not occur without reversible state.

### T06 — Search and result states

Exhaustive tiny models distinguish root contradiction, branch contradiction, complete tree exhaustion and a valid solution. Use a satisfiable fixture where greedy choices can fail: `ATTEMPT_FAILED` or retry limits must not become `UNSAT`. Verify complementary branches eventually reach a low-weight solution in complete mode.

Exercise propagation-only `STABLE`, complete validation, work/decision caps, zero quantum, zero retries, repeated terminal step and invalid mode transitions. A partial assignment cannot be read through the complete-solution API; domain inspection remains explicitly provisional.

### T07 — Determinism

Publish PCG and weighted-draw vectors including boundary bounds, rejection paths and sums exceeding 32 bits. Run the same ordered model with quantum sizes 1, 7, 257 and a large value. Compare final state, assignment, RNG state and consumed work. Match these on every target claiming deterministic support.

Do not use statistical frequency tests as the correctness oracle for constrained generation: weighted search does not promise particular output frequencies. Distribution experiments report observations separately; fixed-seed RNG correctness remains exact.

### T08 — Lifecycle, cancellation and scheduling

Cancel between quanta in initialization, propagation, selection, restoring, restart and validation phases. Test terminal cancel idempotence and reset restriction-capacity failure leaving the old run unchanged. Cancellation must not perform rollback proportional to history. Reset/copy preparation and destroy costs are measured separately. Check model sharing across independent solvers, ownership transfer under host synchronization, and result-query rules.

Repeatedly start/cancel/reset/dispose jobs; verify stable memory use. Simulate app suspension between quanta and resume or cancel per host policy. Ensure stale revision results cannot overwrite newer edits. Confirm host workers stop before freeing borrowed models/workspaces. Same-solver concurrent calls are prohibited; the test harness must not confuse undefined caller races with supported cancellation.

## 4. WFC and optional-feature suites

### T09 — Tile compilation and output mapping

Use checkerboards, corridors, branching rooms, sparse compatibility, dense compatibility and an intentionally impossible tileset. Test 1×1, 1×N, N×1, small 3D grids and periodic axes, especially length-one periodic self-edges. Validate every actual neighbor pair, pin, border restriction and output ID independently.

Exercise asymmetric socket connections, explicit inverse traversal, duplicate rotation transforms, symmetric tile variants, forbidden subsets and resetting with removed pins. Verify variant weight expansion follows the documented policy; do not infer total base-tile weight from the number of rotations.

### T10 — Optional profiles

Build `core`, `wfc-small` and `wfc-count`. Count-free artifacts must omit the count implementation and advertise that absence; posting an unsupported constraint returns a clear error. Identical binary-only models must produce identical deterministic results across profiles unless the documented policy explicitly changes. Measure optional code/data increments.

## 5. Platform suites

### T11 — Browser execution

Run both direct main-thread and dedicated-worker hosts in current stable Chromium, Firefox and Safari, plus selected physical iOS/Android browsers. Pin actual tested versions in the release record. Node supplements CI; it is not the browser qualification gate.

Check module load failure, explicit disposal, instance-bound handles, copied input lifetime, wasm32 range rejection and copied outputs. In the optional growth profile, force growth and ensure custom JS views are reacquired. In the fixed profile, exhaust bridge/model/staging memory and verify error returns without panic, trap or hidden growth. Verify repeated allocation/free cycles reuse space and do not consume memory monotonically.

Audit direct module imports/exports, stack/heap separation, initialization limits, 64-bit conversion and instance ownership. Require no WASI/Emscripten runtime or unlisted host imports in the direct profile. Run any deliberate trap fixture in an isolated module and verify wrapper failure handling without a false solver result.

Post cancel/edit messages during a difficult run and verify the worker processes them between tasks. Include a regression fixture demonstrating that a tight synchronous loop or endless microtask chain would starve messages. No pthreads/shared-memory isolation headers may be necessary for the baseline solver package. Test the actual released asset paths and worker imports.

### T12 — Desktop and mobile consumers

- Windows x64: Zig-produced static/shared artifacts linked by MSVC C/C++ consumers, DLL allocation boundaries and required import libraries.
- macOS ARM64/x64: execution on the advertised architecture; record emulation if used.
- Linux x64: GCC/Clang consumers of Zig artifacts, dynamic dependency baseline and baseline CPU compatibility.
- Android ARM64 device and x86-64 emulator: JNI array/buffer lifetimes, worker cancellation and teardown; inspect final `.so`/app alignment and execute in a 16 KiB-page environment.
- iOS ARM64 device and ARM64 simulator: Zig object/archive plus Apple final-link compatibility, correct XCFramework slice/module import, Swift/C data lifetime, background jobs and app suspend/resume.
- Desktop wrapper smoke: Python ctypes, Go cgo and Java JNI consume installed libraries; exercise model construction, errors, stepping, cancellation, copied outputs and teardown. Pin actual versions. These examples do not imply PyPI/Maven/Go package publication.

Device or signing access that is unavailable is a qualification gap. Do not mark an affected target supported merely because its library cross-compiles. Engine-specific Unity/Unreal/Godot exports require later consumer matrices.

### T14 — Zig implementation and toolchain qualification

Run core semantic/allocation suites in Debug and ReleaseSafe; repeat on every optimization mode distributed. Explicitly test overflow, OOM, exhausted capacities, short buffers, invalid enum/flag values and zero-length buffers in ReleaseSmall/ReleaseFast candidates. Do not depend on safety assertions for recoverable public validation. Compare deterministic vectors across modes and targets.

Verify C exports contain no Zig error unions, slices, allocator interfaces or compiler-assigned error codes. Exercise cleanup after each failed allocation and failed compile; ensure prior successful builder state survives. Check callback alignment, context lifetime and allocate-copy-free fallback, with zero callbacks during `step`. Forbid throwing, unwinding or reentry through allocation callbacks.

Clean build/install from the exact compiler pin; build native consumers using their normal compilers and installed artifacts without Zig on the consumer PATH. Separately test the Zig module with its declared compiler. Inspect symbol/import lists for accidental I/O, OS allocator, thread or runtime dependencies. Record retained compiler support routines. Compiler upgrades repeat M0 probes, full semantic suites, ABI layout checks and footprint measurements before adoption.

## 6. Footprint and workload measurements

### T13 — Artifact accounting

For each profile/architecture: build an empty host, a representative feature-using static host and a full-public-export library. Report stripped file deltas, executable sections, required dynamic dependencies and all retained runtime code. Keep debug symbols, archives and installed SDK size separate.

For Wasm: report raw module, every required JS/worker asset, reproducible gzip/Brotli transfer estimates, and measured HTTP transfer when tested. Record exports, initial/maximum heap, growth policy, Zig version/backend, SDK where used, optimization/LTO and stripping. A source archive or `.a` file is never presented as final embedded size.

Initial targets for `wfc-small`: <=128 KiB added stripped native footprint; <=256 KiB raw Wasm. These are pending gates. Report wrapper bytes separately and never remove required functions merely to pass. A miss requires an explicit documented design/profile or target revision.

### Runtime fixture set

| Fixture family | Purpose |
|---|---|
| Tiny fully enumerable CSP | Soundness/completeness oracle |
| Graph coloring, disconnected graph, mixed universes | Establish generic semantics beyond tile grids |
| 2D authored maps, easy and constrained tilesets | Normal WFC throughput and variability |
| 3D grids with increasing value counts | Domain/table/queue/trail scaling |
| Contradictory pins and hard satisfiable layouts | Failure tails, retries, limit statuses |
| Exact tile quotas | Count propagation and interaction cost |
| Repeated edits and cancellations | Host lifecycle, stale-job handling, allocation stability |

Record preparation, workspace initialization, solving, validation and output-copy times separately. Measure fixed/model bytes, workspace high-water, trail peaks, total work, decisions, backtracks/retries, and success within a configured budget. For timing runs, use at least 100 fixed seeds per representative fixture where practical; report sample size, median, p95, maximum and failures. Do not present p99 from an inadequate sample or a passing average as a tail-latency guarantee.

Choose work quanta on actual target hardware; report observed duration distributions and cancellation delay. Include warm/cold runs and mobile thermal/background conditions. No hard real-time claim follows from a work counter.

## 7. Gate cadence and retained artifacts

Per implementation change: relevant unit/oracle suite and native build. Per propagation/search change: all tiny-model, restoration, allocation and quantum tests. Per milestone: applicable profiles, consumer smoke and footprint checks. Before release: full advertised platform matrix, representative runtime study and clean artifact-consumer builds.

Retain failing model/seed inputs, minimized fuzz cases, CI logs, allocator/instrumentation outputs and coverage gaps, ABI layouts, dependency/export lists, size manifests and benchmark metadata. Keep machine-generated reports separate from authored source; publish only the evidence required to substantiate support and performance claims.
