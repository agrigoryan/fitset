# Building Fitset

Use Zig 0.16.0. `toolchain.json` pins official distribution URLs and SHA-256 hashes; `scripts/zig` uses a project-local `.tools/zig-<host>-0.16.0/zig` or an installed matching compiler.

```sh
scripts/zig build --release=safe
scripts/zig build test
scripts/zig build test --release=safe -Dprofile=wfc-count
scripts/zig build wasm --release=safe
scripts/zig build wasm --release=safe -Dwasm-growth=true
scripts/zig build --release=safe -Dshared=true
```

Default feature profile: `wfc-small`; alternatives: `core`, `wfc-count`. With no release flag, Zig builds Debug. Use `--release=safe`, `--release=small` or `--release=fast` to select an explicit optimized mode. `--prefix` controls the install destination; `-Dtarget` selects a target. Shipping-mode qualification is recorded separately.

Native artifacts install into `zig-out/lib` and headers into `zig-out/include`. Link one Fitset artifact per host; models created by one library instance belong to that instance. Source packages require the pinned compiler; prebuilt native consumers do not. On Apple hosts, static archives are repacked with Apple libtool via Python 3 because current Apple linkers reject Zig's archive-member alignment. Public checks and C exports are the same in every mode.

Native Zig consumers import module `fitset` via build.zig. The public C API is in `fitset.h` and `fitset_wfc.h`. Allocation callbacks return aligned memory and release it using the supplied size/alignment. Model/builder callbacks must not throw or reenter. Callbacks may be shared by multiple builders only if their context is thread-safe. The same solver has one owner at a time.

`examples/checkerboard.c` demonstrates native WFC. `bindings/web/README.md` documents the browser package and worker protocol. Research reports describe other libraries and historical proposals, not current Fitset support.

Licensing remains pending the owner's selection; local implementation and testing do not constitute authorization to publish a release.

Native packaging: `python3 scripts/package-native.py` builds the target matrix on macOS with Apple SDKs/Android NDK installed. It emits imported CMake targets. `scripts/apple-package.py` creates the XCFramework and runs a Swift simulator consumer. `scripts/android-package.py` builds a development-only JNI APK with SDK build-tools 36.0.0; set `FITSET_ANDROID_SERIAL` to an unlocked test emulator. These scripts create local artifacts; they do not publish packages.

Run `python3 scripts/bootstrap-zig.py` to install the checksum-pinned compiler into `.tools`. Python 3.12+ and curl are build/verification tools, not library runtime dependencies.
