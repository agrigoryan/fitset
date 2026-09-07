# Propagation optimization milestones

Completed: all three milestones accepted after sequential comparisons and final
qualification. See [implementation results](./OPTIMIZATION-RESULTS.md).

Implement the candidates from [the performance study](./PERFORMANCE.md) sequentially.
Keep the public API, bounded step work and allocation-free solve path unchanged.
Work counts may change between implementations; quantum/platform determinism must hold.

1. **Directed incidence:** schedule arcs whose support domain changed; adapt weighted
   degree traversal. Cover reversed/asymmetric edges, self constraints and reset.
2. **AC4 live counters:** skip counter updates for absent source values. Cover actual
   skipped updates followed by domain restoration, generation invalidation and reset.
3. **Present-value scanning:** skip cleared bits with bounded word scans. Retain a
   cheap tiny-domain path if measurements justify it. Cover word boundaries, empty
   words, final-word padding, cached supports and quantum determinism.

Before changes, capture two native baseline passes. After each milestone, run Zig
unit tests and the ReleaseSafe host/C/Wasm qualification profiles, then two native
benchmark passes, serially. Compare both the preceding milestone and the baseline.
Keep raw evidence and commit each accepted milestone separately. Reject or revise
changes with unexplained regressions; do not assume prototype gains compose.

After the final candidate, run all profile/build-mode qualification, advanced-engine
exclusion checks and installed C/C++ consumer checks. Rerun the WFC runtime and Wasm
snapshot benchmarks for the final comparison. Host measurements do not establish
mobile performance or browser frame rates.

Progress and measured results: [implementation results](./OPTIMIZATION-RESULTS.md).
