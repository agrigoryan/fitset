# Spectrum — native C17 + raylib

A radio-channel allocation puzzle. Every station is a CSP variable; available
channels form its domain; every interference link adds the same binary inequality
constraint. Colored arcs show actual domains, filled centers show singleton
assignments, and the chart tracks remaining candidates across solver steps.
The survey contours and transmitter pulse are decorative.

![Spectrum running the Harbor mesh on a HiDPI display](preview.png)

## Build and run

From the repository root:

```sh
scripts/zig build run-raylib -Draylib-example=true --release=safe
```

Build without opening a window:

```sh
scripts/zig build raylib-example -Draylib-example=true --release=safe
zig-out/bin/fitset-spectrum
```

Zig fetches the hash-pinned [official raylib 6.0 release](https://github.com/raysan5/raylib/releases/tag/6.0)
on the first opt-in build. The example uses `fitset.h` directly and links both
Fitset and raylib statically, even with `-Dshared=true`. OS graphics libraries
remain system dependencies. There are no asset files, bindings generators,
Python scripts, Node packages or runtime Fitset/raylib DLLs to ship.

The build targets desktop macOS, Linux and Windows. macOS requires the normal
Apple development tools; Linux requires GLFW's X11 development libraries and
OpenGL support. Follow [raylib's Linux prerequisites](https://github.com/raysan5/raylib/wiki/Working-on-GNU-Linux)
for your distribution. Windows cross-build example:

```sh
scripts/zig build raylib-example -Draylib-example=true --release=safe \
  -Dtarget=x86_64-windows-gnu --prefix zig-out/raylib-windows
```

Ordinary Fitset builds do not fetch or compile raylib. The separate opt-in flag
keeps dependency resolution out of the library build graph. The headless model
tests also work without raylib. `-Dprofile=core` is sufficient; unavailable
advanced propagators are disabled in the UI.

## Explore

- **Harbor mesh:** 35 stations in a triangular mesh, requiring three channels.
- **Dense relays:** four connected K4 clusters, requiring four channels.
- **Island loop:** a 17-station odd cycle, requiring three channels.

Select a station, then click a colored channel or press **1–4** to pin it.
Select the same channel again to remove that pin. Right-click a station or press
**Backspace/Delete** to unpin. Linked equal-channel pins deliberately produce a
contradiction; the solver reports **NO SOLUTION**.

| Control | Action |
| --- | --- |
| Space / Run | Run or pause |
| S / Step | Perform one selected work quantum |
| R / Reset | Restart with current pins and seed |
| N / Network | Cycle network presets; clear old pins |
| C / Clear pins | Remove all pins |
| Tab | Select the next station |
| Channels | Cycle 2/3/4 channels; discard out-of-range pins |
| AC-3 / Cached / AC-4 | Recreate solver with selected propagation engine |
| MRV / dom/wdeg, Last conflict | Change variable selection policies |
| Seed | Increment the deterministic search seed |
| Work/frame | Cycle 32, 512 or 8192 primitive operations |

Domains can expand during backtracking. A singleton while search is running is
provisional; **ALL CLEAR** marks a completed solution. Work and workspace limits
have their own states and never mean UNSAT. The UI is resizable and supports
HiDPI displays; mouse coordinates stay in the same logical space as the drawing.

## Embedding pattern

`puzzle.c` is independent of raylib. It creates the immutable model through the
C builder API, queries workspace size/alignment, allocates once and initializes
the solver inside caller-owned memory. Stepping, reading domains and resetting
pins happen on the application's main thread. A step performs bounded work and
the render loop resumes each frame. Work units are not a wall-clock deadline.

Changing a graph, channel count or policy rebuilds the solver between frames.
Cleanup destroys the solver before freeing its workspace and model. The portable
allocator adapter pairs every aligned allocation with its original `malloc`
address. `view.c` owns drawing/input; `main.c` owns the window and frame loop.

## Verification

```sh
scripts/zig build test-raylib --release=safe
scripts/zig build test-raylib --release=safe -Dprofile=core -Dadvanced-propagation=false
scripts/zig build run-raylib -Draylib-example=true --release=safe -- \
  --smoke zig-out/spectrum-native.png
```

The headless test validates every link and pin independently across 54
preset/channel/propagator/heuristic configurations, then exercises conflicting
pins, recovery, domain reads and 100 reset cycles. With advanced propagation
disabled, 18 configurations run. The graphical smoke test opens a real window,
solves the mesh, resizes the window, exports a screenshot and exits with a failure status unless the
assignment is valid and the export succeeds. It requires a working display.

Verified locally on macOS ARM64: native OpenGL rendering and HiDPI screenshot,
headless tests, C address/undefined-behavior sanitizers, static linkage including
`-Dshared=true`, and Windows x64 cross-linking. Windows execution and Linux
desktop execution remain unverified for this example.
