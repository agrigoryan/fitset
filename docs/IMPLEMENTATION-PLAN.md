# Fitset: Zig CSP + WFC implementation plan

Status: v0.1 implementation and local gates completed; unchecked items below require external qualification or owner release decisions. Date: 2026-09-06.
Design authority: [ARCHITECTURE.md](./ARCHITECTURE.md). Test specifications: [VALIDATION.md](./VALIDATION.md).

## 1. Delivery goal

Deliver a small Zig finite-domain CSP library with authored-tile WFC, native C ABI and browser Wasm packaging. Qualify desktop and mobile consumers. Keep models immutable, solver memory bounded and solver execution resumable.

Work in vertical slices: a working model, solver, foreign caller and target measurement at each meaningful stage. Documentation and prototypes must not be counted as supported production features. No calendar estimate is assigned before the core correctness and target-toolchain feasibility gates; milestones define demonstrable completion instead.

First release includes binary CSP, propagation-only/complete/greedy modes, authored 2D/3D tiles, pins, weighted selection and an optional count profile. Overlapping-sample synthesis, AC-4, connectivity and repair are explicitly later releases.

## 2. Dependency sequence

```mermaid
flowchart LR
    M0[M0 Contracts and build] --> M1[M1 Models and storage]
    M1 --> M2[M2 Propagation]
    M2 --> M3[M3 Complete search]
    M3 --> M4[M4 WFC and greedy mode]
    M3 --> M5[M5 Count profile]
    M4 --> M6[M6 Wasm package]
    M4 --> M7[M7 Native mobile packages]
    M5 --> M8[M8 Qualification and release]
    M6 --> M8
    M7 --> M8
```

Wasm compilation starts in M0; M6 adds the usable browser contract. Native/mobile toolchain probes start in M0; M7 qualifies full integrations. M5, M6 and M7 can progress independently once core contracts stabilize. Core invariant changes require rerunning their dependent suites.

## 3. Milestones

### M0 — Freeze the first implementable contracts and build skeleton

- [x] Pin Zig 0.16.0 and distribution checksums; establish `build.zig`/manifest, modules, feature options, export allowlists and install rules.
- [x] Define Debug/ReleaseSafe qualification plus separate ReleaseSmall/ReleaseFast candidates; record target CPU/backend and libc policy.
- [x] Select standard utilities by subsystem requirements; do not mandate arenas, pools or `MultiArrayList`.
- [x] Finalize Fitset package/public symbol spelling and write public header drafts: IDs, universes, builder/model lifetimes, allocator hooks, workspace query, solver state, step/cancel/reset and bounded output queries.
- [x] Define PCG seeding/stream constants, 64-bit draw composition, golden vectors and exact work-unit accounting.
- [x] Define model/option limits, overflow policy, reset input capacity, short-buffer behavior and compatibility rules.
- [ ] Select and pin initial CI compiler/SDK versions; record target OS/device availability.
- [x] Create an independent exhaustive enumerator for tiny test models.
- [x] Build native C/C++ consumers against Zig-produced static/shared artifacts; compare C and Zig ABI layouts and error mapping.
- [x] Prove direct wasm32-freestanding export, fixed-memory heap initialization, recoverable allocation failure, release/reuse and JS staging operations.
- [x] Probe Android NDK linkage and iOS device/simulator slices with tiny C ABI artifacts; record exact SDK/link recipes and unresolved target limitations.
- [x] Link/run desktop Python ctypes, Go cgo and Java JNI smoke consumers; keep official language-package distribution outside this milestone.
- [x] Record empty-host and minimal-ABI footprint baselines; establish artifact measurement scripts.
- [ ] Decide licensing and any copied third-party source notices before vendoring code; no runtime dependency fetching.

