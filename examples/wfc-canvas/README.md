# Road atlas

Dependency-free JavaScript, Canvas 2D and the real Fitset Wasm solver.

From the repository root:

```sh
scripts/zig build serve-examples --release=safe -Dprofile=wfc-count
```

Open <http://localhost:8080/examples/wfc-canvas/>. No npm install or network assets.

The 20 × 14 authored WFC model has eight road/meadow variants. Four binary socket
values describe each tile's edges; neighboring sockets must match. Root restrictions
close the outside borders and force a crossing in the middle. Separate loops are
valid: matching edges do not imply a connected road network.

Run/pause controls requestAnimationFrame scheduling. Step spends one bounded work
quantum. Redraw repeats the current seed; changing seed or policies starts a fresh
solver. Choose AC-3, cached supports or AC-4 independently of MRV/dom-wdeg and
last-conflict. Pace changes work per animation frame, not model semantics.

The small glyphs are copied live domain values, not an invented animation. Solved
tiles remain provisional while search is running. The status and metrics distinguish
successful solving, contradictions and resource limits. Reduced-motion preferences
start the example paused. Each restart destroys the preceding solver; page exit
disposes the engine and its model.

`model.mjs` contains the pure model authoring code. `app.mjs` owns the solver and
renderer. `window.exampleState` exposes status, assigned count, total and error for
browser smoke tests.
