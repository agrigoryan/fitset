# Zig packaging and visual examples — 2026-09-07

Local host: macOS ARM64, pinned Zig 0.16.0. Browser: Chromium 152.
No hosted CI or new physical-device execution is claimed here.

## Packaging migration

Architecture selection, native/static/shared packages, Apple archive normalization,
XCFramework creation, Android APK assembly and release ZIP/checksums now belong to
`build.zig`, `build/` modules and Zig host tools. Mobile Python scripts only execute
already-built artifacts on test devices.

Verified locally:

- Entire named native package matrix in ReleaseSafe, `wfc-count`.
- Desktop static/shared C17 and C++17 consumers.
- XCFramework device/simulator slices, Swift simulator consumer and iOS C final links.
- Android ARM64/x64 final links; JNI APK signatures and 16 KiB alignment.
- Archive tools and ZIP tests, reproducible fixture output and independent ZIP checks.
- Extracted source archive: unit tests, installation and normal C17 consumer.

Xcode/Android SDK-dependent packaging remains host-dependent. Existing deployment-target
warnings on macOS do not qualify older OS execution; earlier platform release gaps remain.

## Examples and wrapper

`scripts/zig build examples test-examples --release=safe -Dprofile=wfc-count -j2`
passes. The model checks independently validate 18 WFC fixtures, 36 graph/palette
configurations (plus conflicting pins), and 24 Sudoku configurations. They cover
all three propagation engines and actual exported example models.

`python3 scripts/qualify.py`: all 152 commands passed across three feature profiles
and four build modes. Updated `qualification.json` records the result, including
the copied-domain API tests: uninitialized domains, word boundaries, restrictions,
snapshot ownership and invalid/disposed handles.

Chromium checks:

- All six pages load and solve through the gallery's production paths.
- WFC run/pause/step/reset, seeds, policies, voxel slice/rotation; 60 rapid resets
  per WFC example; invalid-seed recovery and reduced-motion startup.
- Graph coloring: valid coloring, K4 with three colors UNSAT, conflicting pins,
  reset and AC4/dom-wdeg/last-conflict.
- Sudoku: completed 9×9, contradictory 4×4, AC4/dom-wdeg, clue editing and stepping.
- Queens: independently valid eight-queen assignment, three-queen UNSAT,
  conflicting pins, clearing pins, AC4/dom-wdeg and back-navigation recovery.
- Arc lab: partial STABLE domains, contradictory X restriction, complete solution
  checked against all three original rules.
- Desktop and 390px layouts visually inspected; no horizontal overflow or JS errors.
- Axe WCAG A/AA: zero reported violations on all pages after contrast fixes.
  SVG/gradient contrast requiring manual review was visually inspected; this is
  not a comprehensive accessibility certification.

The Zig launcher was exercised at default and custom prefixes, including macOS's
`/tmp` → `/private/tmp` alias. Gallery links, Wasm MIME type, source-module serving
and restricted-file responses passed. Unsupported gallery profiles fail explicitly.
Node/npm are optional example tooling; native library builds do not invoke them.