**Exit:** headers compile as C and C++; Zig static/shared artifacts run in foreign consumers; the Wasm allocation/ABI bridge passes fixed-memory failure and reuse tests; Android and iOS device/simulator link probes succeed. Record unavailable device execution separately; it withholds support claims but does not erase compile/link evidence. A blocked target recipe or bridge must be resolved or explicitly removed from the planned scope before the full solver build proceeds. No working solver is claimed. Tests T01/T02 define ABI/arithmetic contracts; initial T04/T11/T12/T14 evidence establishes feasibility.

### M1 — Model compiler, domains and bounded storage

- [x] Implement universes, variables and domain restrictions, including empty and singleton domains.
- [x] Implement shared rectangular binary tables and reverse supports; normalize duplicates/self-constraints.
- [x] Build incidence lists and stable deterministic registration order.
- [x] Compile independent immutable models; capture allocator ownership and transactional failure behavior.
- [x] Implement checked workspace layout, alignment, capacity queries and solver initialization cursors; validate before forming Zig slices/aligned pointers.
- [x] Implement internal allocator and C callback adaptation, explicit error mapping and cleanup; keep temporary/persistent lifetimes separate.
- [x] Add model/storage metrics and exhaustive allocation-failure injection.

**Exit:** malformed input is rejected; valid impossible input remains representable; compilation failures leak nothing and preserve prior builder state. Workspace capacity and alignment tests pass. Tiny model semantics match the independent representation. Tests T02–T04.

### M2 — Resumable binary propagation

- [x] Implement directed-arc bitset revision with inner-loop cursors.
- [x] Implement fixed-capacity deduplicated scheduling and active-task handling.
- [x] Trail domain-word changes before mutation; maintain cardinalities.
- [x] Budget initialization, scheduling, scanning and root propagation.
- [x] Implement propagation-only `STABLE`, root `UNSAT`, and final validation for fully assigned domains.
- [x] Implement phase/status metrics and length-bounded domain queries.

**Exit:** pruning preserves every enumerated solution; asymmetric/rectangular/self/multiple constraints behave correctly. Quantum sizes 1 and large produce identical fixed points and work totals. No allocator calls occur in `step`. Tests T03–T05, T08.

### M3 — Complete search and solver lifecycle

- [x] Add explicit frames for `X=a` / `X!=a`, MRV selection, stable/random ties and uniform/weighted values.
- [x] Implement reversible restoration and bounded transient-queue cleanup.
- [x] Add complete exhaustion, terminal limits, failed-attempt distinctions and solution validation.
- [x] Implement owner-thread cancellation, reset and replacement root restrictions.
- [x] Ensure reset preparation does not perform an unbounded hidden clear inside `step` setup.
- [x] Add deterministic state traces for tests without shipping trace machinery by default.

**Exit:** complete mode agrees with exhaustive enumeration on satisfiable/unsatisfiable models. All pause points preserve behavior; trail/decision exhaustion never reports `UNSAT`. Golden vectors and cross-native/Wasm determinism smoke pass. Tests T05–T08.

**Solver go/no-go:** inspect binary footprint, workspace growth and search behavior. If the kernel cannot fit the intended profile, simplify representation or feature boundaries before adding more solver algorithms.

### M4 — Authored-tile WFC and bounded greedy generation

- [x] Compile 2D/3D orthogonal topology and reusable directional relations.
- [x] Implement explicit tile variants/rotations, socket compilation and weight-expansion policy.
- [x] Implement pins, forbidden subsets, periodic axes, borders and application output mapping.
- [x] Add bounded greedy restart mode with unchanged root assumptions.
- [x] Provide examples using numeric tiles and supplied data; keep codecs and graphics outside core targets.
- [x] Add host-side job revisions and restart-after-edit examples.
- [x] Measure the `wfc-small` feature profile against baseline hosts.

**Exit:** tiled outputs pass an independent adjacency/pin validator, including wrapped/self-edge cases. Outputs map correctly to base tile/rotation IDs. Contradictory tilesets produce honest states. First usable native WFC package exists. Tests T06/T08/T09/T13.

### M5 — Optional count constraints

