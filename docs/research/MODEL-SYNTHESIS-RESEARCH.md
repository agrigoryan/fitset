# Model Synthesis: library support and implementation plan

Research for Aram Grigoryan • 6 September 2026 • Native library with a portable C ABI • Research and feature planning only

## Recommendation

**Model Synthesis can run on every general constraint solver in our earlier shortlist. None of those six offers a documented, turnkey Model Synthesis pipeline in the reviewed APIs. Several dedicated libraries already implement substantial parts of it.** “Can express the constraints,” “has an application built on it,” and “implements the generation algorithm” are different levels of support.

My recommended evaluation has two candidates: **OR-Tools CP-SAT for generation with global rules**, and **a dedicated synthesis implementation for local generation**. Choose the latter by scope: **ghx_proc_gen** for Rust tiled 2D/3D generation, **Merrell’s own C++ implementation** for the original method and block modification, or **libwfc** for compact C-based overlapping image generation. These are engineering recommendations from API and source inspection, not measured performance rankings. The evidence and caveats follow.

OR-Tools deserves a leading position here. There is already a published implementation of WFC-style procedural generation using CP-SAT: **YORO**, by Jediah Katz, Bahar Bateni and Adam M. Smith, FDG 2024. Its author repository includes an OR-Tools backend. That makes this an established application route, although the integration is external to OR-Tools. [YORO paper, 2024](https://arxiv.org/abs/2409.00837), [author implementation](https://github.com/jediahkatz/you-only-randomize-once).

Assumptions: C++ is acceptable behind a C ABI; Rust/C remains preferable where practical. The main target is discrete tiles, voxels or overlapping patterns. Continuous mesh synthesis is assessed separately. No libraries were built or benchmarked, and no implementation was started.

## What “Model Synthesis” covers

Merrell’s original **Example-Based Model Synthesis** assigns labels to spatial cells using neighborhood relationships learned from an example. Propagation removes labels that have no compatible neighbor; choices gradually produce a complete model. The method includes modifying regions of an existing valid model, allowing unsuccessful modifications to be rejected. This is considerably closer to WFC than to training a neural generative model. [Paul Merrell, I3D 2007](https://paulmerrell.org/wp-content/uploads/2022/03/model_synthesis.pdf).

For this project, distinguish three inputs:

| Mode | Input and output | Main implementation work |
|---|---|---|
| Adjacent tiles or voxels | Authored tiles, sockets, or observed neighbor pairs → tile IDs on a grid | Directional compatibility, weights, topology, propagation/search |
| Overlapping patterns | Example image or voxel sample → larger output whose local windows match permitted patterns | Pattern extraction, symmetry handling, overlap compatibility, reconstruction |
| Continuous architectural geometry | Polyhedral example → new geometric arrangements | Geometry analysis and candidate construction, followed by constraint solving |

Gumin’s overlapping WFC extracts patterns and checks agreement where neighboring patterns overlap. The solver operates on pattern identities. The current reference code also exposes **Entropy, MRV and Scanline** choices; “WFC always means entropy ordering” is too restrictive. [Maxim Gumin, overlapping model source](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/OverlappingModel.cs), [current model source](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/Model.cs).

**Continuous Model Synthesis is a separate scope.** Merrell and Manocha construct geometric candidates using planes related to input faces; this is not equivalent to adding floating-point variables to a tile solver. Their later general formulation includes additional dimensional and connectivity constraints. A CP engine can help with the resulting decisions, but will not supply the geometry pipeline. [Merrell and Manocha, ACM TOG 2008](https://paulmerrell.org/wp-content/uploads/2021/06/continuous.pdf), [general Model Synthesis, IEEE TVCG 2010](https://paulmerrell.org/wp-content/uploads/2021/06/tvcg.pdf).

## Support in the previously discussed solvers

Here, **direct support** means a sample/rule-to-generated-model facility, rather than only general constraint primitives. “No direct API found” is bounded to the reviewed public documentation and source; it is not proof that no external project exists.

| Library | Verified support | Work needed above the solver | Assessment for our project |
|---|---|---|---|
| **OR-Tools CP-SAT** | Allowed/forbidden tables, Boolean and integer modeling; published YORO application | Sample compiler, generation policy, reconstruction, repair API | **Best first general solver to evaluate**, especially with global rules |
| **Gecode** | Extensional tables; custom variable/value selection over current domains | Synthesis front end and weighted search policy | **Strongest native candidate for close control of WFC-style branching** |
| **Choco** | Tables, custom selectors and neighborhood search; an actual WFC room-generation application | Reusable synthesis API around existing primitives | Technically suitable; Java runtime adds work to the native-library objective |
| **Pumpkin** | Positive/negative tables; custom branchers, domain membership and assumptions | Synthesis front end; entropy accounting and generation policy | **Promising Rust general solver**, with more integration work than a dedicated WFC crate |
| **Aries** | Allowed-table implementation; incremental scopes and assumptions | More custom integration around generation and domain observation | Expressible, but not the easiest starting point for this task |
| **Chuffed** | Table propagation and branching interfaces | Low-level model/search integration and reusable embedding lifecycle | Capable; less convenient as a synthesis-library foundation |

The expressibility claims come from the actual APIs: [OR-Tools C++ model builder](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/cp_model.h), [Gecode integer constraints and branching](https://github.com/Gecode/gecode/blob/master/gecode/int.hh), [Choco integer constraints](https://choco-solver.org/docs/modeling/intconstraints/), [Pumpkin table API](https://docs.rs/pumpkin-solver/latest/pumpkin_solver/fn.table.html), [Aries table implementation](https://raw.githubusercontent.com/plaans/aries/master/solver/src/lang/constraints/table.rs), [Chuffed table implementation](https://github.com/chuffed/chuffed/blob/develop/chuffed/globals/table.cpp).

Two existing applications matter more than theoretical expressibility:

- **YORO + CP-SAT:** the author code encodes tile/pattern choices and adjacency into Boolean constraints, with examples incorporating path requirements. Its research dependency list pins OR-Tools **9.10.4067**. Treat it as a concrete reference requiring reproduction and modernization, not a current supported OR-Tools synthesis module. [Encoding](https://raw.githubusercontent.com/jediahkatz/you-only-randomize-once/main/src/encode_wfc.py), [dependency versions](https://raw.githubusercontent.com/jediahkatz/you-only-randomize-once/main/requirements.txt).
- **Adrift + Choco:** Jeremy Rose documents using Choco for WFC room generation, including constraints beyond local adjacency. This demonstrates practical applicability; it does not establish a maintained standalone synthesis package. [Author’s implementation account, 30 May 2020](https://blog.nornagon.net/adrift-wfc-for-room-generation/).

For custom generation, Gecode exposes merit-based variable selection and user-defined value selection. Choco likewise documents custom variable/value selectors. These interfaces make domain-sensitive decisions more accessible than CP-SAT’s predefined high-level decision strategies. [Gecode API](https://github.com/Gecode/gecode/blob/master/gecode/int.hh), [Choco strategies](https://choco-solver.org/docs/advanced-usages/strategies/), [CP-SAT decision-strategy schema](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/cp_model.proto).

One important Pumpkin detail: `get_size_of_domain` in the reviewed selection context is a bound-span approximation that ignores holes. Weighted tile entropy must examine surviving values using domain membership, rather than treating that method as an exact count. Its solver exposes assumptions and propagation, but a live solver is not `Send`/`Sync` in the reviewed API. Both details matter for brancher and FFI design. [Pumpkin selection context](https://raw.githubusercontent.com/ConSol-Lab/Pumpkin/main/pumpkin-crates/core/src/branching/selection_context.rs), [solver API](https://docs.rs/pumpkin-solver/latest/pumpkin_solver/struct.Solver.html).

## Libraries that already implement synthesis

These often require less work than adapting a general CP engine when the requirements remain mostly local.

| Implementation | Existing scope | Contradiction handling / limitation | Best fit |
|---|---|---|---|
| **Merrell model-synthesis** — C++ | Original discrete synthesis; AC-3/AC-4; tiled and overlapping images; tiled 3D; block modification | Research application needs extraction into a reusable library | Original algorithm, especially local block regeneration |
| **ghx_proc_gen** — Rust | Socket-based 2D/3D Cartesian tiles; weights, rotations, periodic axes, pins and stepwise generation | Whole-generation restarts; backtracking is not currently implemented; no built-in overlapping sample extractor found | Rust procedural tile/voxel library |
| **libwfc** — C | Single-header 2D overlapping image synthesis; stepping, cloning and pixel constraints | Backtracking belongs to its CLI/GUI, not the core library; 3D listed as future work | Small C image/texture synthesis component |
| **gridbugs/wfc** — Rust | 2D adjacency plus overlapping-pattern extraction; weighted generation and retry helpers | Recovery through restarts; inspected topology is 2D | Rust overlapping-pattern prototype |
| **fast-wfc** — C++ | 2D simple tiled and overlapping generation; weighted entropy | Contradiction returns failure; no built-in backtracking | Compact C++ WFC starting point |
| **DeBroglie** — C# | Adjacent/overlapping models, 2D/3D options, backtracking and additional constraints | Managed runtime does not meet the native-core preference directly | Feature and algorithm reference; possible choice if .NET becomes acceptable |

Primary implementation sources: [Merrell’s repository](https://github.com/merrell42/model-synthesis), [ghx_proc_gen](https://github.com/Henauxg/ghx_proc_gen), [libwfc public header](https://github.com/vplesko/libwfc/blob/main/wfc.h), [gridbugs/wfc](https://github.com/gridbugs/wfc), [fast-wfc](https://github.com/math-fehr/fast-wfc), [DeBroglie feature documentation](https://boristhebrave.github.io/DeBroglie/articles/features.html).

The practical differences are substantial:

**Merrell’s code is the closest direct answer to “which library supports Model Synthesis?”** It is the author’s implementation, with the distinctive block workflow already present. It is not a polished portable C library, nor a complete implementation of every continuous-geometry feature from the later papers. Review its application structure, third-party code and assets before extraction. [Original implementation and scope](https://github.com/merrell42/model-synthesis).

**ghx_proc_gen is the strongest dedicated Rust candidate for authored tiles.** Its core is independent of its optional Bevy integration; the main work would be our C ABI, asset/rule input format and any missing application constraints. Its current restart behavior is a material limitation for difficult or tightly pinned instances. An overlapping-pattern compiler could potentially generate its adjacency rules, but that would be new integration, not an existing feature we verified. [Maintainer’s documentation](https://github.com/Henauxg/ghx_proc_gen).

**libwfc is the simplest direct C option for a narrower problem.** It already exposes a C interface with memory-management and generation functions. Do not attribute the executable’s backtracking to the library: its header explicitly distinguishes them. If arbitrary tiled 3D generation is the target, choosing this library would mean expanding its scope substantially. [Public header and documented limitations](https://github.com/vplesko/libwfc/blob/main/wfc.h).

**DeBroglie is a useful feature reference even if we do not embed it.** Its documented constraints include counts, separation, symmetry and path constraints. Its internals describe propagation and reversible state for backtracking. Those are useful examples for designing our own public features. [Constraint catalogue](https://boristhebrave.github.io/DeBroglie/articles/constraints.html), [implementation guide](https://boristhebrave.github.io/DeBroglie/articles/developing.html).

The reviewed dedicated repositories identify permissive code licenses: ghx offers MIT/Apache-2.0; the other listed implementations identify MIT licensing. This does not automatically license all example assets or bundled dependencies. The original Gumin repository explicitly excludes sample content from its code license. Verify the exact selected revision and redistributed files during adoption. [ghx repository](https://github.com/Henauxg/ghx_proc_gen), [Merrell license](https://github.com/merrell42/model-synthesis/blob/master/LICENSE.txt), [Gumin license notice](https://github.com/mxgmn/WaveFunctionCollapse).

## The model we would put above a solver

The following is a proposed architecture and mathematical formulation, not an existing API promise.

Let each output cell `c` have a variable `X[c]` whose values are tile or pattern IDs. For an edge from `c` to `n` in direction `d`, require:

```text
X[c] ∈ permitted_labels[c]
(X[c], X[n]) ∈ allowed_pairs[d]
```

Pins and masks restrict individual domains. Directional rules must use a consistent coordinate convention; the opposite-direction relation should be the transpose for the same physical adjacency. Boundary behavior is explicit: open edges, prescribed boundary labels, or wrapping along selected axes.

For overlapping synthesis, preprocessing turns unique sample patches into labels. Two labels are compatible when their shared pixels/voxels agree at the specified offset. Sample wrapping, output wrapping, permitted rotations/reflections and treatment of border anchors are separate choices. Correct reconstruction depends on defining all of them consistently. This decomposition follows the original overlapping implementation. [Gumin’s extractor and compatibility construction](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/OverlappingModel.cs).

A general solver can use integer variables plus allowed tables. A Boolean alternative has one variable `B[c,t]` per cell/label and exactly one active label per cell. Neighbor support becomes:

```text
not B[c,a] or B[n,b1] or B[n,b2] or ...
```

where `b1, b2, ...` are the labels compatible with `a`. Pairwise clauses forbidding incompatible pairs are another encoding. These have the same complete-assignment meaning when constructed correctly; their propagation and memory costs can differ. OR-Tools provides the needed primitives, and YORO supplies a concrete Boolean encoding example. [C++ builder](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/cp_model.h), [YORO encoding](https://raw.githubusercontent.com/jediahkatz/you-only-randomize-once/main/src/encode_wfc.py).

Representation should be measured. A one-hot encoding starts with `cells × labels` Boolean variables before auxiliaries; a naïve forbidden-pair construction can approach `edges × labels²` clauses. For example, `32³` cells and `64` labels imply **2,097,152** initial Boolean variables. This is arithmetic, not a memory or runtime benchmark. Integer variables avoid that explicit front-end expansion, but table encodings can still expand internally. Do not assume repeated relations are automatically shared by every solver.

A synthesis library should own input compilation, topology, generation policy and independent output validation. The solver adapter should own constraint construction, solving, cancellation and result extraction. Asset rendering belongs outside the solving core: return tile IDs and transforms, allowing each platform to construct its own meshes or images.

## Validity, weights and output diversity

A solver returning a legal arrangement does not establish that the output resembles the sample statistically. Gumin distinguishes exact local pattern legality from a weaker frequency objective. Research has also demonstrated WFC through other constraint encodings and explored additional constraints. [Original WFC description](https://github.com/mxgmn/WaveFunctionCollapse), [Karth and Smith, FDG 2017](https://escholarship.org/uc/item/1f29235t).

For surviving labels with positive weights `w`, weighted Shannon entropy is:

```text
H = log(sum(w)) - sum(w * log(w)) / sum(w)
```

The reference entropy heuristic chooses a low-entropy undecided cell, then makes a weighted choice among surviving labels. MRV compares domain sizes; it coincides with entropy ranking for equal weights, but differs with unequal weights. [Current WFC model implementation](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/Model.cs).

Even weighted local choices are not uniform sampling of complete solutions. A small example makes this clear: permitted full assignments are `(A,0)`, `(A,1)` and `(B,0)`. Choosing `A/B` equally first, then choosing equally among remaining second values, yields probabilities `1/4`, `1/4`, `1/2`, not `1/3` each. This is a direct derivation; no solver benchmark is involved.

Therefore, proposed API concepts should remain separate:

- **Legality:** every required local and global constraint holds.
- **Choice weight:** preference when the generation policy selects a label.
- **Count bounds or quotas:** actual constraints on output composition.
- **Diversity:** measured variation between outputs or explicit distance constraints.

A solver seed controls randomness in its search; it does not itself guarantee a desired distribution. Optimizing a sum of log-weights also does not sample that distribution—it selects high-scoring solutions. YORO specifically studies how to shape generated statistics using randomized decision orderings prepared before solving. [YORO paper, full text](https://arxiv.org/html/2409.00837v1).

For OR-Tools, this creates two potential modes to evaluate: ordinary CP-SAT search for robust satisfaction/optimization, and a controlled generation mode using explicit randomized ordering. YORO’s adapter uses fixed search and disables presolve; those are experimental choices to reproduce and assess, not universal defaults. The public CP-SAT decision-strategy API does not offer a turnkey callback for dynamic weighted Shannon entropy. [YORO adapter](https://raw.githubusercontent.com/jediahkatz/you-only-randomize-once/main/src/solve.py), [CP-SAT strategy schema](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/cp_model.proto).

For step-by-step observation and close control over cell selection, a dedicated WFC implementation or custom Gecode/Pumpkin brancher is likely easier. This is an integration judgment. Gecode’s selectors and Pumpkin’s brancher interface establish the available extension points, not their comparative speed. [Gecode interface](https://github.com/Gecode/gecode/blob/master/gecode/int.hh), [Pumpkin Brancher](https://docs.rs/pumpkin-solver/latest/pumpkin_solver/core/branching/trait.Brancher.html).

## Recovery, backtracking and block modification

Three mechanisms belong in the feature discussion:

| Mechanism | Behavior | Main tradeoff |
|---|---|---|
| Restart | Discard the failed attempt and try another seed/order | Simple; can repeatedly lose useful work |
| Backtrack / learn | Undo choices and explore alternatives, optionally retaining conflict information | More machinery; can resolve difficult instances and sometimes prove impossibility |
| Modify a block | Freeze the exterior of an existing model; regenerate a region | Supports local edits; region size and boundary conditions constrain possible changes |

Original Model Synthesis starts from a valid model and can reject a failed regional modification, preserving the previous valid output. That does **not** promise a new distinct result, a feasible starting point under arbitrary user constraints, or access to every valid structure through small edits. Merrell’s thesis discusses limitations of using blocks too small for larger features. [Paul Merrell, PhD thesis, 2009, §3.3.6](https://gamma-web.iacs.umd.edu/papers/documents/dissertations/merrell09.pdf).

Our repair API should preserve constraints crossing the block boundary, not merely solve the block’s interior. With counts or connectivity, a valid local boundary is insufficient: the repair must also preserve or revalidate the whole-model rule. If the only requirement is “find any valid refill,” the old contents are already a solution; requesting a changed result or introducing a new pin can remove that guarantee. These are consequences of the proposed constraint model.

For a CP-SAT prototype, the straightforward approach is to rebuild or clone the model, fix exterior cells and provide previous values as hints. Hints are preferences, not fixed decisions. Assumptions can represent temporary requirements. The public builder supports these operations, but that is not a promise of a persistent incremental solve retaining all internal search state. [OR-Tools C++ model API](https://raw.githubusercontent.com/google/or-tools/stable/ortools/sat/cp_model.h).

A contradiction after greedy choices means an attempt failed; it does not prove the original model infeasible. Results must distinguish failure/retry exhaustion, timeout or cancellation, a found valid solution, and proven infeasibility. For any optimizing backend, also distinguish a feasible solution from a proven optimum. This belongs in the common library contract.

## Proposed feature plan

The following is a proposal for discussion, not committed scope or implemented functionality.

| Priority | Features | Reason |
|---|---|---|
| **Foundation** | Stable tile/pattern IDs; directional adjacency; 2D/3D Cartesian grids; weights; explicit boundaries; pins/masks | Shared model for specialist and CP backends |
| **Input compilation** | Authored rules/sockets; sample extraction; rotation/reflection policy; separate input/output periodicity | Makes synthesis usable without hand-building constraint tables |
| **Generation controls** | Seed, time/retry limits, cancellation, normalized status, multiple outputs | Predictable embedding behavior |
| **Validation and diagnostics** | Independent legality checks; impossible initial domains; conflicting pins where diagnosable; metrics | Prevent silent invalid output and misleading failure reports |
| **First global rules** | Tile/category count bounds; required path between designated endpoints | Clear practical gain from a general CP solver |
| **Editing** | Region regeneration with frozen exterior; optional minimum-change objective | Supports editor and interactive workflows |
| **Advanced** | Connected regions, separation, symmetry, soft preferences, diverse output sets, chunking | Add against concrete use cases and benchmarks |
| **Separate research track** | Continuous polyhedral synthesis | Requires substantial geometry work beyond this kernel |

A required path is different from requiring every walkable tile to be connected. Define that semantics before choosing flow, reachability or graph encodings. Similarly, “generate in chunks” requires a boundary/commit policy; independently valid chunks need not combine into a globally valid model. These are proposed design constraints, not features to claim automatically from a backend.

For the native interface, prefer a coarse C ABI: opaque handles, bulk rule/sample buffers, solve options, result buffers, explicit ownership and cancellation. Avoid a foreign-language callback on every propagation event. Error and panic/exception boundaries, thread ownership, and supported integer widths must be specified. Rust and C++ can both fit this architecture; a C ABI alone does not verify WebAssembly, iOS or every other target. Those remain build-and-runtime acceptance tests.

Do not require every adapter to expose identical internal stepping. A capability query can distinguish batch solving, domain inspection, backtracking traces, unsat explanations and regional repair. The public product should present useful generation operations; internal search differences should surface only where callers need them.

## How to choose without overbuilding

**First, select representative workloads.** A useful evaluation set would include a 2D overlapping texture, a 3D authored tile assembly and a map with endpoints plus composition constraints. Choose actual sample sizes and latency requirements before comparing results.

**Second, compare one specialist with CP-SAT.** For a Rust 3D tile product, use ghx_proc_gen as the specialist; for the original block algorithm, use Merrell’s code; for 2D overlapping C, use libwfc. Reproduce the relevant YORO approach if weighted output statistics matter. Do not build six adapters just to validate the concept.

**Third, add a custom-search candidate only for a demonstrated gap.** Gecode is the natural native candidate when dynamic entropy, branching control and backtracking must coexist. Pumpkin deserves that slot if retaining a Rust general solver is a central requirement. Aries and Chuffed remain possible, but this investigation found no synthesis-specific advantage sufficient to put them first.

The comparison should measure:

- Correctness: adjacency, reconstructed overlapping windows, pins, boundaries and every global rule; tiny exhaustive examples as independent oracles.
- Reliability: success rate within budget, failed attempts, proven infeasibility and cancellation behavior.
- Cost: preprocessing time, solve-time distribution, peak memory and repeated-generation overhead; count failed attempts in total latency.
- Output quality: tile/pattern frequencies, diversity, spatial correlations and directional artifacts across many seeds.
- Editing: exterior preservation, valid cross-boundary adjacencies and global-rule preservation after repair.
- Portability: actual static/shared builds and calls from representative host languages and target platforms.

Compare equivalent constraints and time budgets. General solver competition success does not settle this workload: those results do not measure sample extraction, aesthetic statistics, interactive repair or our deployment footprint.

## Decision and remaining uncertainty

**The best next architecture is a Model Synthesis layer above existing solving technology.** OR-Tools should lead the general-solver evaluation; dedicated implementations should establish the local-generation baseline. A new CSP kernel is not justified by Model Synthesis alone.

The easiest route depends on the intended product:

| Intended product | First candidate |
|---|---|
| Maps with paths, counts and other global requirements | **OR-Tools CP-SAT**, informed by YORO |
| Rust library for 2D/3D socket-based tile generation | **ghx_proc_gen** |
| Original Merrell-style synthesis with block modification | **Merrell’s C++ implementation** |
| Small C library for 2D overlapping textures | **libwfc** |
| Custom weighted branching plus a native general CP engine | **Gecode**, or **Pumpkin** if Rust is required |

High confidence: constraint expressibility, the existence of YORO/Adrift, and the documented distinctions between dedicated libraries. Provisional: relative implementation effort, output quality, performance and target-platform compatibility. These require representative inputs and experiments. No universal speed or aesthetic ranking is supported by this research.

Evidence reviewed includes original papers, author implementations and official APIs; mutable branches and `latest` documentation were inspected on 6 September 2026. Exact dependency revisions and asset licenses should be pinned before adoption. The provided Wikipedia page was used for orientation; the technical conclusions above cite primary sources. This Markdown artifact received structural checks; a rendered visual review was unavailable.
