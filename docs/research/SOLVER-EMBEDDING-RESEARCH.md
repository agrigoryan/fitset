# Embedding constraint solvers in games, mobile apps and browsers

Research for Aram Grigoryan • 6 September 2026 • Architecture evaluation; no implementation or benchmarks

## Decision

**Keep OR-Tools CP-SAT, Gecode and Pumpkin’s core on the general-purpose shortlist.** Their strengths differ: CP-SAT has an existing C solve interface and mature desktop distribution; Gecode offers a modular C++ library and a concrete browser route; Pumpkin has a Rust core with explicit WebAssembly support. None has a verified, ready-made distribution covering all the requested app targets.

For Model Synthesis specifically, **libwfc** has the simplest existing C-facing integration for 2D overlapping images; **ghx_proc_gen** is the strongest native Rust candidate for authored 2D/3D tiles. **DeBroglie deserves a higher ranking for Unity** than it does for a universal native library: its author explicitly documents Unity integration. These are engineering judgments, not speed or binary-size rankings. Evidence and qualifications appear below.

Two corrections to the earlier assessment:

- **CP-SAT already has an upstream C API.** We need to evaluate and adapt its contract, rather than assume a C interface must be invented entirely. [Google, CP-SAT C header](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/c_api/cp_solver_c.h).
- **Pumpkin deliberately targets Wasm in its core.** Its configured CI runs Wasm tests under Node. This does not cover the complete facade package, browser integration or mobile builds. [ConSol Lab, CI definition](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/master/.github/workflows/ci.yml).

My proposed evaluation order is **CP-SAT versus Gecode for a general C-facing library**, with **Pumpkin core as the Rust alternative**. For a narrower synthesis product, compare one specialist with the selected general solver. Do not begin by implementing adapters for every candidate.

## Scope and evidence standard

Assumptions: execution inside the app, offline after assets are available; C++ acceptable behind a C ABI; desktop, Android, iOS and browser considered separately. Browser includes standalone JavaScript applications and game-engine exports. Consoles remain unverified: proprietary SDK access and engine/vendor requirements were outside this public-source research.

“Embeddable” has several independent requirements: a callable library, target-compatible dependencies, useful ownership and cancellation semantics, acceptable resource use, and a distributable build. A supported compiler target alone establishes none of the others.

Evidence labels used below:

| Label | What it establishes |
|---|---|
| **Distributed** | Upstream documents or publishes a usable package/interface for that environment |
| **Configured** | A target-specific build recipe or CI job exists; its latest successful execution was not independently verified |
| **Ecosystem route** | A named downstream project provides the integration, separate from solver upstream support |
| **Port candidate** | Source/API inspection suggests a route; no target build or runtime success established here |
| **Unverified** | Insufficient evidence for a useful deployment claim |

No code was built, installed or executed for evaluation. Binary size, startup, memory, cancellation latency and thermal impact remain unmeasured. Absence statements are bounded to the reviewed documentation, manifests, workflows and release listings. Living source was inspected on the research date; development branches must not be confused with released packages.

## General-purpose solver matrix

| Solver | Native desktop / game integration | Android and iOS | Browser / Wasm | Main integration concern |
|---|---|---|---|---|
| **OR-Tools CP-SAT** | Distributed C++ libraries; upstream serialized C solve API | Port candidates; no mobile assets in reviewed v9.15 release | Experimental upstream build; third-party browser package | Dependency graph, result ownership, synchronous solve, wrapper lifecycle |
| **Gecode** | C++ library, static/shared builds, component targets | Android ecosystem recipe via Termux; iOS unverified | Gecode through official MiniZinc browser ecosystem | Own C facade; direct browser API differs from MiniZinc route |
| **Pumpkin** | Rust library; desktop binding CI configured | Port candidates; no mobile package/CI established | Core Wasm tests configured under Node | Core versus facade dependencies; own C/browser bindings |
| **Aries** | Rust library; desktop-oriented CI/distribution | Port candidates; target testing required | Port work, especially clocks and parallel execution | Process-wide configuration and platform assumptions |
| **Chuffed** | C++ library with desktop build CI configured | Port candidates; no app package established | Included in MiniZinc’s Wasm build route | Global mutable engine/SAT state complicates native independent instances |
| **Choco** | Distributed Java library; natural JVM integration | Android compatibility audit; no verified iOS route | No verified browser deployment located | Java runtime/APIs and dependencies; no native C ABI |