- [x] Add feature/capability discovery and rejection when count support is absent.
- [x] Compile scopes and membership sets with defined universe/duplicate handling.
- [x] Implement resumable count classification and pruning without stale scan summaries.
- [x] Schedule count/binary interactions and validate restoration after mixed-constraint failures.
- [x] Add tile quota examples mapping base tiles to all relevant variants.
- [x] Measure code and workspace increments separately from `wfc-small`.

**Exit:** count constraints agree with enumeration and remain sound under backtracking and every tested quantum. Disabled builds reject models requiring count. Tests T03/T05/T07/T10.

### M6 — Browser package and scheduler integration

- [x] Ship direct Zig Wasm module plus ES wrapper with explicit scalar bridge exports, fixed-memory default and verified import allowlist.
- [x] Complete the M0 allocation/staging bridge, capacity reporting, reusable frees and checked pointer/length conversions.
- [x] Implement typed JS wrapper with copied inputs/results, owned allocations, instance-bound handles and explicit disposal.
- [x] Implement worker start/step/cancel protocol, revision IDs and throttled progress.
- [x] Schedule quanta through tasks that allow message processing; verify cancellation is not starved.
- [x] Test OOM behavior and module initialization failure; add optional growth profile with heap-view refresh.
- [x] Verify full deployed asset list and compressed/raw sizes; no hidden worker/runtime assets omitted.
- [ ] Test main-thread hosting and worker hosting in real browser engines, including mobile devices.

**Exit:** browser support claims match actual runs. Fixed/growing memory, cancellation, disposal and no-shared-memory deployment tests pass. Measured browser package is reproducible. Tests T08/T11/T13.

### M7 — Desktop/mobile native packaging

- [ ] Publish native static/shared artifacts and public headers for the qualified target matrix.
- [ ] Verify Windows DLL allocator boundaries and C/C++ consumer linkage.
- [x] Build Zig Android artifacts with verified NDK ABI/API compatibility plus a minimal JNI application; validate final app and ELF page alignment.
- [x] Build Zig iOS device/simulator artifacts, final-link with the required Apple SDK/toolchain, package XCFramework slices and verify a Swift/C consumer.
- [x] Prepare local prebuilt CMake/import metadata and a pinned Zig source module; verify native binary consumers need no Zig installation.
- [x] Run Python ctypes, Go cgo and Java JNI model/step/cancel/dispose examples against release candidates; define tested runtime versions.
- [ ] Exercise host-owned background jobs, cancellation, result delivery, app pause/resume and disposal.
- [ ] Run Android/iOS on physical devices; record exact OS, device and toolchain versions.
- [x] Keep engine-specific plugins outside generic native packages and support claims.

**Exit:** advertised desktop/mobile packages link and execute in real consumers. Device/simulator distinctions and Android 16 KiB-page compatibility are verified. Missing hardware blocks the corresponding support claim. Tests T01/T08/T12.

Implementation notes: authored numeric examples, worker revision handling and quotas are present. Per-unit invariant checkpoints compare phase, RNG, domain/cardinality and search state; deterministic fixtures cross the native/Wasm boundary. Model byte queries and caller allocation accounting cover storage metrics. Local build metadata and CI definitions are present; hosted runner/SDK execution remains unverified. No third-party implementation was copied and no license is presumed.

### M8 — Qualification and first release

- [ ] Run the complete validation matrix for each enabled profile.
- [x] Resolve correctness, lifetime, overflow and instrumentation failures; retain regression fixtures and identify any tooling coverage gaps.
- [x] Qualify each shipped optimization mode separately; compare status/solution/work vectors and all explicit failure paths.
- [x] Document compiler pin, upgrade procedure, C ABI version and Zig source compatibility policy.
- [x] Record model/compiler options, final artifact sizes, dependency lists and runtime measurements.
- [ ] Set tested minimum platform versions and expected workload envelope.
- [x] Document API migration policy, all resource/limit states, threading contract and preparation costs.
- [x] Freeze initial examples, package contents and checksums; verify clean consumer builds from release artifacts.
- [ ] Review licensing/attribution and source distribution; tag/publish only through separately authorized release actions.

