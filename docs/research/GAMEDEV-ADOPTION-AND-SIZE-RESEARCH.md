# Game use, modularity and embedded size of constraint solvers

Prepared for Aram Grigoryan · 6 September 2026 · Library architecture research; no product implementation.

**Custom WFC and game-specific constraint solvers have stronger documented shipped-game examples than CP-SAT in the evidence found. CP-SAT is demonstrably used for game-content research and prototypes; widespread commercial runtime adoption was not verified.** No representative market-share survey was found, so “most used” cannot responsibly become a numerical ranking.

For package design, **Gecode has the clearest selectable native components among the packages inspected; Pumpkin has useful Rust crate boundaries; OR-Tools offers granular Bazel targets but a broadly aggregated standard CMake library.** Small synthesis libraries have substantially narrower functionality. Actual artifact measurements below range from tens of kilobytes for a native WFC core to megabytes for general solvers, with materially different targets and configurations.

This extends [the embedding report](./SOLVER-EMBEDDING-RESEARCH.md) and [Model Synthesis research](./MODEL-SYNTHESIS-RESEARCH.md). Scope: discrete constraint solving and procedural content generation, rather than all game AI, physics or navigation. Evidence separates shipped runtime, authoring tools, research and tutorials. Temporary size probes were built for two small native libraries; no performance benchmark, mobile build or browser execution was performed.

## What game developers actually use

