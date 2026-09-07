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
