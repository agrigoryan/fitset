# Fitset examples

Build and open the visual gallery:

```sh
scripts/zig build serve-examples --release=safe -Dprofile=wfc-count
```

Visit **http://127.0.0.1:8080/examples/**. Stop with Ctrl+C. Change the port with
`-- --port 8081`. Requirements: pinned Zig 0.16.0 and Node 20.19+ or 22.12+ with npm.
The Zig build graph builds Wasm, installs locked example dependencies and builds
the React/Svelte projects. No Python build step, CDN or application server.

| Study | Technology | Model |
| --- | --- | --- |
| [Road atlas](wfc-canvas/README.md) | JavaScript / Canvas 2D | Socket WFC on a 20×14 grid, pinned borders |
| [Land in layers](wfc-voxels/README.md) | JavaScript / isometric Canvas | Real 10×10×7 WFC volume, terrain cap/body/air rules |
| [Good neighbors](graph-react/README.md) | React / SVG | Graph coloring, editable color pins, impossible palettes |
| [Number notebook](sudoku-svelte/README.md) | Svelte / CSS Grid | 4×4 and 9×9 Sudoku, clue editing and candidate domains |
| [Quiet arrangement](queens-svg/README.md) | JavaScript / SVG | N-queens, pinned positions and unsatisfiable boards |
| [Three variables](arc-lab/README.md) | JavaScript / DOM / SVG | Arc consistency, propagation fixed points and complete search |

All six use the same compiled Fitset kernel. Controls select AC-3, cached supports
or AC-4; search examples expose MRV/dom-wdeg and last-conflict. These are different
policies within Fitset, not integrations with external solvers. Views read actual
copied domains from Wasm. Work quanta count solver operations, not milliseconds;
examples yield between quanta using timers or animation frames. For larger game worlds,
use the [worker wrapper](../bindings/web/README.md).

Build without starting the server using `scripts/zig build examples --release=safe`.
Run `scripts/zig build test-examples --release=safe` for independent WFC, graph and
Sudoku model checks across propagation engines. This test step needs Node and
Wasm, with no npm installation required.
Skip framework installation with `-Dframework-examples=false`; the four vanilla
examples still work, while React/Svelte links require their separately built `dist/`
folders. Their READMEs describe independent Vite development servers.

The gallery uses the fixed-memory Wasm artifact and requires a WFC-enabled profile
for both WFC studies, plus default advanced propagation for all selector options.
Use the command above for the full gallery. A custom `--prefix` is supported by the
Zig launcher; the local server maps the Wasm URL to that prefix. To serve manually
after a default-prefix build, run `node examples/serve.mjs` from any directory, or
serve the repository root with another HTTP server. Opening HTML via `file://`
does not provide the required Wasm/module fetches.

Native graphical example: [Spectrum — C17 + raylib](raylib-spectrum/README.md),
a radio-channel allocation puzzle using the public C header and static Fitset.
Run `scripts/zig build run-raylib -Draylib-example=true --release=safe`.

Other native embedding examples: [C17 checkerboard](checkerboard.c),
[Swift consumer](consumer.swift), and the [Android JNI smoke app](android/).
Native and mobile package commands are in [Building Fitset](../docs/BUILDING.md).
Recorded checks: [packaging and example evidence](../docs/evidence/EXAMPLES.md).
