# Building Fitset

Use Zig 0.16.0. `toolchain.json` pins official distribution URLs and SHA-256 hashes; `scripts/zig` uses a project-local `.tools/zig-<host>-0.16.0/zig` or an installed matching compiler.

```sh
scripts/zig build --release=safe
scripts/zig build test
scripts/zig build test --release=safe -Dprofile=wfc-count
scripts/zig build wasm --release=safe
scripts/zig build wasm --release=safe -Dwasm-growth=true
scripts/zig build --release=safe -Dshared=true
scripts/zig build wasm --release=small -Dadvanced-propagation=false
```

The target CPU defaults to its baseline model. `-Dcpu` may override this; qualify such artifacts separately. The compiler selects its default backend; no backend/LTO override is used. Build metadata records the actual mode/profile/CPU in `share/fitset/build.json`.

Default feature profile: `wfc-small`; alternatives: `core`, `wfc-count`. With no release flag, Zig builds Debug. Use `--release=safe`, `--release=small` or `--release=fast` to select an explicit optimized mode. `--prefix` controls the install destination; `-Dtarget` selects a target. Shipping-mode qualification is recorded separately.

Cached-support and AC-4 propagation are included by default, with AC-3 remaining the default runtime
policy. `-Dadvanced-propagation=false` excludes both advanced engines and clears their capability
bits. Release Wasm strips debug information by default; use `-Dwasm-strip=false` to retain DWARF
when debugging optimized builds. Debug builds retain it by default.

Native artifacts install into `zig-out/lib` and headers into `zig-out/include`. Link one Fitset artifact per host; models created by one library instance belong to that instance. Source packages require the pinned compiler; prebuilt native consumers do not. On Apple hosts, a Zig host tool repacks static archives with Apple `ar`/`libtool` for compatible Mach-O member alignment. Ordinary builds and packaging do not require Python. Public checks and C exports are the same in every mode.

Native Zig consumers import module `fitset` via build.zig. The public C API is in `fitset.h` and `fitset_wfc.h`. Allocation callbacks return aligned memory and release it using the supplied size/alignment. Model/builder callbacks must not throw or reenter. Callbacks may be shared by multiple builders only if their context is thread-safe. The same solver has one owner at a time.

`examples/checkerboard.c` demonstrates native WFC. `bindings/web/README.md` documents the browser package and worker protocol. Research reports describe other libraries and historical proposals, not current Fitset support.

Run `scripts/zig build serve-examples --release=safe -Dprofile=wfc-count` for the
[six-example browser gallery](../examples/README.md) at `http://127.0.0.1:8080/examples/`.
`examples` builds without serving; `-Dframework-examples=false` skips npm and builds
only the Wasm dependency for the vanilla examples. The launcher uses Node; React/Svelte
builds use locked npm dependencies. These tools are optional for library builds.

For the native graphical C17 consumer, run
`scripts/zig build run-raylib -Draylib-example=true --release=safe`.
[Spectrum](../examples/raylib-spectrum/README.md) uses the public C header and
statically links Fitset and raylib. `raylib-example` installs the executable;
`test-raylib` runs its headless model checks without fetching raylib. The pinned
raylib dependency is resolved only with the explicit opt-in flag.

Licensing remains pending the owner's selection; local implementation and testing do not constitute authorization to publish a release.

Build and package through the Zig graph:

```sh
scripts/zig build packages --release=safe -Dprofile=wfc-count
scripts/zig build packages --release=safe -Dpackage-target=linux-x64
scripts/zig build package-macos-arm64 --release=safe
scripts/zig build build-xcframework build-ios-consumer --release=safe -Dprofile=wfc-count
scripts/zig build build-android --release=safe -Dprofile=wfc-count
scripts/zig build package-source
scripts/zig build package-release --release=safe -Dprofile=wfc-count
```

`build/native.zig` owns the named architecture/minimum-OS matrix and CMake installation metadata.
All package targets inherit the selected feature profile and optimization mode. Packages install
under `zig-out/packages`; `--prefix` relocates outputs. `package-release` builds the selected native
packages and Wasm before creating a deterministic source ZIP and SHA-256 manifest under
`zig-out/release`. `package-source` needs Git and Zig, and checksums any already-present package
artifacts without rebuilding them. Neither command publishes anything.

The complete matrix uses macOS with Xcode and an Android NDK for its SDK-dependent final links.
On other hosts, select an applicable `-Dpackage-target`. Apple packaging requires Xcode.
Android packaging requires the SDK/NDK and a JDK, and is tested on macOS; Windows SDK command
wrappers are not supported by the current mobile packaging module. Configure Android with
`-Dandroid-sdk`, `-Dandroid-ndk`, `-Dandroid-build-tools` (version) and `-Dandroid-platform` (default 36).
`ANDROID_SDK_ROOT`/`ANDROID_HOME` and `ANDROID_NDK_HOME` are fallbacks. These SDKs are only needed
for the requested mobile build steps; ordinary builds work without them.

`build/mobile.zig` creates the XCFramework, Swift consumer and a development-only signed JNI APK
with 16 KiB alignment. Packaging never boots or installs into a device. To qualify already-built
artifacts on an already-running test device, use `python3 scripts/ios-test.py --simulator UDID` or
`python3 scripts/android-test.py --serial SERIAL`. Python remains a verification dependency.

Run `python3 scripts/bootstrap-zig.py` to install the checksum-pinned compiler into `.tools`. Python 3.12+ and curl are build/verification tools, not library runtime dependencies.


Verification: `python3 scripts/qualify.py` runs all profiles in all four build modes with independent oracles and Wasm comparison. `python3 scripts/ci-consumers.py` tests installed static/shared CMake consumers. macOS measurements use `scripts/measure.py`; the runtime study uses `scripts/benchmark.py` with a count-enabled shared library selected by `FITSET_LIBRARY`. CI definitions exist for Linux, macOS and Windows; no hosted run is claimed until a remote is configured and a run succeeds.

For native timings without FFI overhead, run
`scripts/zig build benchmark --release=safe -Dprofile=wfc-count` (JSONL on stderr). `node bench/web-snapshots.mjs`
measures the example models and snapshot copying after a count-enabled Wasm build.
See the [performance study](./PERFORMANCE.md) for methodology and reproduction commands.

For a compiler upgrade, change `.zig-version`, `toolchain.json` and launcher/build metadata together; verify official checksums; rerun host gates, platform final links, source/C consumers, browser tests and footprint measurements before adopting it. Do not infer compatibility from a successful compiler invocation. A system installation is optional; `scripts/zig` prefers the pinned project-local compiler.