**Exit:** every advertised capability has its required passing evidence. If a footprint target is missed, document a scope/profile change or revised target before accepting the release; never silently exclude required exports or dependencies from accounting.

Remaining gates are intentional: locally generated packages are not published releases; simulator/emulator execution is not physical-device qualification. Desktop profile/mode checks, installed-asset Chromium/Firefox checks and local package consumers pass. Windows/MSVC execution, Safari, mobile browsers, physical-device lifecycle/thermal tests, Android 16 KiB execution and minimum-OS testing remain open. License selection remains with the owner. See [qualification report](./QUALIFICATION.md) for evidence and exact limits.

## 4. Meaningful test-first workflow

For each solver behavior: state the invariant, create an independent expected-result fixture, implement the smallest vertical slice, then add randomized small-model coverage. Avoid tests that merely reproduce internal code. Preserve a failing seed/model for every discovered correctness defect.

Run focused suites on each change and broader gates at milestones. Do not repeatedly rerun expensive platform matrices after documentation-only changes. Propagation/trail/state-machine changes do justify the full semantic and pause/resume suite.

Suggested commit-sized slices: checked bitsets; relation compiler; immutable model lifecycle; resumable initialization; arc revision; queue scheduling; trail restoration; complete branching; WFC topology; worker wrapper. Keep each slice reviewable and use Conventional Commits when implementation begins.

Use Zig tests for focused behavior, independent enumeration for semantics, and real C/foreign consumers for the boundary. `zig fmt --check` and clean builds are implementation gates. Allocator leak/failure tools supplement workspace canaries; they do not prove absence of use-after-free or solver correctness. Only claim sanitizer coverage after demonstrating that the pinned toolchain instruments Zig code, not merely its C harness.

## 5. Risk register

| Risk | Detection | Planned response |
|---|---|---|
| Zig compiler/std API changes | Pinned-version upgrade branch and full gates | Upgrade deliberately; avoid unnecessary compatibility wrappers |
| Cross-toolchain native link failure | M0 NDK/Apple/MSVC consumer probes | Freeze verified object/link recipes before solver work |
| Panic treated as recoverable FFI error | Invalid-input, OOM and build-mode tests | Explicit status mapping; isolate defect traps in harness tests |
| Wasm allocator/runtime assumptions | Fixed-memory failure/reuse and import audit | Qualify direct bridge early; record any fallback as a design change |
| Unsound pruning or restoration | Enumeration and checkpoint invariants | Block feature release; keep minimal failing fixture |
| Work budget hides a long loop | Quantum-1 phase coverage and target timing | Add internal cursor/work accounting; classify preparation as blocking |
| Search memory explodes | Trail high-water and capacity sweeps | Return resource limit; tune representation before adding counters |
| Foreign host frees live state | Lifecycle/worker teardown tests | Explicit model/workspace ownership; owner-thread teardown |
| Small build retains unused modules | Symbol map, dependency and size audit | Split targets/registries; preserve feature parity in comparisons |
| WFC quotas count wrong entities | Tile-to-variant oracle | Explicit mapping; postpone overlapping output counts |
| Mobile/browser support is assumed | Real consumer/device matrix | Withhold unverified target labels |
| Scope expands into a large general solver | Milestone review of new constraint families | Require a concrete synthesis/app workload and measured budget |

## 6. Follow-on backlog

After the first release, prioritize using measured workloads:

1. Overlapping-pattern extraction and reconstruction, with explicit pattern/output semantics.
2. Connectivity and path constraints with defined terminals and traversability.
3. AC-4 or sparse relation representations, tested against the same models and budgets.
4. Incremental repair after edits, with an explicit preservation objective/policy.
5. Optional entropy/priority heuristics and output-distribution studies.
6. Stable model asset format, engine packages, diagnostics and optional generic-solver exporters.

No follow-on feature is a prerequisite for the initial architecture to be useful. Do not implement public plugin ABI, clause learning or scheduling merely to increase the algorithm count.
