# Native CSP library: research and feature proposal

Research date: 6 September 2026. Audience: Aram; architecture and product planning. Status: proposal, no implementation.

## Recommendation

Build around a **Rust core with a deliberately small C ABI**, a shared finite-domain model, and independently configurable search, propagation, and heuristics. Start with an exact constraint-programming engine; reserve explanation interfaces for later clause learning. Treat local search as a separate backend sharing the model and result contract.

Before committing to a fresh engine, evaluate **extending Pumpkin and owning the C ABI**. Pumpkin already provides a Rust library with lazy clause generation (LCG), modular propagation/conflict components, and proof infrastructure. A fresh kernel makes sense if compact embedding, interchangeable classical algorithms, and control over dependencies are the main product goals. Neither route has been selected or prototyped here. [Pumpkin, ConSol Lab, current repository](https://github.com/ConSol-Lab/Pumpkin).

Recommended first product: an embeddable finite-domain CSP/COP library for integers and Booleans, with reproducible single-thread search, solution enumeration, integer optimization, useful global constraints, cancellation, diagnostics, and a native C interface. This is a planning recommendation, not a measured claim that Rust or a particular heuristic is fastest.

## Scope and assumptions

A constraint satisfaction problem (CSP) asks for assignments satisfying all hard constraints. A constrained optimization problem (COP) additionally minimizes or maximizes an objective. The proposed scope is finite, discrete domains. Arbitrary real arithmetic, strings, quantifiers, and general symbolic reasoning would expand this into other solver families; SMT-LIB documents these as distinct theory combinations. [SMT-LIB, logic definitions, current specification](https://smt-lib.org/logics.shtml).

Assumptions pending workload preferences:

- General-purpose embedding takes priority over winning solver competitions.
- Rust or C means the implementation language, not merely the exported interface.
- Native desktop is the first support tier; mobile and browser adapters follow explicit demand.
- Hard constraints plus one integer objective initially. Weighted soft constraints can later compile to penalty terms.
- A Markdown research document and phased roadmap are the deliverable. No source code, bindings, dependencies, or build configuration created.

“Any platform through FFI” should become **a stable interface across a tested platform matrix**. Binaries remain specific to operating system, architecture, and runtime ABI. Browser WebAssembly needs a separate adapter; bare-metal support requires an explicit resource model.

## What existing solvers establish

| Solver | Implementation and project license | What to learn or reuse | Fit for this project |
| --- | --- | --- | --- |
| Pumpkin | Rust; MIT OR Apache-2.0 | LCG; modular core, propagators, constraints and conflict resolvers; Rust library and proof tooling | First reuse candidate. Verify required constraint coverage, target support, dependency footprint and C ABI work. |
| Aries | Rust; MIT OR Apache-2.0 | Clause learning, optional variables, temporal reasoning and multiple inference engines | Strong candidate if scheduling/planning dominates. FlatZinc interface documented as experimental. |
| Gecode | C++; MIT | Extensible classical CP, model spaces, cloning, global constraints, branching and parallel search | Architecture/reference solver. Shipping it changes the implementation scope to include C++. |
| Chuffed | C++; MIT | Close integration of finite-domain propagation and SAT learning | LCG reference. Multi-instance embedding needs a state-ownership audit. |
| OR-Tools CP-SAT | C++; Apache-2.0 | Integer/SAT propagation, presolve, linear relaxation, scheduling and parallel search | Performance/reference baseline; optional backend only if C++ dependencies are acceptable. |
| Choco | Java; BSD-3-Clause | Broad modeling API, search configuration, globals, classical CP and optional LCG | API reference and differential oracle; outside the native Rust/C implementation scope. |

Evidence: [Pumpkin README, ConSol Lab](https://github.com/ConSol-Lab/Pumpkin), [Aries README, project maintainers](https://github.com/plaans/aries), [Gecode homepage, project maintainers](https://www.gecode.dev/), [Chuffed README, project maintainers](https://github.com/chuffed/chuffed), [OR-Tools README, Google](https://github.com/google/or-tools), [CP-SAT architecture, Google](https://github.com/google/or-tools/blob/stable/ortools/sat/README.md), [Choco README, Chocoteam](https://github.com/chocoteam/choco-solver). Living sources inspected September 2026; project licenses shown, not a transitive dependency-license audit.

Current evidence matters: Gecode's homepage announces 6.4.0 in July 2026, despite older download material emphasizing 2019. Choco supports LCG since version 5.0; describing it as exclusively classical CP is outdated. Its documentation also explains that some constraints lack LCG support and trigger an exception. [Gecode release announcement, 15 July 2026](https://www.gecode.dev/), [Choco explanations, updated May 2026](https://choco-solver.org/docs/advanced-usages/explanations/).

A C wrapper alone does not establish reentrancy. Chuffed's current engine header declares a global engine and uses it in trailing helpers. This is evidence for an embedding audit, not proof that every possible embedding fails. [Chuffed engine source, develop branch](https://raw.githubusercontent.com/chuffed/chuffed/develop/chuffed/core/engine.h).

The official 2026 MiniZinc results award CP-SAT gold in Fixed, Free, Parallel and Open categories; Pumpkin takes silver in Fixed and bronze in Free. This supports examining modern learning engines. It does not rank binary size, startup cost, ABI stability, or behavior on our future workloads. [MiniZinc Challenge, 2026 results](https://www.minizinc.org/challenge/).

## Organize the algorithms correctly

Expose separate choices for these responsibilities:

| Layer | Question answered | Examples |
| --- | --- | --- |
| Model | What counts as a valid solution? | Domains, hard constraints, objective |
| Propagation | What can be ruled out without branching? | Bounds filtering, AC-3, cached supports, matching, table filtering |
| Variable selection | What should be decided next? | Input order, MRV, dom/wdeg, activity |
| Value/branch selection | Which alternatives should be explored? | Minimum value, LCV, equality split, interval split |
| Search control | In what order are alternatives explored? | DFS, discrepancy search, restarts, backjumping |
| Optimization | How is solution quality improved or proved? | Branch-and-bound, later core-guided methods |
| Backend | What fundamental state and reasoning machinery is used? | Classical CP, LCG, local search, optional encoded SAT |

MRV is a heuristic; AC-3 is a propagation algorithm; LCG is an architecture. Making them alternatives in one “algorithm” enum creates a misleading API. MiniCP demonstrates compositional search and state management; propagation-engine research treats scheduling and filtering as separate design problems. [Michel, Schaus and Van Hentenryck, MiniCP, 2021](https://minicp.github.io/website/_static/mini-cp.pdf), [Schulte and Stuckey, Efficient Constraint Propagation Engines, 2008](https://chschulte.github.io/papers/schultestuckey-toplas-2008.html).

### Search families and priorities

The priority column is this report's recommendation. Completeness assumes finite domains, sound propagation, exhaustive branching, and enough resources.

| Method | Behavior and limitations | Priority |
| --- | --- | --- |
| Plain backtracking | Explore assignments; reject violated constraints. Useful correctness/reference profile; weak pruning. | Small reference mode |
| Forward checking + DFS | After assignment, prune directly affected future choices. In the binary case, does less inference than maintaining arc consistency. | Reference/educational profile |
| DFS + propagation to fixpoint | Repeatedly propagate consequences before each branch. General exact baseline. “MAC” applies when binary arc consistency is actually maintained. | Default first engine |
| Branch-and-bound | After an incumbent, search for a strictly better objective; prove optimality only when better solutions are excluded. | First usable release |
| Limited discrepancy search | Explore deviations from a preferred branch ordering. A fixed discrepancy cap is incomplete; exhausting all relevant waves can be complete. | Later low/moderate-cost strategy |
| Restarts | Restart with retained learning, changed search, or increasing effort limits. Repeating identical deterministic search wastes work. Completeness needs a progress policy. | After baseline heuristics |
| Conflict-directed backjumping / LCG | Use conflict reasons to skip irrelevant decisions; LCG additionally learns clauses and propagates them. Requires explanation machinery. | Major later engine milestone |
| Large neighborhood search (LNS) | Fix part of an incumbent, relax the rest, repair with bounded exact search. Useful optimization controller reusing CP. Restricted neighborhoods alone do not prove global optimality. | Before a separate local-search engine |
| Min-conflicts / stochastic repair | Maintain a complete, possibly invalid assignment; select changes reducing violations. Requires scores and efficient move deltas. Cannot certify UNSAT from failure to find a solution. | Workload-driven backend |
| SAT encoding | Compile supported constraints into Boolean formulas; use a SAT engine. Encoding choice, model expansion and incremental API become major design concerns. | Optional experiment/backend |
| Parallel portfolio / split search | Diversify strategies or partition the search tree. Requires independent state, bounds coordination, cancellation and defined reproducibility. | After single-thread correctness |

Sources for the mechanisms: [MiniCP, 2021](https://minicp.github.io/website/_static/mini-cp.pdf), [Korf, Improved Limited Discrepancy Search, AAAI 1996](https://www.aiinternational.org/Library/AAAI/1996/aaai96-043.php), [Ohrimenko, Stuckey and Codish, Lazy Clause Generation in Retrospect, 2026](https://link.springer.com/article/10.1007/s10601-026-09390-9), [Minton et al., Minimizing Conflicts, NASA memorandum, June 1992](https://ntrs.nasa.gov/api/citations/19930006097/downloads/19930006097.pdf), [CP-SAT architecture, Google](https://github.com/google/or-tools/blob/stable/ortools/sat/README.md).

Preserve structural opportunities too: disconnected components are a useful first preprocessing target, provided the objective and other constraints do not couple them. Tree decomposition and clustering are more specialized options; their preprocessing and intermediate tables need separate memory analysis. Defer until benchmarks reveal suitable structure. [Dechter and Pearl, Tree Clustering for Constraint Networks, 1989](https://www.sciencedirect.com/science/article/pii/0004370289900374).

Do not build a MIP/SMT engine, evolutionary framework, or GPU backend merely to increase the algorithm count. Those are separate product investments. For this library, two well-supported backend families and several composable strategies would be more useful than many shallow implementations.

## Propagation and global constraints

Propagation repeatedly removes impossible values until no scheduled propagator can infer more, or a domain becomes empty. A fixpoint is generally not a solution: surviving values can still be mutually incompatible across constraints.

Consistency levels need precise names. Binary arc consistency requires support for each value in the neighboring domain. Generalized arc consistency (GAC), also called domain consistency, extends that requirement to all variables of one constraint. Bounds filtering targets domain endpoints and has distinct integer/domain/real variants; document the actual guarantee of each implementation.

### Generic consistency algorithms

| Technique | Benefit | Cost or qualification |
| --- | --- | --- |
| AC-3 | Simple queue-based baseline for binary relations | Worst-case O(e d³) for one consistency computation |
| AC2001/3.1 | Cache previously found supports; improve repeated checking | O(e d²) time and O(e d) auxiliary support storage in the cited binary formulation |
| AC-4 / AC-6 family | Alternative support bookkeeping strategies | Useful comparison points; more bookkeeping to implement and restore |
| Generic GAC | Handles arbitrary-arity relations | Naively enumerating supporting tuples can explode with arity |
| Specialized propagators | Exploit the actual mathematics of each constraint | More implementation and testing effort, often worthwhile |

Here e is the number of binary constraints and d the largest domain cardinality. These bounds are not the complexity of solving a whole CSP, and assume the cited constraint-check model. Recommendation: AC-3 as a reference; cached supports where profiling warrants them; specialized native propagators for common constraints. [Bessière, Régin, Yap and Zhang, An Optimal Coarse-grained Arc Consistency Algorithm, 2005](https://www.lirmm.fr/~bessiere/Site/stock/aij05-ac2001.pdf).

### Constraint catalog

These are proposed capabilities, not promises about the first implementation's filtering strength.

| Family | First release | Later extension |
| --- | --- | --- |
| Relations | Equality, disequality, <, ≤; constants and variable pairs | Specialized distance and arithmetic relations |
| Integer arithmetic | Linear equalities/inequalities; sums; min/max; absolute value | Multiplication/division/modulo with defined signed semantics |
| Boolean logic | Clauses, implication, conjunction/disjunction; reified supported relations | Larger Boolean simplification and encoding portfolio |
| Selection | Element/indexing | Inverse/channel constraints |
| Distinctness | Native allDifferent with documented initial filtering | Matching-based domain consistency; variants such as except-zero |
| Tables | Positive allowed-tuples constraints | Compact-Table optimization, forbidden tables, compressed forms |
| Counting | Basic count / exactly-k / at-most-k as native or documented decompositions | Global cardinality, nValue |
| Sequences | Explicit model-level ordering constraints | Regular/automaton, lex ordering, precedence |
| Scheduling | Basic precedence expressible through linear constraints | Interval tasks, noOverlap/disjunctive, cumulative, optional tasks |
| Routing/packing | Model through primitives when small enough | Circuit/subcircuit, bin packing, multidimensional non-overlap |

The standard ecosystems provide a useful coverage checklist: XCSP3-core spans arithmetic, tables, distinctness, counting, automata, selection and scheduling. Supporting a subset must be reported explicitly. [XCSP3 specifications, CRIL, current](https://www.xcsp.org/specifications/).

Two globals deserve early attention:

- **allDifferent:** with x,y in {1,2} and z in {1,2,3}, global reasoning forces z=3. Pairwise disequalities alone cannot prune those domains. Régin's matching-based algorithm provides GAC. Keep the high-level constraint in the model even if an initial propagator is weaker. [Régin, AAAI 1994](https://s.aaai.org/Library/AAAI/1994/aaai94-055.php).
- **Table:** a declarative escape hatch for application-specific finite relations. Compact-Table uses reversible sparse bitsets and support operations for efficient filtering. Start with a clear correct implementation; optimize after measuring table-heavy workloads. Do not expand a high-arity expression into every possible tuple by default. [Demeulenaere et al., Compact-Table, CP 2016](https://arxiv.org/abs/1604.06641).

Define **half reification** b ⇒ C separately from **full reification** b ⇔ C. With b false, only the second requires C to be false. Each constraint/backend combination must declare its supported forms. This distinction belongs in model validation and tests, not in a hidden fallback.

## Heuristics worth exposing

| Choice | Meaning | Proposed use |
| --- | --- | --- |
| Input order | Caller controls the order | Stable baseline and domain-specific search |
| MRV / first fail | Smallest remaining non-singleton domain | Initial default, stable ID tie-break |
| Degree tie-break | Prefer a variable coupled to more unresolved constraints | Optional MRV refinement |
| dom/wdeg | Domain size divided by weighted constraint degree; failures increase weights | First adaptive variable heuristic |
| Last-conflict | Give recent conflicting variables priority over a base heuristic | Small composable enhancement |
| Activity-based | Prefer variables active during propagation | Optional after event statistics exist |
| Impact-based | Estimate search-space reduction caused by decisions | Later; probing and maintenance have a cost |
| VSIDS-style | Prioritize literals using conflict activity | LCG mode, potentially mixed with programmed search |
| Min/max/random value | Cheap value selection | Initial; randomness explicitly seeded |
| Least-constraining value | Prefer a value expected to leave more future options | Optional; distinguish cheap estimates from full probing |
| Equality or interval split | x=v versus x≠v; or x≤m versus x>m | Equality initially; interval split for wide domains |
| Incumbent/phase preference | Try values from a prior good assignment | Optimization and restart experiments |

Weighted degree is failure history; activity is propagation activity; impact estimates domain-volume reduction. They should not be conflated. Failure attribution also needs a documented policy when several propagators contribute to a wipeout. [Woodward and Choueiry, Weight-Based Variable Ordering, 2017](https://arxiv.org/abs/1711.00909), [Lecoutre et al., Reasoning from Last Conflict(s), 2009](https://www.sciencedirect.com/science/article/pii/S0004370209001040), [Michel and Van Hentenryck, Activity-Based Search, 2011 manuscript / 2012 publication](https://arxiv.org/abs/1105.6314), [Refalo, Impact-Based Search Strategies, CP 2004](https://link.springer.com/chapter/10.1007/978-3-540-30201-8_41).

Suggested profiles: **reference** (input order, minimum value), **general** (MRV, then benchmark dom/wdeg plus last-conflict), and **optimization** (objective-aware branch hints and incumbent values). Expose effective settings. Avoid an “auto” mode that silently switches algorithms without diagnostics.

For restarts, geometric or Luby-style schedules are reasonable later candidates, measured in failures or work units. Validate that policy does not endlessly revisit the same prefix. Disable restart-based enumeration until duplicate prevention and exhaustive coverage are established.

## Proposed internal architecture

```mermaid
flowchart TD
    H[Host languages] --> A[Stable C ABI]
    R[Native Rust API] --> M[Model builder and validation]
    A --> M
    F[Optional FlatZinc or XCSP3 adapter] --> M
    M --> I[Immutable typed model]
    I --> C[Classical CP: domains, trail, propagation]
    C --> S[DFS, branch-and-bound, discrepancy search]
    C -. explanation support .-> L[LCG and conflict analysis]
    I -. later .-> V[Local search: violations and move deltas]
    S --> O[Results, budgets, statistics]
    L --> O
    V --> O
```

This is an architectural proposal. Backends share model semantics and result conventions; they need not share every mutable data structure.

### Model and numeric semantics

Use typed variable/constraint IDs, bulk construction, and immutable finalized models. Separate caller-facing symbolic labels from numeric solver values. Preserve global-constraint identity through normalization; backend lowering can select native propagation, an exact decomposition, or a clear unsupported error.

Propose signed 64-bit public values and coefficients, while permitting a documented narrower supported range initially. Integer width and domain size are different: a huge interval must not allocate one entry per value. Use checked arithmetic, checked narrowing and checked objective bounds. Even 128-bit intermediates need checked accumulation for arbitrary input sizes. Reject unsupported ranges or overflow with an explicit model error.

Define empty domains, duplicate variables, repeated coefficients, zero-length arrays, out-of-range element indices, negative values, and division semantics. Treat an empty domain as a valid contradictory model or a documented construction condition, consistently across APIs. Never let arithmetic wraparound create a false feasibility or optimality claim.

### Domain and state storage

Recommended starting choices: compact Boolean domains; sparse sets or bitsets for modest explicit integer domains; interval/range storage before advertising wide bounds. Measure sparse versus dense behavior before supporting every representation. Keep symbolic-to-integer mapping in the model layer.

Use a reversible trail first. Give each decision level a marker; trail changes to domains and propagator state; undo to the marker when backtracking. Timestamping can avoid repeatedly saving the same reversible cell within one level. Separate reversible logical state, safely rebuildable caches, and persistent heuristic statistics. Copying/recomputation remains a credible later alternative; published comparisons do not establish one universal winner. [Reischuk et al., Maintaining State in Propagation Solvers, CP 2009](https://chschulte.github.io/papers/reischukschulteea-cp-2009.html).

Prefer explicit search frames over recursion in the portable engine. This is our design recommendation to control stack use and leave room for pause/resume. Stable arena indices and contiguous storage are reasonable defaults; benchmark dispatch and allocation before adding unsafe optimizations.

### Propagator contract

A propagator declares its variable scope and event subscriptions, runs when relevant state changes, and reports no change, domain updates, failure, or entailment where supported. Proposed events: assignment, lower-bound change, upper-bound change and other domain deletion. Deduplicate queued work; eventually add cheap/expensive priorities and staged filtering. Event granularity and fixpoint tracking materially affect engine design. [Schulte and Stuckey, 2008](https://chschulte.github.io/papers/schultestuckey-toplas-2008.html).

Every change must go through the domain store so trailing, notifications, counters and future explanations remain consistent. Explicitly classify any cached support as restored, revalidated, or rebuilt after backtracking. Stronger filtering may take more total time despite visiting fewer nodes; expose strength and measure both.

### Keep a viable path to learning

Reserve internal representations for bound/equality literals, decision levels, reason references and conflict objects. Full LCG additionally needs explanation-capable propagators, Boolean/integer channeling, clause propagation, conflict analysis such as first-UIP, backjumping and learned-clause management. Lazy explanations must refer to the relevant historical state. This is a separate engineering milestone. [Ohrimenko, Stuckey and Codish, 2026](https://link.springer.com/article/10.1007/s10601-026-09390-9).

In classical mode, reason storage can be disabled. In LCG mode, a constraint must have valid explaining propagation or an explained exact decomposition. Reject incompatible models early. Choco's documented coverage restrictions demonstrate the need for this capability check. [Choco explanations, 2026](https://choco-solver.org/docs/advanced-usages/explanations/).

Preserve constraint IDs and user labels now. Internal reasons, user-facing explanations, unsatisfiable cores, and independently checkable proofs are different deliverables. An unsatisfiable core need not be minimal; shrinking it requires extra work. Proof logging also needs a proof format, justification rules and a checker. Pumpkin-related research provides a concrete multi-stage approach, rather than making ordinary debug traces into a certificate. [Flippo et al., A Multi-Stage Proof Logging Framework, CP 2024](https://drops.dagstuhl.de/entities/document/10.4230/LIPIcs.CP.2024.11).

### Backend capabilities

At model finalization, check constraints, reification, objectives, domain ranges and requested solve modes against the selected backend. Report unsupported combinations. Exact decompositions must preserve solution semantics and distinguish auxiliary variables from user variables. Report chosen propagators and fallbacks in diagnostics.

Classical CP and LCG can share many interfaces. Local search needs a violation evaluator, neighborhood moves and incremental score updates; a domain-pruning callback is insufficient. Keep custom propagators in the native Rust extension API initially. Across FFI, prefer built-ins, tables and explicit expressions. Arbitrary foreign predicates would require repeated host calls and provide little structure for propagation or explanations.

## C ABI and embedding contract

Rust is the recommended implementation language because ownership and explicit mutation boundaries are useful for complex solver state. This does not eliminate unsafe FFI obligations or establish a speed advantage over C. C is a sensible alternative if a C-only toolchain, freestanding deployment, allocator integration or measured footprint becomes decisive.

Rust explicitly supports the C calling convention. Its default type layout is not the durable interface to export. Keep Rust collections, references, trait objects and internal enums behind opaque handles. [Rust Project, Rustonomicon FFI chapter](https://doc.rust-lang.org/nomicon/ffi.html), [Rust Reference, type layout](https://doc.rust-lang.org/reference/type-layout.html).

The following contract is proposed, not implemented:

| Area | Contract |
| --- | --- |
| Handles | Distinct model, solver, solution and cancellation handles; explicit lifecycle functions |
| Ownership | Solver retains required model data; solution snapshots remain valid independently of later search calls |
| Input buffers | Borrowed for the call, copied if retained; pointer/length preconditions documented |
| Output buffers | Caller capacity plus required-length reporting, or library-owned objects with matching library destructors |
| Scalar layout | Fixed-width values, IDs and integer tags; validate tags before converting to Rust enums; size_t for native buffer lengths |
| Versioning | ABI version and capabilities query; additive symbols; opaque options with typed setters |
| Diagnostics | Structured error code plus bounded UTF-8 detail; identify offending variable/constraint where possible |
| Threading | Independent solver instances may run concurrently; one mutable solver used by one caller at a time |
| Cancellation | Separate thread-safe token on native targets; cooperative checks in search and expensive propagation |
| Callbacks | Optional, on the calling thread, valid only during the solve call; no solver reentry or foreign exception escape |
| Defaults | Explicit seed; reproducible single-thread ordering within a documented version/configuration; effective options query |

Memory allocated by the library should be freed by the library. This also avoids relying on matching heaps across Windows DLL boundaries, a hazard documented by Microsoft. [Microsoft, Potential Errors Passing CRT Objects Across DLL Boundaries, updated June 2025](https://learn.microsoft.com/en-us/cpp/c-runtime-library/potential-errors-passing-crt-objects-across-dll-boundaries?view=msvc-170).

Catch unwinding Rust panics inside the FFI boundary where supported; return an internal error and poison affected solver state. Aborting panics cannot be caught. Foreign wrappers must contain their own exceptions. Panic catching also does not make arbitrary dangling pointers safe or guarantee recoverable allocation failure. [Rustonomicon, FFI and unwinding](https://doc.rust-lang.org/nomicon/ffi.html).

### Solve and result semantics

Prefer a blocking solve API and pull-based enumeration first. A result should carry independent fields:

- **Solution:** none, or an owned feasible assignment; optional objective.
- **Proof state:** unknown, proven infeasible, proven optimal, or exhaustive enumeration complete, as applicable to the requested mode.
- **Termination:** completed, first solution requested, time/work/solution limit, cancelled, or internal failure.
- **Progress:** incumbent, valid bound if available, and counters; missing bounds remain explicitly unavailable.

A time-limited optimization run can return an incumbent without proving optimality. A cancelled run with no solution says nothing about infeasibility. Exhausting enumeration after finding solutions must not retroactively label the original model UNSAT. These proposed distinctions align with CP-SAT's documented separation of feasible, optimal, infeasible and unknown outcomes. [Google, CP-SAT solver documentation](https://developers.google.com/optimization/cp/cp_solver).

Define whether enumeration concerns all model variables or a projection onto user variables. Auxiliary variables must not unexpectedly duplicate reported solutions. Keep first solution, all feasible solutions, improving incumbents and all optimal solutions as distinct solve modes; defer the last until its semantics and implementation are tested.

Expose elapsed time, search nodes, failures, propagator calls, domain removals, maximum depth, solution count and termination reason. Add conflicts, learned clauses, restart counts and objective trajectories when applicable. Unsupported counters should be marked unavailable, not reported as misleading zeros.

Use explicit work budgets alongside wall-clock limits. Cancellation latency is cooperative; a single expensive propagator can delay it. For browser/UI workloads, move resumable stepping forward in the roadmap. Do not promise resumability merely because cancellation exists.

Incrementality also has separate levels: repeated solving, fresh search under assumptions, retained learning across assumptions, and arbitrary model edits. Freeze the model during a solve initially. Add assumptions before arbitrary constraint removal; learned facts must never survive removal of premises that made them valid.

### Packaging and language adapters

| Target | Proposed distribution and qualification |
| --- | --- |
| Native Rust | Idiomatic crate over the same core |
| Linux / macOS / Windows | C header, static library and shared library per supported target |
| iOS | Device and simulator builds; later package static artifacts as an XCFramework |
| Android | NDK-based builds for chosen ABIs; Kotlin/JVM wrapper separately |
| Browser | WASM adapter, worker or budgeted stepping; JavaScript boundary handles data conversion |
| WASI | Separate runtime support tier; verify host capabilities |
| Bare metal | Later explicit no_std/allocator/clock/stack policy; not part of the initial promise |

Rust's `staticlib` and `cdylib` outputs serve foreign consumers; system-link dependencies may remain for static linking. iOS targets require matching SDKs and device/simulator distinctions; Android needs the appropriate NDK toolchain. [Rust Reference, linkage](https://doc.rust-lang.org/reference/linkage.html), [rustc iOS targets](https://doc.rust-lang.org/rustc/platform-support/apple-ios.html), [rustc Android targets](https://doc.rust-lang.org/rustc/platform-support/android.html).

The default `wasm32-unknown-unknown` environment cannot use ordinary native filesystem or thread-spawning assumptions and defaults to aborting panics. A synchronous call on the browser's main thread also needs a host execution strategy for responsiveness; an atomic native cancellation design does not automatically transfer. Keep the core free of mandatory file I/O and native threads. [rustc WebAssembly target documentation](https://doc.rust-lang.org/rustc/platform-support/wasm32-unknown-unknown.html).

Use **cbindgen** to generate a C header from the small Rust FFI surface. **bindgen** goes the opposite direction, generating Rust declarations from C/C++ headers. **UniFFI** is optional convenience scaffolding for languages such as Swift, Kotlin and Python; its guide explicitly separates binding generation from distribution. [cbindgen maintainer documentation](https://github.com/mozilla/cbindgen/blob/main/docs.md), [bindgen User Guide](https://rust-lang.github.io/rust-bindgen/), [UniFFI User Guide](https://mozilla.github.io/uniffi-rs/latest/).

Recommendation: one C smoke client and one real high-level binding first, probably Python for experiments unless mobile is the priority. JNI, .NET P/Invoke, Go/cgo and JavaScript adapters can then be separate deliverables over the documented contract. They still require ownership and integer-conversion tests; JavaScript values outside its exact Number integer range need a lossless representation.

## Model formats and ecosystem integration

Make the programmatic API primary. Keep parsers outside the core so embedded consumers need not ship them. Preserve an internal typed model that external formats can lower into.

**FlatZinc first** is the recommended ecosystem integration if MiniZinc benchmarking matters. Full solver integration includes the executable protocol, solver-specific global definitions/decompositions and configuration, not just a parser. Current documentation also specifies FlatZinc-JSON. Document supported input subsets and reject unsupported semantics. [MiniZinc Handbook 2.10.1, Interfacing Solvers to FlatZinc](https://docs.minizinc.dev/en/stable/fzn-spec.html).

**XCSP3-core later** offers structured CSP/COP instances and another benchmark ecosystem. Its XML format preserves more model structure and includes many constraint families. Do not advertise full support based on a parser accepting a small subset. [XCSP3 specifications, CRIL](https://www.xcsp.org/specifications/).

Avoid inventing a large modeling language for the first release. If portable serialization is needed, version it independently of the C ABI and define numeric widths, ordering, limits and validation. Serialized model compatibility is distinct from saving a running search state.

## Correctness and performance evaluation

Testing is part of the solver architecture. Published work demonstrates testing specialized propagators against general table semantics and using model mutations to expose solver/modeling defects. [Akgün et al., Metamorphic Testing of Constraint Solvers, CP 2018](https://research-repository.st-andrews.ac.uk/handle/10023/15893), [Vanroose et al., Mutational Fuzz Testing for Constraint Modeling Systems, CP 2024](https://drops.dagstuhl.de/entities/document/10.4230/LIPIcs.CP.2024.29).

Recommended acceptance gates:

1. **Tiny exhaustive oracle:** enumerate every assignment for small random models; compare complete solution sets and optimum values across exact configurations.
2. **Propagation soundness:** no pruning removes a supported solution. Separately check advertised filtering strength; weaker sound filtering is not the same bug as unsound pruning.
3. **State restoration:** nested branch/undo sequences restore domains, propagator state and relevant caches. Exercise failed and interrupted propagation too.
4. **Metamorphic cases:** variable renaming, domain-label bijections where semantics permit, constraint reordering, redundant constraints, and equivalent decompositions preserve the expected solutions.
5. **Differential checks:** compare with Gecode, CP-SAT or Choco only on equivalent supported models. Compare exact results, not timeout outcomes or solver-specific auxiliary assignments.
6. **Learning checks:** exhaustively validate explanation implications on small cases, learned nogoods, assumptions and restarts. Preserve minimized failures as regressions.
7. **FFI checks:** creation/destruction, independent instances, buffer boundaries, enum tags, integer extremes, cancellation, callback lifetimes and error recovery. Use sanitizers/fuzzing and Rust unsafe-code checks where applicable.
8. **Distribution checks:** compile and run a C consumer and a binding consumer on each claimed target. A successful cross-compile alone is insufficient.

Correctness of negative answers deserves attention: the MiniZinc organizers amended the 2025 results in January 2026 after detecting incorrect optimality claims. A returned satisfying assignment is easy to check; UNSAT and optimality require a trustworthy complete search or proof machinery. [MiniZinc Challenge 2025 announcement](https://www.minizinc.org/challenge/2025/).

### Benchmark suite

Use structured benchmarks from CSPLib, MiniZinc challenges and XCSP3 alongside small generated cases. CSPLib explicitly encourages structured problems over reliance on random instances alone. [CSPLib, current collection](https://www.csplib.org/), [MiniZinc Challenge](https://www.minizinc.org/challenge/), [XCSP3 instances](https://xcsp.org/instances/).

| Workload family | What it stresses |
| --- | --- |
| Puzzles, Latin squares, graph coloring | Distinctness, binary propagation, satisfiable/unsatisfiable search |
| Tables and configuration | Sparse domains, relation filtering, tightness, repeated models |
| Scheduling and resource allocation | Wide bounds, precedence, optional activities, strong globals |
| Packing and routing | Global structure, symmetry, optimization |
| Boolean-heavy / linear integer models | Learning and encoding tradeoffs |
| Many tiny embedded solves | Model creation, FFI transfer, initialization and allocation overhead |
| Large explicit domains / sparse wide values | Representation policy and memory robustness |

Report time to first solution, final objective versus time, time to proof, solved count, peak memory, model-build/parse time and library/adapter overhead. Include single-thread comparisons, fixed resource limits, recorded hardware/compiler/configuration, multiple seeds for randomized methods, and separate preprocessing versus solving timings.

Ablate one feature at a time: MRV versus dom/wdeg; global versus decomposition; propagation strengths; trailing versus a future copying design; learning on/off. Do not infer speed from node count alone, average only successful runs, or compare different CPU budgets as if equal.

## Phased feature roadmap

Effort labels are relative. Calendar estimates require a team size, workload suite and reuse decision.

| Phase | Deliverable | Acceptance criterion | Relative effort |
| --- | --- | --- | --- |
| 0 — Design gate | Representative workloads; target matrix; fresh kernel versus Pumpkin decision; numeric/result/ABI contracts | Written examples, capability list and measurable release goals | Small research/specification step |
| 1 — Exact foundation | Typed Int/Bool model; domains; trail; event queue; DFS; basic relations; MRV; limits; statistics; early C ABI skeleton | Exhaustive tiny-instance agreement; C client lifecycle and cancellation checks | Medium |
| 2 — Useful library | Linear/reified relations, element, tables, allDifferent; enumeration; branch-and-bound; static/shared packaging; one binding | Correct CSP/COP examples and complete negative-answer tests on initial native targets | Large; proposed first public release |
| 3 — Search and propagation quality | dom/wdeg, last-conflict, domain splitting; stronger allDifferent and Compact-Table; hints; restart policy; LNS; optional FlatZinc adapter | Demonstrated workload gains with soundness and enumeration gates preserved | Medium to large |
| 4 — Learning | Explanations, literals, clause propagation, conflict analysis, backjumping, clause retention; assumptions | Validated explanations and meaningful improvement on difficult instances | Very large for a fresh kernel; earlier if reusing Pumpkin |
| 5 — Targeted expansion | Scheduling globals, optional tasks, local-search backend, portfolios, mobile/WASM adapters, cores/proofs | Each feature justified by workload need and its own correctness/support matrix | Several independent large projects |

Phase 2 already offers several solving modes through shared machinery: exact satisfaction search, all-solution enumeration and branch-and-bound optimization, with reference backtracking/forward-checking profiles if educational comparison matters. Phase 3 adds genuinely different traversal and optimization strategies. A separate stochastic engine should wait for workloads that benefit from it.

The roadmap changes with the product priority:

| Priority | Bring forward | Defer |
| --- | --- | --- |
| Small embeddable library | C ABI, deterministic budgets, allocation/footprint measurements | LCG, extensive globals, parallelism |
| Hard optimization | Pumpkin reuse evaluation, LCG, scheduling propagation, LNS | Multiple reference algorithms and tiny binary goals |
| Education/research | Backtracking/FC/MAC profiles, event traces, algorithm ablations | Broad platform packaging |
| Browser/procedural generation | WASM adapter, incremental work budgets, seeded variation | Native portfolios and proof logging |
| Scheduling | Optional intervals, noOverlap/cumulative, temporal reasoning; Aries comparison | Unrelated graph/set/real-domain breadth |

## Decisions to make next

Proposed defaults, still open for discussion:

| Decision | Proposed default |
| --- | --- |
| Product identity | Small general-purpose embeddable CP library, with room for research |
| Implementation language | Rust; stable C ABI as the portability contract |
| Fresh versus reuse | Evaluate Pumpkin against the desired API/workloads before choosing |
| First domain types | Boolean and finite integer; no arbitrary real/string/set variables |
| First exact engine | DFS plus propagation; branch-and-bound for one integer objective |
| Heuristic path | MRV initially; benchmark dom/wdeg plus last-conflict next |
| Learning | Design reason/literal hooks now; schedule implementation explicitly |
| First binding/targets | C and Python on chosen desktop targets, adjusted if mobile/web is central |
| Extensibility | Native Rust propagators; declarative FFI constraints |
| License | Choose a permissive project license after the reuse/dependency decision |

The most consequential missing input is a handful of representative problems and required platforms. Those determine whether compact classical CP, Pumpkin-based LCG, or scheduling-oriented reuse is the better foundation.

## Evidence limits

This research combines primary papers, author manuscripts, official solver repositories, language specifications and competition documentation. Foundational papers remain relevant even when older than current tooling; publication dates were taken from the works, not search-engine crawl labels. Current ecosystem claims were checked against September 2026 sources.

Consequential architecture claims were cross-checked against independent official implementations/documentation. Some paper-hosting endpoints were intermittently inaccessible; author/publisher metadata and available manuscripts were used, and no missing performance measurements were invented. An unrelated redirect for an old dom/wdeg PDF was excluded.

No solver was built or benchmarked, no complete source audit was performed, and no ABI, mobile or WASM compatibility was tested. License entries concern project declarations only. Performance defaults, effort labels and the phased architecture are engineering recommendations. Research stopped once the design questions had primary support; remaining uncertainty requires workload choices and later experiments.

The delivered Markdown received structural review. No rendered visual review was performed.
