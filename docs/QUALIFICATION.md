# v0.1 qualification report

Date: 2026-09-07. Implementation is present; this is a local pre-release qualification, not a claim that every TDD platform gate is complete. No release tag, remote push or publication occurred. License selection remains with the owner.

## Correctness and integration

| Acceptance area | Actual evidence |
|---|---|
| Generic semantics | 300 generated binary models checked against exhaustive enumeration at quanta 1/7/257 |
| Counts | 250 generated mixed binary/count models at three quanta; exact WFC quota fixture |
| Propagation soundness | 100 additional enumerable models; every value used by a solution survives root propagation |
| Search outcomes | Complete backtracking, satisfiable greedy failures, recovery to a low-weight solution, distinct limits |
| Work/lifecycle | Per-unit canaries, popcounts, queue consistency, cancellation, reset and shared-model solvers; phase/RNG/domain checkpoints agree across quanta |
| Memory failures | Zig allocation-failure injection for model/count/WFC compilation; every C callback construction allocation failed in turn; short/misaligned workspace and capacity failures |
| Determinism | 40 native/Wasm fixtures with 64-bit seeds and weight totals above 32 bits; vectors agree across profiles and build modes |
| Build modes | `core`, `wfc-small`, `wfc-count` in Debug, ReleaseSafe, ReleaseSmall and ReleaseFast |
| C boundary | C17/C++17 layouts; options prefixes, invalid flags/IDs, bounded outputs, requested model bytes, allocator ownership |
| Native consumers | macOS ARM64 C/C++/Python ctypes/Go cgo/Java JNI; macOS x64 via Rosetta; Linux ARM64 and x64 containers (x64 emulated) |
| Browser | Installed assets in Chromium 152 and Firefox 153; main thread, worker cancellation/revisions and acknowledged disposal; no cross-origin isolation |
| Wasm memory | Empty import list; exact export allowlist; fixed-heap exhaustion/reuse; optional growth, detached views and cap; trap invalidation regression |
| Mobile | iOS 26.4 ARM64 simulator Swift/C XCFramework consumer; Android 16 ARM64 emulator JNI Activity worker |
| Packaging | Static/shared native libraries, installed CMake metadata, separate iOS device/simulator slices, pinned Zig source module, local checksum/source packaging |

Machine-readable results: [host/profile matrix](./evidence/qualification.json), [platform builds](./evidence/native-packages.json), [toolchain/dependency inventory](./evidence/toolchains.json), [browser/mobile records](./evidence/STATUS.md). Source and fixture hashes accompany the host matrix. The CI workflow selects Linux/macOS/Windows runners, pins action revisions and bootstraps the exact compiler; it has not run remotely.

## Footprint

Bytes below are local macOS ARM64 measurements. Native delta compares stripped feature and empty hosts; it includes retained compiler support. Core uses the C lifecycle fixture; WFC uses the checkerboard consumer. The full export library, section sizes, archive size, all asset hashes and gzip/Brotli estimates are retained separately in [footprint.json](./evidence/footprint.json). Archive bytes are never called embedded size.

| Profile | Mode | Added native bytes | Raw Wasm bytes | Runtime assets, Brotli estimate |
|---|---|---:|---:|---:|
| core | ReleaseSafe | 50,848 | 175,255 | 58,230 |
| core | ReleaseSmall | 50,864 | 22,361 | 11,967 |
| core | ReleaseFast | 50,816 | 132,672 | 46,962 |
| wfc-small | ReleaseSafe | 66,944 | 197,233 | 64,685 |
| wfc-small | ReleaseSmall | 50,464 | 26,797 | 13,466 |
| wfc-small | ReleaseFast | 50,416 | 154,297 | 53,222 |
| wfc-count | ReleaseSafe | 66,944 | 213,152 | 68,868 |
| wfc-count | ReleaseSmall | 50,496 | 30,237 | 14,373 |
| wfc-count | ReleaseFast | 50,416 | 169,386 | 57,230 |

Runtime transfer includes the module, JS wrapper and worker; TypeScript declarations are development-only. Brotli uses quality 11 and gzip uses a fixed timestamp; these are compression estimates, not measured network transfers. Every optimized `wfc-small` candidate meets the 128 KiB native / 256 KiB raw Wasm gates. The size gate is enforced in host CI for Wasm.

Native builds use baseline CPU models and the compiler's default backend, with compiler support bundled into static archives. macOS shared imports are memory primitives, stack protection and dyld support through libSystem; no OS allocator, I/O or threading API is imported by the solver. Wasm has no host imports. Foreign artifact dependency/export lists are recorded, including Windows and Android.

## Runtime envelope

[Runtime report](./evidence/runtime.json) and [600 sample rows](./evidence/runtime.csv) cover 100 fixed seeds each for a 16×16 checkerboard, dense 8×8/eight-variant grid, 4³/four-variant grid, bounded greedy failure, exact quota and contradictory pins. Timings include host ctypes overhead. Preparation, workspace allocation/header initialization, reset, solving, copied output, independent validation and destruction are separate observations; resumable initialization and built-in final validation are included in solve time.

These are small synthetic workloads. They establish functioning scheduling and accounting, not general game workload performance. Larger/harder CSPs may have exponential search costs. Default complete workspace reserves substantial trail/frame capacity; applications should query and tune it. Heap fragmentation and 256-byte browser allocation granularity may dominate small object costs. Choose work quanta on the actual device; no hard real-time or thermal claim follows from desktop measurements.

## Remaining release/support gates

- Windows artifacts compile, but a native MSVC static/DLL consumer and allocator-boundary run still need a Windows runner.
- Safari execution is blocked by disabled Allow Remote Automation; its failed probe is recorded. Physical iOS/Android browser runs remain open.
- iOS device and Android ARM64/x64 artifacts final-link. No physical-device qualification occurred. Android ELF and APK alignment pass 16 KiB checks, but the tested emulator has 4 KiB pages; actual 16 KiB runtime and x64 Android emulator execution remain open.
- Background worker/result delivery and disposal are demonstrated; comprehensive physical-device suspend/resume, cancellation stress and thermal behavior remain open. Android foreground/background navigation was exercised, not a lifecycle stress qualification.
- Packaging targets macOS 13, iOS 15 and Android API 26; these are build deployment targets, not tested minimum OS claims. Actual execution used macOS 26.5, iOS simulator 26.4, Android 16 and Debian bookworm/glibc 2.36. Linux x64 and macOS x64 used emulation.
- Debug/ReleaseSafe checks, canaries and allocator injection pass. A C17 host harness also passes Clang ASan/UBSan, but the Zig library itself was not ASan-instrumented. Zig's listed C sanitizer option does not establish Zig ASan coverage. No full-library sanitizer or concurrent-race qualification is claimed.
- License choice, hosted CI and separately authorized release tagging/publication remain pending. No implementation dependency was vendored.

The unchecked implementation-plan items preserve these gaps. They must be closed before expanding the corresponding support claims.
