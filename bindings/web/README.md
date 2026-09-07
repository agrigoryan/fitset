# Browser package

Build `scripts/zig build wasm --release=safe` and serve the installed `zig-out/bin/` assets together: `fitset.mjs`, `worker.mjs` and `fitset.wasm`. `fitset.d.ts` is development-only. No package manager or runtime dependency. Select `-Dprofile=wfc-count` to enable count constraints. The default is `wfc-small`.

`await Fitset.create(urlOrBytes)` creates an independent instance. Models and solvers belong to that instance; dispose solvers before their model, or dispose the whole instance. Inputs/results are copied. Seeds and counters support BigInt. Default fixed heap: 8 MiB, in 16 MiB Wasm memory, with 1 MiB stack reservation. Out-of-memory is an exception with numeric code 2. Core solver capacities remain independent of that heap limit.

Call `compile` or `compileWfc`, then `createSolver`, then bounded `step` calls until `state` is nonzero. Read `values` only for state `SOLVED`. Mode 0 propagates, mode 1 searches completely, mode 2 uses greedy generation with finite retries. State STABLE is a partial fixed point; UNSAT is a proof; retry/work/capacity limits are not.

`domain(solver, variable)` returns a copied `Uint32Array` of allowed value IDs, or
`null` while domain initialization is incomplete. Running domains are provisional;
search can restore values on backtracking. Copies remain valid across steps and
resets. See the [visual examples](../../examples/README.md) for rendering these snapshots.

For workers, post `{type:'init', wasm:url}` and wait for `ready`. Post `start` with an increasing positive `revision`, a `model` or `wfc` input, optional `options`, optional root `restrictions`, and optional positive `quantum`. Progress is throttled; result messages carry revision, metrics and copied values. Post `cancel` with the current revision; stale cancellation is ignored. `dispose` releases owned objects, acknowledges with `disposed`, then closes the worker. Reject stale results in the application too.

Worker scheduling uses tasks, so cancel/edit messages run between quanta. Compilation and input preparation remain synchronous inside the worker. The library requires no cross-origin isolation or shared memory. A wrapper error or Wasm trap is never an UNSAT result; discard a trapped instance.

Tests: `node tests/web.mjs`; `tests/browser.html` served from the repository tests main-thread hosting and real worker cancellation/revisions.

Optional growth build: `scripts/zig build wasm -Dwasm-growth=true --release=safe` produces `fitset-growth.wasm`. It starts with an 8 MiB heap and grows up to 32 MiB inside at most 64 MiB linear memory. Allocation failure remains recoverable; the wrapper reacquires views after calls. Fixed and growth artifacts are separate. Test with `node tests/growth.mjs`.
