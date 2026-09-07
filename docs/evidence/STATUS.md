# Qualification status

Evidence records actual local results; cross-compilation is not device execution.

## M0

- Zig 0.16.0 installed locally; SHA-256 pinned in toolchain.json.
- Native unit tests: PCG golden vector, bounded heap exhaustion/reuse.
- C/C++ static linkage, Python ctypes shared linkage, Go cgo and Java JNI: executed on macOS ARM64.
- Direct browser Wasm artifact: imports empty; fixed memory exhaustion and ten full-heap release/reuse cycles executed in Node.
- Android ARM64/API 26 NDK object and final executable linkage: passed.
- iOS ARM64 device and simulator object and final executable linkage: passed.
- Exact platform probe commands/results: platform-probes.json.
- Real devices, desktop Windows/Linux execution and real browsers: not yet qualified.
- Licensing: awaiting owner selection. No vendored implementation source.

This milestone establishes the toolchain and foreign-call path, not a working solver. Public solver headers will be completed with their implementations. Feature/support claims require later full-library checks.

## M1

- Model universe/domain/relation construction, immutable snapshots and self-edge diagonal normalization implemented.
- Allocation-failure injection covers every allocation in construction and compilation; Zig test allocator reports no leaks.
- Checked workspace sizing: exact size, short buffer and arithmetic overflow tests pass.
- C consumer compiles a model, destroys its builder, reads the independent model and destroys it with zero live callback allocations.
- Headers expose the implemented model surface; solver surface follows in M2/M3.

## M2 and M1 consumer follow-up

- Seven Zig tests pass in Debug and ReleaseSafe, including asymmetric 65-value propagation with quanta 1/7/10000 and equal work totals.
- C model/solver consumer now links and executes: independent model lifetime, root contradiction, bounded steps, no step allocations and leak-free teardown.
- Full C ABI exports are explicitly retained; the earlier M1 commit's consumer-pass note was premature. Its first link failed on Mach-O archive alignment and missing exports; both are fixed and the consumer was rerun successfully here.
- Apple archives are extracted and repacked with Apple libtool, restoring object read permissions and proper alignment. Repacking the malformed archive directly produced an empty archive; the regression consumer catches this.
- Panic policy traps without logging or OS dependencies. Native and Wasm use the same explicit export surface; fixed-memory Node smoke passes with no imports.
- Static and shared C/C++/Python/Go/JNI smoke rerun successfully after the export fix.

## M3

- Complete chronological search with complementary branches, explicit trail/frames, MRV, stable/random ties and uniform/positive-weight selection implemented.
- 300 independently generated tiny models, including mixed universes, rectangular/asymmetric/repeated/self constraints, checked against exhaustive enumeration at quanta 1/7/257. Status, solution, decisions, failures and total work agree across quanta.
- Arc-consistent unsatisfiable odd cycle exercises actual backtracking. Trail/frame/work limits retain honest non-UNSAT statuses.
- Reset pin/unpin/empty restriction, cancellation, zero quantum, duplicate-value normalization and transactional invalid-reset tests pass.
- Eight Zig tests pass in Debug and ReleaseSafe; direct Wasm build and fixed-memory smoke pass. Full native-vs-Wasm solution-vector comparison follows with the usable M6 bridge.

## M4

- Authored 2D/3D topology, explicit variants, proper rotation validation/expansion, socket rules, positive weights and tile/rotation mapping implemented.
- Independent Python validator checks all neighbors for 2D/3D and wrapped grids, including odd-cycle impossibility and one-cell self constraints; socket and explicit adjacency compilation agree.
- Greedy failure and exhausted finite retries have separate non-UNSAT states; retry counters verified.
- Ten Zig tests pass in Debug and ReleaseSafe; 300-model oracle suite remains passing. Native checkerboard example executes.
- ReleaseSafe local wfc-small measurement: 34,136-byte stripped native host increment; 173,818-byte raw Wasm; 64,377-byte gzip estimate. Full-export shared artifact 92,576 bytes. See footprint.json for scope. Browser wrapper and final qualification remain later work.

## M5

- Optional count propagation and final validation implemented with resumable classification/pruning. Definite members are included in possible totals.
- 250 mixed binary/count models x three quanta match exhaustive enumeration; fixtures include empty scopes/membership, impossible bounds and backtracking interactions.
- Count scheduling regression retained: unchanged singleton domains must reach a fixed point rather than requeue forever.
- WFC quota constructor compiles cell/variant membership into generic counts; exact two-of-four tile quota passes independent output validation.
- Core-only build advertises capability 1 and rejects count posting with UNSUPPORTED_FEATURE. Count-enabled and core-only unit suites pass.

## M6

- Direct scalar Wasm bridge, JS module, TypeScript declarations and dedicated-worker protocol implemented.
- Wrapper checks instance ownership, disposal, numeric ranges and copied data. One hundred repeated construction/disposal cycles pass in Node.
- Forty native/Wasm deterministic fixtures x three quanta agree on state, assignment and total work.
- Chromium 152 real-browser main-thread/worker test passes without cross-origin isolation. Cancellation is processed between tasks; stale revision cancellation does not affect the replacement job. Raw result: chromium-worker.json.
- Separate optional growth artifact starts with 8 MiB heap, grows to a 32 MiB cap within 64 MiB linear memory. Detached-view refresh, allocation failure at the cap and free/reuse pass. Fixed artifact retains 8 MiB heap/16 MiB linear memory.
- Safari WebDriver probe is blocked by Safari's disabled Allow Remote Automation setting; exact response is retained in safari.json. This is not a Safari pass.
- Firefox and physical mobile browser qualification remain pending.
- Firefox 153 (Playwright 1.62.0 build) now passes the real-browser main-thread/worker fixture without cross-origin isolation; see firefox-worker.json. Physical mobile browsers remain unqualified.