Desktop and build evidence: [OR-Tools C++ installation](https://developers.google.com/optimization/install/cpp), [OR-Tools v9.15 release](https://github.com/google/or-tools/releases/tag/v9.15), [Gecode build guide](https://raw.githubusercontent.com/Gecode/gecode/main/docs/cmake-build.md), [Pumpkin CI](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/master/.github/workflows/ci.yml), [Aries CI](https://github.com/plaans/aries/blob/1d300be27f0e0a60586e945863900ed1fa3bd0a5/.github/workflows/aries.yml), [Chuffed CMake](https://github.com/chuffed/chuffed/blob/f698d5623bb0c2bcd497388ba966f0436d62caf4/CMakeLists.txt), [Choco parent manifest](https://raw.githubusercontent.com/chocoteam/choco-solver/master/pom.xml). Browser and mobile evidence is detailed in the solver assessments below.

### OR-Tools CP-SAT: stronger embedding support than previously credited

The upstream C API accepts serialized `CpModelProto` and `SatParameters`, returning serialized `CpSolverResponse`. It exposes an opaque environment, interruptible solve and `SolveCpStopSearch`. This provides a useful coarse interface across languages, but no high-level model-building functions or solution-progress callback in that small header. A richer adapter can still use the C++ API. Source availability does not establish a stable binary ABI across releases or symbol availability in every prebuilt package. [CP-SAT C interface](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/c_api/cp_solver_c.h).

The implementation uses fatal `CHECK` operations for protobuf parsing and serialization. It returns a malloc-backed buffer without a corresponding release function in that header. Our adapter should validate inputs, define error behavior and expose a matching result-release operation. An outer exception handler does not turn a fatal check into a recoverable error. [C implementation](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/c_api/cp_solver_c.cc).

Use one environment per solve as the conservative initial contract. Upstream’s Go wrapper does that, frees response memory, and synchronizes stopping against environment destruction. Follow those lifecycle principles; do not destroy an environment while solving or assume a cancelled environment is a resettable session. [Google’s Go wrapper](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/go/cpmodel/cp_solver.go).

For browsers, Google includes an Emscripten workflow explicitly marked experimental and manually triggered. Separately, Axel Wickman’s `or-tools-wasm` offers a TypeScript CP-SAT interface and browser demonstration. Its browser runtime requires cross-origin isolation for Wasm threads, even though an individual solve can request one search worker. This is a downstream integration to evaluate, not an official Google browser-support promise. [Upstream Wasm workflow](https://raw.githubusercontent.com/google/or-tools/stable/.github/workflows/amd64_web.yml), [Axelwickm/or-tools-wasm](https://github.com/Axelwickm/or-tools-wasm).

Mobile remains a build project. The reviewed v9.15 assets cover desktop platforms and bindings, not Android/iOS app packages. macOS ARM64 binaries cannot be treated as iOS binaries. Existing source cross-compilation discussions establish integration work, not a current tested mobile SDK. [Upstream release](https://github.com/google/or-tools/releases/tag/v9.15).

### Gecode: strong candidate for an owned native library

Gecode exposes static/shared builds and CMake component targets. A selected integer/search build can exclude the GUI, profiler, FlatZinc frontend and unneeded floating-point support. Qt is optional, not an unavoidable dependency of ordinary integer solving. The reviewed main-branch guide uses C++17 and CMake 3.21; its options should be applied only to a matching revision. [Gecode CMake guide](https://raw.githubusercontent.com/Gecode/gecode/main/docs/cmake-build.md).

Browser feasibility is concrete: MiniZinc JS provides a browser API, a Gecode example, worker/Wasm/data artifacts and instructions for fetching Wasm solver archives. That route includes a modeling/compiler layer. It does not expose every Gecode C++ brancher interface to JavaScript. A direct Gecode+C facade could avoid that frontend, but would be our own integration. [MiniZinc team, JavaScript interface](https://github.com/MiniZinc/minizinc-js).

Termux packages Gecode for Android with native dependencies and selected features disabled. That is useful evidence of Android compilation; a Termux package is not an Android app AAR or Unity plugin. No equivalent maintained iOS artifact was established in this review. [Termux maintainers, Gecode recipe](https://github.com/termux/termux-packages/blob/master/packages/gecode/build.sh).

### Pumpkin: evaluate the core, not the entire development package

Pumpkin’s core manifest contains Wasm-specific clock and randomness dependencies: `web-time` and `getrandom` with `wasm_js`. Combined with the configured Node/Wasm tests, this is substantially stronger evidence than merely saying Rust compiles to Wasm. It is still narrower than successful execution of our full model compiler and solver in Safari, Chrome or a game-engine export. [Pumpkin core manifest](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/master/pumpkin-crates/core/Cargo.toml).

The facade package is different. Its manifest includes `signal-hook` and CLI-oriented dependencies. Its build script invokes Git and normally compiles C/C++ checker executables; `NO_CHECKERS=true` skips those checker builds. These are build/dependency concerns, not proof that deployed solving requires those executables. A wrapper over core plus the necessary constraint, propagator and conflict-resolver crates is the cleaner candidate to investigate. [Facade manifest](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/master/pumpkin-solver/Cargo.toml), [build script](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/master/pumpkin-solver/build.rs).

No general-purpose C ABI or ready-made mobile package was located. A Python `cdylib` is a Python extension, not automatically a platform-neutral C interface. Our C facade, host ownership model and browser adapter would remain new work. The current core/facade organization is a development-source finding; pin its revision before designing against it.

### Aries, Chuffed and Choco: viable in narrower roles

**Aries** owns model and reasoning state per solver, with interrupt signals and deadline/decision/conflict limits. It also uses process-wide environment parameters. Its portfolio uses standard Rust threads and Crossbeam channels; its solver contains standard-clock calls. Browser adaptation needs to address those assumptions. Do not attribute unrelated server dependencies to the solver crate or assume that disabling a portfolio resolves every Wasm issue. [Aries solver and controls](https://raw.githubusercontent.com/plaans/aries/1d300be27f0e0a60586e945863900ed1fa3bd0a5/solver/src/solver/solver_impl.rs), [portfolio source](https://github.com/plaans/aries/blob/1d300be27f0e0a60586e945863900ed1fa3bd0a5/solver/src/solver/parallel/parallel_solver.rs).

**Chuffed** has a real C++ library target, but its implementation relies on a global engine and other global solver state. A thin C wrapper cannot provide independent concurrent instances simply by allocating another handle. Separate Wasm module instances with separate memory are a possible isolation design; a reusable native in-process API needs deeper state/lifecycle work. MiniZinc’s Wasm build includes Chuffed, so “cannot run in a browser” would be incorrect. [Global engine interface](https://raw.githubusercontent.com/chuffed/chuffed/develop/chuffed/core/engine.h), [MiniZinc browser build](https://github.com/MiniZinc/minizinc-js).

**Choco** is most natural when the host already uses a JVM. Reviewed source declares Java 17, with Java dependencies including automaton, JGraphT and `sizeof`. Android requires compatibility checks against its runtime and supported APIs; desktop Java compatibility is insufficient evidence. An iOS/browser translation or alternative runtime would be a separate integration project. Its configurable stopping criteria are useful, but do not solve distribution across these targets. [Parent manifest](https://raw.githubusercontent.com/chocoteam/choco-solver/master/pom.xml), [solver dependencies](https://raw.githubusercontent.com/chocoteam/choco-solver/f210dc0aac61ceb0f8dc38d31d49cdbe785276c8/solver/pom.xml).

## Dedicated synthesis libraries

| Library | Embedding advantages | Target evidence and remaining work |
|---|---|---|
| **libwfc — C** | Existing opaque-state C API; input/output buffers; allocator/RNG hooks; no core file I/O | Native build/test recipes; mobile and browser ports unverified. Narrow 2D overlap scope |
| **ghx_proc_gen — Rust** | Independent core, optional Bevy support, owned generator, shared rules, stepping | Native game-oriented API; no mobile/browser build evidence found. Own C ABI and browser dependency configuration |
| **gridbugs/wfc — Rust** | Core separate from image helpers; explicit `js` randomness feature; optional parallelism | Desktop CI configured; browser/mobile execution unverified. Own bindings |
| **fast-wfc — C++** | Static/shared CMake library; instance PRNG; public observation/propagation operations | No mobile/browser recipe established. C wrapper and target packaging |
| **Merrell model-synthesis — C++** | Original block-modification algorithm already implemented | Research application needs extraction from I/O/configuration and a portable ownership API |
| **DeBroglie — C#** | Documented Unity integration; `netstandard2.0` core; step API and backtracking | Specific IL2CPP/mobile/browser builds unverified; managed-host route rather than universal C ABI |

Source basis: [libwfc header](https://raw.githubusercontent.com/vplesko/libwfc/main/wfc.h), [ghx manifest](https://raw.githubusercontent.com/Henauxg/ghx_proc_gen/main/ghx_proc_gen/Cargo.toml), [gridbugs manifest](https://raw.githubusercontent.com/gridbugs/wfc/master/wfc/Cargo.toml), [fast-wfc build](https://github.com/math-fehr/fast-wfc/blob/master/CMakeLists.txt), [Merrell application project](https://github.com/merrell42/model-synthesis/blob/master/Model%20Synthesis.vcxproj), [DeBroglie installation](https://boristhebrave.github.io/DeBroglie/articles/index.html).

**libwfc is unusually convenient at the ABI boundary.** Its state creation, stepping, cloning and freeing operations already match a typical embedded C library. However, its default randomness uses process-wide C `rand()`. Use the supplied context-based RNG hook for independent streams. Backtracking is supplied by its applications, not its core. Its small source interface suggests a low integration burden, not a measured small binary or bounded memory use. [C contract and implementation](https://raw.githubusercontent.com/vplesko/libwfc/main/wfc.h).

**ghx is attractive for native Rust games.** Bevy is optional. Its dependency list includes ordinary heap-using Rust libraries, channels and randomness; it is not a `no_std` kernel. Seeded generation exists, but selecting a seed does not itself make the dependency graph compile for a browser. No browser feature or target CI was established. Channels used for notifications should not be confused with a mandatory internal worker pool. [Manifest](https://raw.githubusercontent.com/Henauxg/ghx_proc_gen/main/ghx_proc_gen/Cargo.toml), [generator API](https://raw.githubusercontent.com/Henauxg/ghx_proc_gen/main/ghx_proc_gen/src/generator.rs).

**gridbugs has a more explicit browser configuration hook:** `js` enables `getrandom/js`, while Rayon is optional. Start a browser evaluation without its parallel feature. Its desktop workflow covers Windows, macOS and Ubuntu, but this review established configuration rather than passing runs. [Manifest](https://raw.githubusercontent.com/gridbugs/wfc/master/wfc/Cargo.toml), [test workflow](https://github.com/gridbugs/wfc/blob/main/.github/workflows/test.yml).

**fast-wfc and Merrell differ in library readiness.** fast-wfc already builds a library; its public `observe()` and `propagate()` can support scheduling between rounds. Several allocating operations are `noexcept`, limiting recoverable allocation-error handling. Merrell exposes application-oriented pointers/timing arguments and blocking synthesis; extracting a reusable API is more work. [fast-wfc interface](https://raw.githubusercontent.com/math-fehr/fast-wfc/master/src/include/wfc.hpp), [Merrell synthesizer interface](https://github.com/merrell42/model-synthesis/blob/master/src/synthesizer.h).

**DeBroglie is a serious Unity candidate.** The core targets .NET Standard 2.0 and declares no package references in the inspected project file. Its author recommends copying the DLL or source into Unity’s Assets directory, with no Unity package provided. This establishes intended Unity use, not successful builds for every Unity export target. In a Unity app, judge incremental solver cost against the runtime already present; comparing a standalone .NET deployment against a bare C library would answer a different question. [Project file](https://raw.githubusercontent.com/BorisTheBrave/DeBroglie/master/DeBroglie/DeBroglie.csproj), [installation documentation](https://boristhebrave.github.io/DeBroglie/articles/index.html).

## Runtime control: the most important game-specific distinction

Four capabilities need separate acceptance criteria: independent instances, background execution, cancellation, and resumable bounded work. None implies the others.

| Solver/API | Available control | Consequence for app scheduling |
|---|---|---|
| CP-SAT | Synchronous solve, cooperative stop, time/search parameters | Worker execution; synchronize cancellation and destruction |
| Gecode | Next-solution calls, stop objects, node/failure/time limits | Stopping does not interrupt propagation or recomputation |
| Pumpkin core | Extensible termination predicate polled by search | Cancellation possible; no verified bounded/resumable step contract |
| Aries | Interrupt channel and absolute search limits | Cooperative control; adapt platform clock/thread assumptions |
| Choco | Stop criteria and successive solution search | Next solution can still require a long search |
| Chuffed | Search/time controls; global state | Native isolation/lifecycle work before independent-job API |
| ghx / libwfc / gridbugs / fast-wfc / DeBroglie | Operations advancing one generation round | Stop between calls; a round may propagate widely |
| Merrell application | Blocking synthesis entry point | Needs a new control boundary or background job integration |

CP-SAT’s shared time limit is polled; Gecode explicitly excludes propagation and recomputation from interruption. Pumpkin offers `TerminationCondition::should_stop`; this establishes a cancellation hook, not a hard deadline. [CP-SAT time-limit machinery](https://raw.githubusercontent.com/google/or-tools/stable/ortools/util/time_limit.h), [Gecode search contract](https://raw.githubusercontent.com/Gecode/gecode/main/gecode/search.hh), [Pumpkin termination trait](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/6951e339bcdf341ff0fe92dec6005259c6fb0704/pumpkin-crates/core/src/engine/termination/mod.rs).

The other controls are visible in [Choco search](https://github.com/chocoteam/choco-solver/blob/f210dc0aac61ceb0f8dc38d31d49cdbe785276c8/solver/src/main/java/org/chocosolver/solver/Solver.java), [gridbugs operations](https://github.com/gridbugs/wfc/blob/main/wfc/src/wfc.rs), [DeBroglie propagator](https://github.com/BorisTheBrave/DeBroglie/blob/master/DeBroglie/TilePropagator.cs), and the solver interfaces cited above.

**One step is not a millisecond budget.** ghx explicitly notes that one selection/propagation call can determine multiple cells. The same architectural concern applies whenever a step runs propagation to completion. A “2 ms per frame” wrapper that checks time only between large steps cannot guarantee that limit. [ghx stepping contract](https://raw.githubusercontent.com/Henauxg/ghx_proc_gen/main/ghx_proc_gen/src/generator.rs).

Proposed native policy: a bounded application job queue, one owner per live solver, and one solver search worker initially. Permit more internal parallelism only when measured alongside the game’s own workers. Return results to the UI/render thread; do not mutate engine objects from solver callbacks. Give cancellation its own handle/lifetime, and discard results from superseded job IDs. These are recommended adapter rules, not built-in guarantees.

## Native app and game-engine packaging

A C ABI is a shared interface design, not one binary for every platform. Rust `staticlib` and `cdylib` are appropriate outputs for foreign hosts; a Rust `dylib` is a different artifact. Hide Rust/C++ container layouts behind opaque handles and fixed-width fields. [Rust Reference, linkage](https://doc.rust-lang.org/reference/linkage.html).

| Host | Recommended integration shape | Specific validation |
|---|---|---|
| Native C/C++ game | Selected static library or shared plugin | Toolchain/runtime compatibility, symbols, independent jobs |
| Unity | C ABI through native plugin, or DeBroglie as managed library | Editor and actual player builds; IL2CPP, stripping, callbacks, web toolchain |
| Unreal | Third-party module/plugin around native library | Runtime dependency staging, C++ settings and target builds |
| Godot | GDExtension or custom engine module | Platform-specific binaries; web extension/export requirements |
| Swift / iOS | C-facing static libraries packaged as XCFramework | Device and simulator variants, ownership, background-job behavior |
| Kotlin / Android | NDK library with coarse JNI bridge | ABI packaging, C++ runtime, page alignment, JNI lifetime |
| Browser JavaScript | Wasm module plus worker/JS adapter | Loading, memory views, cancellation, CSP/hosting configuration as applicable |

**Unity:** native plugins are documented; Web plugins must be compiled with the Emscripten version compatible with the selected Unity editor. A standalone Rust `wasm-bindgen` package is not automatically a Unity-linkable Wasm archive. Unity’s web documentation distinguishes native C/C++ threading from unsupported managed C# threads. Coroutines or async syntax cannot make an unyielding solver call run incrementally. [Unity native plugins](https://docs.unity3d.com/6000.0/Documentation/Manual/plug-ins-native.html), [Web plugin toolchain](https://docs.unity3d.com/6000.0/Documentation/Manual/webgl-native-plugins-with-emscripten.html), [Unity 6.0 Web limitations](https://docs.unity3d.com/6000.0/Documentation/Manual/webgl-technical-overview.html).

**Unreal and Godot:** Unreal documents library staging and RTTI compatibility issues. Godot requires extensions to be compiled specifically for Web and its current stable documentation requires cross-origin isolation when extension support is enabled. Godot’s browser support therefore needs its own acceptance target, rather than inheriting success from a standalone JavaScript demo. [Epic, third-party library integration](https://dev.epicgames.com/documentation/en-us/unreal-engine/integrating-third-party-libraries-into-unreal-engine), [Godot, Web export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html).

**iOS:** package device and simulator libraries as separate XCFramework variants. Apple documents both static and dynamic frameworks; static linking is a useful proposal here, not the only permitted form. ARM64 architecture alone does not identify the target platform. [Apple, multiplatform binary frameworks](https://developer.apple.com/documentation/xcode/creating-a-multi-platform-binary-framework-bundle).

**Android:** use compatible NDK/C++ runtime choices across linked dependencies. A pure C facade does not remove C++ runtime requirements inside CP-SAT or Gecode. Keep JNI calls coarse and specify buffer/thread ownership. Include 16 KB page-size compatibility in acceptance; current Android documentation states a February 1, 2027 update-enforcement date for the relevant Google Play requirement. [Android C++ support](https://developer.android.com/ndk/guides/cpp-support), [JNI guidance](https://developer.android.com/ndk/guides/jni-tips), [16 KB support, inspected September 2026](https://developer.android.com/guide/practices/page-sizes).

Rust lists Android/iOS targets, but that compiler support is only the starting point for Pumpkin, Aries and the synthesis crates. Their selected dependency graph and wrapper still require actual target builds. [rustc platform support](https://doc.rust-lang.org/rustc/platform-support.html).

## Browser architecture and cancellation

**Recommended baseline: a single-threaded solver inside a dedicated Web Worker.** This keeps long computation away from the page’s UI without requiring shared-memory solver threads. Ordinary message-based workers and shared-memory Wasm threading are different mechanisms. This is a proposed deployment baseline; some existing packages, including the reviewed OR-Tools Wasm package, require a threaded build instead.

Emscripten pthreads use shared memory and require cross-origin isolation. Its documentation also warns about blocking the browser main thread and states that threaded and non-threaded fallback require separate builds. Treat those hosting requirements as product constraints, especially for embedded games. [Emscripten pthreads documentation](https://emscripten.org/docs/porting/pthreads.html).

Cancellation has a subtle limitation: posting a “cancel” message cannot interrupt a synchronous solve that never returns to that worker’s event loop. Choose one of these designs:

1. Return between bounded batches and handle messages between them.
2. Use a shared atomic cancellation flag when the deployment supports shared memory.
3. Terminate a disposable dedicated worker, accepting loss of its current state and normal cleanup callbacks.

The first two require solver integration; the third is a host-level fallback. Worker termination is immediate and does not give the worker a chance to finish. Emscripten Asyncify/JSPI can support yielding, but require actual suspension points; Asyncify also adds instrumentation cost. [MDN, worker termination](https://developer.mozilla.org/en-US/docs/Web/API/Worker/terminate), [Emscripten asynchronous code](https://emscripten.org/docs/porting/asyncify.html).

Also separate **browser Wasm**, **Node Wasm**, **WASI**, and **engine-linked Wasm**. The Rust `wasm32-unknown-unknown` standard library has unavailable operations: filesystem APIs fail and ordinary thread spawning panics. Pumpkin’s target-specific dependencies address some of this explicitly; other crates need individual inspection. [rustc Wasm target documentation](https://doc.rust-lang.org/stable/rustc/platform-support/wasm32-unknown-unknown.html).

For data transfer, prefer bulk numeric buffers or a versioned serialized model. Define 64-bit integer representation explicitly instead of silently converting every solver integer to a JavaScript Number. Reacquire JavaScript views after operations that may grow Wasm memory. Avoid repeated per-cell/per-constraint foreign callbacks. [Emscripten interoperability and memory guidance](https://emscripten.org/docs/porting/connecting_cpp_and_javascript/Interacting-with-code.html).

## Footprint, dependencies and licensing

There is no defensible numeric size ranking from this research. A release archive can contain multiple bindings, examples, debug data and dependencies; its size is not the amount added to an app. Equally, a short C header can allocate large per-model support tables.

Build-reduction opportunities are nevertheless concrete:

| Candidate | Components to inspect or exclude for our use case |
|---|---|
| CP-SAT | Unused language wrappers, samples, tests, FlatZinc, MathOpt and optional external solvers; retain actual CP-SAT dependencies |
| Gecode | GUI/Qt, profiler, frontend and unneeded variable types; retain selected kernel/model/search modules |
| Pumpkin | Prefer library crates over CLI facade; separate proof/checker tooling from deployment |
| ghx / gridbugs | Optional engine/image integration, debug names/traces and parallel retry |
| libwfc / fast-wfc | Use core only; image file handling and example UI remain outside |
| DeBroglie / Choco | Measure incremental cost in an existing managed host; otherwise include required runtime cost |

OR-Tools offers component switches but does not thereby promise a minimal CP-SAT-only artifact from a single flag. Abseil, Protobuf and the solver’s actual internal dependencies remain relevant. Gecode similarly exposes modules and optional external dependencies. [OR-Tools CMake](https://github.com/google/or-tools/blob/stable/CMakeLists.txt), [Gecode build guide](https://raw.githubusercontent.com/Gecode/gecode/main/docs/cmake-build.md). Emscripten documents size optimization and link-time optimization; their effect on these workloads must be measured. [Emscripten optimization guidance](https://emscripten.org/docs/optimizing/Optimizing-Code.html).

The reviewed solver cores use permissive licenses: CP-SAT Apache-2.0; Gecode/Chuffed MIT; Pumpkin/Aries MIT or Apache-2.0; Choco BSD-3-Clause. The dedicated synthesis cores likewise identify MIT or MIT/Apache licensing. Those declarations do not settle bundled dependencies or example assets. [Earlier source-by-source license comparison](./CSP-RESEARCH.md), [synthesis license scope](./MODEL-SYNTHESIS-RESEARCH.md).

Two distribution paths need particular attention:

- **MiniZinc JS is MPL-2.0**, distinct from Gecode’s MIT license. Mozilla describes file-level obligations and allows combination with proprietary code under the relevant conditions; this is not a blanket requirement to publish an entire game. [MiniZinc JS license](https://github.com/MiniZinc/minizinc-js/blob/develop/LICENSE), [Mozilla MPL FAQ, updated 30 January 2024](https://www.mozilla.org/en-US/MPL/2.0/FAQ/).
- **The reviewed OR-Tools Wasm package advertises bundled GLPK.** Upstream OR-Tools explicitly keeps GLPK off by default because it is GPLv3. Do not classify that entire downstream artifact as permissively licensed solely from its repository’s Apache notice. Inspect the actual linked components; a selected CP-SAT build avoids adopting unrelated solver backends. No binary-composition or compliance audit was performed. [Package’s supported backends](https://github.com/Axelwickm/or-tools-wasm), [upstream dependency switch and license note](https://github.com/google/or-tools/blob/stable/CMakeLists.txt).

## Proposed embedding contract and acceptance work

The public library should own a versioned interface, not expose arbitrary backend internals. Proposed minimum contract:

- Opaque model, job and result handles; explicit retain/free or single-owner rules.
- Bulk model/rule input and result arrays, stable integer widths, checked lengths.
- No exceptions or panics crossing the foreign boundary; documented remaining fatal failures.
- Cancellation distinct from timeout, unsatisfiable, invalid input and a failed synthesis attempt.
- Caller-selected concurrency; no implicit use of every CPU.
- Seed plus recorded backend/version/options; no untested promise of cross-platform identical outputs.
- Optional capabilities for stepping, progress and repair, with explicit granularity.
- No required process-global logging setup, signal-handler installation or file access for ordinary solving.

These are proposed requirements. An ABI wrapper cannot repair every backend property: Chuffed’s global state, fatal native checks, allocation termination and long propagation intervals need explicit treatment.

Before choosing the engine, perform a small, comparable acceptance study:

| Experiment | Evidence to collect |
|---|---|
| Minimal host + solver | Added stripped binary size; browser compressed transfer, compile and initialization time |
| Actual deployment matrix | Desktop x64/ARM64 as needed; Android ARM64; iOS device/simulator; Chrome/Firefox/Safari; selected engine exports |
| Representative synthesis/CSP models | Success within budget, preprocessing versus search time, peak memory, failure/retry cost |
| Interactive cancellation | Time from stop request to return during search and heavy propagation; race with completion/destruction |
| Repeated and concurrent jobs | Leaks, state contamination, RNG independence, bounded thread counts |
| Browser hosting modes | Ordinary worker without shared memory; threaded deployment with isolation; teardown and recreation |
| Mobile sustained workload | Frame impact, battery/thermal behavior, interruption and restart after app lifecycle changes |
| Error boundaries | Malformed input, large lengths, contradictory models, memory pressure and stale handles |

Do not adopt arbitrary hard size/latency limits before choosing representative devices and output sizes. Do require each candidate to report the same measurements. A tiny native test that only solves an unconstrained variable cannot validate a large overlapping-pattern generator.

## Final selection guidance

| Primary goal | First evaluation |
|---|---|
| Strong general solving with an existing coarse C interface | **OR-Tools CP-SAT** |
| Owned native C++ toolkit with custom branching and modular build | **Gecode** |
| Rust core shared between native and browser products | **Pumpkin core + selected library crates** |
| Authored 2D/3D tile synthesis in native Rust games | **ghx_proc_gen** |
| Minimal C integration for 2D overlapping synthesis | **libwfc** |
| Rust 2D overlap with explicit browser RNG configuration | **gridbugs/wfc** |
| Unity-focused synthesis with backtracking and global rules | **DeBroglie** |
| Existing general browser modeling API | **MiniZinc JS with Gecode**, while measuring frontend/payload cost |

For our original cross-platform library objective, **CP-SAT and Gecode remain the strongest immediate native candidates; Pumpkin has the most relevant Rust/Wasm-core evidence.** For games focused on local Model Synthesis, a dedicated generator may substantially reduce integration work. None should be chosen on language, competition medals or theoretical portability alone.

Research is complete at the source-evaluation level. The unresolved questions are empirical: exact supported revisions, target builds, binary composition, workload performance and cancellation latency. This Markdown report received structural checks; rendered visual review was unavailable. No solver implementation, bindings or build experiments were created.
