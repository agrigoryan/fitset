# Fitset implementation documents

The Zig design is authoritative. Read these documents in order:

1. [Architectural TDD](./ARCHITECTURE.md): semantics, modules, memory, C ABI, WFC and native/WASM delivery.
2. [Implementation plan](./IMPLEMENTATION-PLAN.md): milestones, feasibility probes and acceptance gates.
3. [Validation specification](./VALIDATION.md): independent correctness, allocation, FFI, target and footprint checks.

The initial toolchain baseline is Zig 0.16.0. Standard-library utilities are implementation choices; no particular container or allocator is mandated. The first implementation and local qualification are complete; see [API contract](./API.md), [qualification](./QUALIFICATION.md) and [remaining gates](./evidence/STATUS.md).

[Performance study](./PERFORMANCE.md): native and Wasm measurements, small optimization
prototypes, tradeoffs and reproduction commands.
[Optimization results](./OPTIMIZATION-RESULTS.md) track subsequent implementation
milestones and before/after verification.

[Game concepts research](./research/GAME-CONCEPTS-RESEARCH.md): mobile/web puzzle demand,
mechanics, proposed concepts and Fitset feasibility.

## Research background

These reports preserve earlier evaluations and source citations. Their language choices, recommendations and historical status statements do not override the Zig TDD. Measurements concern the evaluated libraries, not an implemented Fitset library.

- [WFC library proposal](./research/WFC-LIBRARY-PROPOSAL.md)
- [Game adoption, modularity and artifact sizes](./research/GAMEDEV-ADOPTION-AND-SIZE-RESEARCH.md)
- [Native/mobile/browser embedding](./research/SOLVER-EMBEDDING-RESEARCH.md)
- [Model Synthesis](./research/MODEL-SYNTHESIS-RESEARCH.md)
- [General CSP research](./research/CSP-RESEARCH.md)

Documents copied from the CSP research workspace; active design titles and relative links adapted for Fitset. The source documents remain unchanged.