| Documented case | Solver or technique | What the evidence establishes |
|---|---|---|
| **Caves of Qud** | WFC inside a custom generation pipeline | Developer describes coarse architecture, WFC detail passes, then connectivity/population passes. WFC is one part of generation. [Brian Bucklew, GDC 2019](https://www.gdcvault.com/play/1025913/Math-for-Game-Developers-Tile) |
| **Bad North** | Bespoke WFC with navigability logic and retries | Shipped runtime island generation. Developer reports occasional long waits when generation repeatedly fails. [Oskar Stålberg interview, 2022](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making) |
| **Townscaper** | Custom interactive WFC | Regeneration follows player edits. Some visual mismatches are deliberately tolerated. Its practical contract differs from strict satisfaction of every adjacency. [Same developer interview](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making) |
| **City of Gangsters** | **CatSAT**, plus separate BotL social reasoning | Character-trait generation in a commercial game. CatSAT is a C# randomized logic solver, distinct from CP-SAT. [Horswill’s game-development resources, GDC 2023](https://ianhorswill.github.io/game-resources/) |
| **Ubisoft Bordeaux dungeon variations** | **Nacre**, XCSP3 models, custom connectivity propagator | Studio level-designer support tool used in pre-production. The paper does not establish shipped runtime deployment. [Glorian et al., CP 2021](https://www.labri.fr/perso/lsimon/downloads/papers/CP-2021-dungeon.pdf) |
| **Adrift** | **Choco** | Developer describes WFC-style room generation with additional constraints. Development implementation verified; shipment not established here. [Jeremy Rose, 2020](https://blog.nornagon.net/adrift-wfc-for-room-generation/) |
| **YORO** | **OR-Tools CP-SAT**, alongside other solver variants | Game PCG research implementation. Explicit backend code establishes CP-SAT identity. [Katz, Bateni and Smith, FDG 2024](https://arxiv.org/abs/2409.00837), [solver adapter](https://raw.githubusercontent.com/jediahkatz/you-only-randomize-once/main/src/solve.py) |
| **Some Fun With WFC** | **OR-Tools CP-SAT** | Working Python tutorial using `ortools.sat.python.cp_model`, constraints and objectives. Evidence of feasibility, not commercial adoption. [Macuyiko, 2024](https://blog.macuyiko.com/post/2024/some-fun-with-wave-function-collapse.html) |

The distinction between algorithms and packages matters. These WFC examples do **not** demonstrate adoption of libwfc, ghx_proc_gen or fast-wfc specifically. Likewise, an OR-Tools mention does not identify CP-SAT: OR-Tools contains several solver families. Adrift’s author recommends OR-Tools while documenting Choco as the actual implementation.

Artist-facing availability is another signal: Epic exposes an **experimental** Wave Function Collapse plugin, and SideFX Labs provides a 2D WFC node. These demonstrate established engine/tool workflows, without supplying adoption counts or proving that the tooling itself ships inside games. [Epic plugin documentation](https://dev.epicgames.com/documentation/unreal-engine/API/PluginIndex/WaveFunctionCollapse), [SideFX node documentation](https://www.sidefx.com/docs/houdini/nodes/sop/labs--2d_wavefunctioncollapse.html).

A valuable negative result comes from City of Gangsters. Its developers successfully generated personality traits with CatSAT, but a much larger family/population model became too slow and was replaced by forward simulation. The paper describes more than 1,200 people across over 100 families. Solver suitability depended on the subsystem and model, even within one game. [Zubek, Horswill, Robison and Viglione, AIIDE 2021](https://ianhorswill.github.io/Papers/AIIDE-21-CoG.pdf).

**Interpretation:** public production evidence favors purpose-built generation pipelines with explicit failure handling. It does not establish that custom WFC dominates all game development. No substantiated shipped-game use of Gecode, Chuffed, Pumpkin or Aries emerged in this bounded search; that is an evidence gap, not proof of non-use.

## Where CP-SAT fits

**Yes, CP-SAT is relevant to game development.** Verified PCG implementations settle technical feasibility. Its integer/Boolean modeling, feasibility solving and optimization can express combinations such as tile compatibility, exact counts and resource budgets. Application examples such as quest allocation, encounter balancing and content validation are recommendations inferred from these capabilities, not additional adoption claims. [Google’s CP-SAT guide](https://developers.google.com/optimization/cp/cp_solver).

I would prioritize it for:

- **Editor/build tools:** generate, validate or optimize content before packaging the game.
- **Loading screens or background jobs:** richer global requirements, with a measured latency budget and a fallback.
- **A reference backend:** check whether a specialized generator is failing because of search policy or because the model has no solution.

For frequent interactive generation, solver strength alone is insufficient. We need tail latency, cancellation response, memory, output diversity and integration cost. A time-limited CP-SAT run can finish with `UNKNOWN`; this is distinct from proven infeasibility. Setting a time limit does not promise a usable result. [Google’s statuses](https://developers.google.com/optimization/cp/cp_solver), [solver limits](https://developers.google.com/optimization/cp/cp_tasks).

Randomized search also needs its own evaluation. YORO studies how to shape statistical output in constraint-based PCG; a solver finding valid outputs is a different requirement from generating the intended variety. Competition results establish performance on the competition’s tasks, without answering deployment size or a particular game’s generation quality. [YORO, 2024](https://arxiv.org/abs/2409.00837).

## How modular are the packages?

Four different questions: can the API express separate algorithms; can the build omit components; can the linker discard unused code; can runtime options disable work? Only the middle two directly reduce deployed code. A runtime flag is not a build boundary.

### General solvers

Build snapshots were inspected at pinned revisions. These are source-level conclusions; they do not predict minimum linked bytes.

| Package / inspected snapshot | Useful packaging boundaries | Remaining coupling |
|---|---|---|
| **OR-Tools 9.15** | Optional backends, wrappers, MathOpt, FlatZinc, examples/tests can be excluded. Bazel exposes CP-SAT and narrower SAT targets. | Standard CMake aggregates many internal components into `ortools`; full CP-SAT’s inspected build dependency graph includes GLOP, Abseil and Protobuf. [CMake aggregation](https://github.com/google/or-tools/blob/98c165af62df62b3056c2ee0fca66b24e79097cb/cmake/cpp.cmake), [Bazel targets](https://github.com/google/or-tools/blob/98c165af62df62b3056c2ee0fca66b24e79097cb/ortools/sat/BUILD.bazel) |
| **Gecode 6.4.0** | Separate support, kernel, integer, search, set, float, MiniModel, driver, FlatZinc and GUI libraries. Explicit switches. | Components have dependencies; no inspected per-global-constraint switches within the integer library. [Gecode CMake](https://github.com/Gecode/gecode/blob/3e0e8ee76fb4ba01c53616dce02c0bb1a53f159e/CMakeLists.txt) |
| **Pumpkin 0.5 development tree** | Separate core, propagators, constraint posting, conflict resolvers and application/facade crates. | Constraint-posting crate depends on the propagators crate as a whole. Core includes proof/checking support and compression dependencies; actual retained code may be smaller. [Core manifest](https://github.com/ConSol-Lab/Pumpkin/blob/6951e339bcdf341ff0fe92dec6005259c6fb0704/pumpkin-crates/core/Cargo.toml), [constraints manifest](https://github.com/ConSol-Lab/Pumpkin/blob/6951e339bcdf341ff0fe92dec6005259c6fb0704/pumpkin-crates/constraints/Cargo.toml) |
| **Aries 0.6** | Solver crate usable without planner/server/RPC packages. | SAT, difference-logic and CP reasoners live together and are instantiated together; no per-reasoner feature switches. [Manifest](https://github.com/plaans/aries/blob/1d300be27f0e0a60586e945863900ed1fa3bd0a5/solver/Cargo.toml), [reasoners](https://github.com/plaans/aries/blob/1d300be27f0e0a60586e945863900ed1fa3bd0a5/solver/src/reasoners/mod.rs) |
| **Chuffed 0.14** | Core library distinct from FlatZinc frontend/executable; profiler and impact-branching switches. | Core bundles SAT, global constraints, MDD and MIP/simplex code; no inspected family-by-family build selection. [Chuffed CMake](https://github.com/chuffed/chuffed/blob/f698d5623bb0c2bcd497388ba966f0436d62caf4/CMakeLists.txt) |
| **Choco 6.0.1 repository** | Solver JAR separate from parsers/examples; ordinary and dependency-bundled assemblies. | Solver families share one Java module. Standard dependencies remain; shrinking/AOT requires separate verification. [Solver POM](https://github.com/chocoteam/choco-solver/blob/f210dc0aac61ceb0f8dc38d31d49cdbe785276c8/solver/pom.xml), [module declaration](https://github.com/chocoteam/choco-solver/blob/f210dc0aac61ceb0f8dc38d31d49cdbe785276c8/solver/src/main/java/module-info.java) |

**OR-Tools nuance:** `ortools_sat` is an internal OBJECT library in CMake, not an independently distributed shared library. A narrower Bazel build is possible, so “CP-SAT cannot be separated” would also be wrong. `BUILD_DEPS=OFF` means supplying dependencies externally; turning off optional MIP backends does not eliminate CP-SAT’s own LP machinery. Runtime settings that avoid LP do not remove compiled dependencies. [SAT CMake](https://github.com/google/or-tools/blob/98c165af62df62b3056c2ee0fca66b24e79097cb/ortools/sat/CMakeLists.txt), [root build options](https://github.com/google/or-tools/blob/98c165af62df62b3056c2ee0fca66b24e79097cb/CMakeLists.txt), [Bazel dependencies](https://github.com/google/or-tools/blob/98c165af62df62b3056c2ee0fca66b24e79097cb/ortools/sat/BUILD.bazel).

**Gecode profile:** direct integer modeling can select support + kernel + int + search, omitting GUI, FlatZinc, driver, set and float. Disable examples too, since they re-enable dependencies. MiniModel is optional; a prebuilt MiniModel can already depend on set/float, as the Debian measurements below demonstrate. Use component targets rather than the aggregate convenience target. [Pinned build configuration](https://github.com/Gecode/gecode/blob/3e0e8ee76fb4ba01c53616dce02c0bb1a53f159e/CMakeLists.txt).

**Pumpkin profile:** embed lower library crates instead of the CLI facade. The facade’s build script can compile checker executables; `NO_CHECKERS=true` skips those. Build-time compiler requirements do not mean a compiler must ship inside the app. Likewise, shared checking types are distinct from a checker application. [Facade build script](https://github.com/ConSol-Lab/Pumpkin/blob/6951e339bcdf341ff0fe92dec6005259c6fb0704/pumpkin-solver/build.rs), [checking support manifest](https://github.com/ConSol-Lab/Pumpkin/blob/6951e339bcdf341ff0fe92dec6005259c6fb0704/pumpkin-crates/checking/Cargo.toml).

### Dedicated synthesis libraries

| Package | Separation available | Implication |
|---|---|---|
| **libwfc** | Single C implementation header; allocator/RNG hooks; core separate from applications | Very small integration surface, but narrow 2D overlapping synthesis functionality. [Pinned header](https://raw.githubusercontent.com/vplesko/libwfc/a29656333f561d0826595d9e397a7d36c7ecc305/wfc.h) |
| **ghx_proc_gen 0.9** | Bevy/reflection optional; model names and debug traces selectable | Core avoids the engine dependency; still uses heap-oriented Rust dependencies including channels, arrays and randomness. [Manifest](https://raw.githubusercontent.com/Henauxg/ghx_proc_gen/main/ghx_proc_gen/Cargo.toml) |
| **gridbugs/wfc 0.10.7** | Core separate from image helpers; optional parallelism; `js` randomness feature | Useful engine-free core with explicit target options. [Core manifest](https://raw.githubusercontent.com/gridbugs/wfc/main/wfc/Cargo.toml) |
| **fast-wfc** | Static/shared core targets; three core translation units; model classes in headers | Examples and image handling stay outside; template instantiation adds code in the consuming application. [Build definition](https://raw.githubusercontent.com/math-fehr/fast-wfc/master/CMakeLists.txt) |
| **DeBroglie 2.1** | One .NET Standard 2.0 core assembly; no package references in inspected core project | Simple addition to an existing managed host; constraints/search are not separately feature-gated assemblies. [Project file](https://raw.githubusercontent.com/BorisTheBrave/DeBroglie/master/DeBroglie/DeBroglie.csproj) |
| **Merrell Model Synthesis** | Application-oriented project rather than packaged solver components | Extracting a portable library and excluding application facilities requires more integration work. [Application project](https://github.com/merrell42/model-synthesis/blob/master/Model%20Synthesis.vcxproj) |

CatSAT deserves a separate Unity/C# evaluation because of its documented game use and minimal Unity integration example. It is an additional candidate, not a substitute name for CP-SAT; its footprint was not measured in this pass. [Author’s repository](https://github.com/ianhorswill/CatSAT).

## Actual size evidence

**These are measured artifact sizes, not a controlled size ranking.** Targets, release options, functionality and wrappers differ. MB below means 1,000,000 bytes; KiB means 1,024 bytes. Native rows exclude host/system runtimes unless stated. Package archives, static archives, loaded library files, incremental executable size and peak RAM are different quantities.

### Native and managed artifacts

| Library / configuration | Measured bytes | What is included |
|---|---:|---|
| **libwfc**, local macOS ARM64, `-Os` | **18,400 B added to a minimal executable**; full public C API dylib **36,912 B** | Minimal static probe calls `wfc_generate`; dylib includes public API. System library excluded. Method below. |
| **fast-wfc**, local macOS ARM64, `-Os` | Core dylib **36,016 B** | Three core units only. **Excludes uninstantiated overlapping/tiled model classes**; not a complete image-generation pipeline. |
| **DeBroglie 2.1.0**, .NET Standard 2.0 | DLL **162,304 B** ≈ 158.5 KiB | Managed assembly; excludes .NET/Unity runtime and eventual IL2CPP-generated code. [Measured NuGet package](https://api.nuget.org/v3-flatcontainer/debroglie/2.1.0/debroglie.2.1.0.nupkg) |
| **Pumpkin 0.5.0**, Linux x86-64, CPython 3.11 | Extension **2,092,320 B** ≈ 2.09 MB | Solver plus Python binding; only bundled native object. Excludes Python/system runtime. **Not a standalone C ABI minimum.** [Release metadata](https://pypi.org/pypi/pumpkin-solver/0.5.0/json) |
| **Gecode 6.2.0-7**, Debian amd64, int + search | **10,810,224 B** ≈ 10.81 MB | Four libraries: int, search, kernel, support. Older distro build, not current upstream 6.4.0. [Exact Debian artifact](https://deb.debian.org/debian/pool/main/g/gecode/libgecode49t64_6.2.0-7_amd64.deb) |
| Same Gecode, MiniModel + search | **16,085,048 B** ≈ 16.09 MB | Seven Gecode libraries, including set/float. **MPFR and system runtime excluded.** [Package checksum/size listing](https://packages.debian.org/trixie/amd64/libgecode49t64/download) |
| **OR-Tools 9.15.6755**, Linux x86-64 wheel | `libortools.so.9` **33,175,344 B**; bundled native dependency closure **69,676,602 B** ≈ 69.68 MB | Distributed full-feature library plus 107 reachable bundled libraries, including optional solver backends. **Not a minimal CP-SAT build.** [Release metadata](https://pypi.org/pypi/ortools/9.15.6755/json) |

OR-Tools’ CP-SAT Python extension plus its bundled native dependencies totals **72,521,682 B**. Its whole compressed wheel is **29,821,193 B**. By comparison, Pumpkin’s wheel is **801,891 B**, DeBroglie’s NuGet package **87,651 B**, and Gecode’s Debian package **3,019,088 B**. These archive figures illustrate compression/packaging; they are not deployment budgets. The artifact sources are the same versioned distributions linked in the table.

The two local probes used Apple Clang 21.0.0, ARM64, `-Os -DNDEBUG`, no LTO, and `strip -x`. libwfc commit `a296563`; fast-wfc commit `0edfccf`. The libwfc baseline was **16,840 B**, the linked probe **35,240 B**: subtraction gives **18,400 B**, about **18.0 KiB**. Executable linking used dead stripping. Both baseline and libwfc probe returned success; fast-wfc received compile/link verification only. File sizes include Mach-O alignment/metadata; they exclude system libraries. Source: [libwfc pinned implementation](https://raw.githubusercontent.com/vplesko/libwfc/a29656333f561d0826595d9e397a7d36c7ecc305/wfc.h), [fast-wfc pinned source](https://github.com/math-fehr/fast-wfc/tree/0edfccf8f354da79b00ebfea7b1dbee5271e9c1f).

The static archives were **18,408 B** and **31,664 B**, respectively. Archive size is a build-input measurement; the executable delta is more relevant to static embedding. Neither tiny probe establishes mobile/Wasm size, realistic solve time, or memory consumption.

### Browser artifacts

| Published distribution | Raw Wasm | Locally gzip-9 compressed Wasm | Scope |
|---|---:|---:|---|
| **or-tools-wasm 0.9.1, CP-SAT JSPI** | **7,448,676 B** ≈ 7.45 MB | **2,621,672 B** ≈ 2.62 MB | Separate CP-SAT runtime; runtime JS adds 159,553 raw bytes. [Exact Wasm](https://unpkg.com/or-tools-wasm@0.9.1/build/javascript/wasm/cp_sat_runtime.wasm) |
| **Same package, CP-SAT Asyncify** | **11,962,161 B** ≈ 11.96 MB | **3,826,689 B** ≈ 3.83 MB | Alternative runtime; runtime JS adds 174,235 raw bytes. [Exact Wasm](https://unpkg.com/or-tools-wasm@0.9.1/build/javascript/wasm/cp_sat_runtime_asyncify.wasm) |
| **MiniZinc npm 4.5.2** | **18,852,156 B** ≈ 18.85 MB | **5,092,213 B** ≈ 5.09 MB | Compiler/multiple-solver environment, not a standalone Gecode or Chuffed core. Additional `.data`: 525,187 raw bytes. [Exact package](https://registry.npmjs.org/minizinc/-/minizinc-4.5.2.tgz) |

**The smaller CP-SAT variant is not universal.** Version 0.9.1 selects Asyncify on the browser main thread. In a worker it selects JSPI when `WebAssembly.promising` is available, otherwise Asyncify. The smaller module is therefore a conditional deployment option. This is a downstream port, not an official Google browser distribution. [Runtime selection source](https://unpkg.com/or-tools-wasm@0.9.1/build/javascript/browser/runtime_loader_core.js), [package metadata](https://registry.npmjs.org/or-tools-wasm).

The two CP-SAT Wasm/runtime-JS pairs total **7,608,229 B** and **12,136,396 B** raw. API wrappers, workers and shared loaders remain additional. The shared loader references other solver assets in its URL table; although runtime loading selects a solver, a bundler may emit more assets. **Complete application bundle size remains unmeasured.** The prior report’s GLPK caution applies to actual included/emitted components: finding GLPK elsewhere in this package does not establish that the separate CP-SAT Wasm contains it. [Shared asset loader](https://unpkg.com/or-tools-wasm@0.9.1/build/javascript/browser/runtime_loader.js), [CP-SAT entry point](https://unpkg.com/or-tools-wasm@0.9.1/build/javascript/browser/cp-sat.js).

MiniZinc’s Wasm + data + worker + ESM wrapper total **19,548,206 B** raw. Its entire npm archive is **5,462,478 B** compressed. The separately gzip-compressed Wasm and data total **5,374,339 B**, before JS. Archive contents identify Gecode, CBC, Chuffed and HiGHS in the build instructions. This is useful evidence for an in-browser modeling environment, not the size of any individual backend. [Versioned MiniZinc package](https://registry.npmjs.org/minizinc/-/minizinc-4.5.2.tgz).

All gzip figures were calculated from downloaded bytes using level 9 and a fixed timestamp. They are **recompression measurements, not observed HTTP transfer sizes**. Browser compiled-code memory, linear memory, startup latency and peak solving RAM were not measured.

### Remaining size gaps

No defensible standalone embedded-size measurement was obtained for **Aries, Chuffed, Choco, ghx_proc_gen, gridbugs/wfc or extracted Merrell Model Synthesis**. A crate download, Java source package or static archive would not answer that question. Nor do the measured Python wheels establish a minimum native Pumpkin or CP-SAT C interface.

The measurements support concrete orders of magnitude for the specified artifacts. They cannot establish that one general solver is intrinsically a fixed multiple larger than another, or that a library fits every target with a particular byte budget.

## Implications for our library plan

These recommendations are engineering judgments based on the evidence above:

| Product priority | Candidate worth evaluating first | Reason / unresolved condition |
|---|---|---|
| Small C-facing 2D overlapping synthesis | **libwfc** | Existing C surface and measured small native increment; add required search/global capabilities only after checking scope. |
| Authored 2D/3D tiles in a Rust game | **ghx_proc_gen** | Engine integration optional; final ABI and target footprint still unmeasured. |
| Unity synthesis | **DeBroglie** | Small managed assembly; measure actual stripped IL2CPP/WebGL player increment rather than assuming DLL size survives conversion. |
| General native CSP with selectable modules | **Gecode** | Strong component boundaries; measure a custom static integer profile. |
| Rust general solver | **Pumpkin core crates** | Useful crate decomposition and a concrete modest-sized published binding; native/Wasm minimum and runtime behavior remain open. |
| Rich global constraints and optimization | **CP-SAT** | Verified PCG use and strong modeling; assess a narrow build or selected browser runtime, not the entire distribution. |

For a cross-platform library, plan **an optional specialized synthesis backend and an optional general CP backend** behind explicit capability reporting. CP-SAT could be bundled for editors or richer runtime jobs; a small synthesis backend could serve tighter clients. One application should not have to link every backend. This architecture remains a proposal, not evidence that every model translates equally across engines.

Package boundaries worth specifying now:

- **Core model/API:** domains, constraints, job/result ownership; no engine SDK dependency.
- **Backend packages:** independently selectable, with supported constraints and search controls declared.
- **Synthesis package:** patterns, tile rules, weights, rotations and output interpretation.
- **Optional tooling:** import/export, image codecs, CLI, visualization, proof checking and diagnostics.
- **Bindings:** thin C ABI and platform wrappers, with bulk input/output rather than per-cell foreign calls.

Before committing to an embedded-size target, compare the finalists on the **same real model and deployment target**: stripped static executable delta; dynamic dependency closure where applicable; compressed browser assets; startup; peak RAM; and completion/cancellation tail latency. Include an unsatisfiable case and an interactive edit case. Keep byte-budget requirements separate from solver working-memory and generation-quality requirements.

Research limits: no market-share denominator, no verified widespread shipped CP-SAT runtime adoption, and no comparable cross-platform benchmark. Primary source/build inspection and archive measurements support the conclusions above. Markdown structure, citations and arithmetic reviewed; visual rendering was unavailable.
