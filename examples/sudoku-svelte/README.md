# Sudoku notes

A Svelte 5 + CSS Grid example of Fitset's generic CSP API. No Sudoku solver or
precomputed solution is embedded in the UI: every row, column and box becomes
binary inequality constraints over finite-domain variables. A shared inequality
relation serves all peer pairs; the 9 × 9 model has 81 variables and 810 constraints.

From the repository root:

```sh
zig build wasm --release=safe -Dprofile=wfc-count
cd examples/sudoku-svelte
npm ci
npm run dev
```

Open the local URL printed by Vite. Node 20.19+ or 22.12+ required. `predev` and
`prebuild` copy the repository's Wasm artifact into `public/`; build Fitset again
before restarting the example after a solver change.

```sh
npm run build
npm run preview
npm test
```

The production output is `dist/`, with relative asset paths and a local Wasm file.
Serve it over HTTP; no CDN, remote fonts or runtime network services are needed.
The gallery link points to `/examples/` in the repository's example server.

Choose a 4 × 4 or 9 × 9 preset. Click a cell and type a number (or use the number
pad) to edit clues; Delete/Backspace clears a clue and arrow keys move selection.
Editing clues or changing policies rebuilds the model and resets the search.
Run advances one work quantum per animation frame; Pause stops scheduling and
Step advances one quantum. Reset preserves the edited clues and policies.

Small pencil marks show copied domains from the actual engine. Before workspace
initialization finishes, the UI retains initial clue domains. A singleton domain
is provisional until the solver reports **Solved**; a later backtrack can change it.
Zero candidates or **No solution** indicate a contradiction. The impossible preset
intentionally duplicates a clue. All three propagation engines and both variable
orders are selectable; last-conflict is an independent option.

`npm test` solves all four presets with every propagation / variable-order
combination and independently checks the returned assignments, clues and expected
contradiction. The browser exposes `window.exampleState` for gallery smoke checks.

Dependencies are exact-pinned with a lockfile: Svelte 5.57.0, its official Vite
plugin 7.3.0 and Vite 8.2.2. Versions and compatibility checked against the npm
registry and [Svelte documentation](https://svelte.dev/docs/svelte/overview) /
[Vite documentation](https://vite.dev/guide/); all three actively maintained as of
September 2026. There are no other application dependencies.
