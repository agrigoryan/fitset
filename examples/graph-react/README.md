# Chromatic

A React + SVG study of graph coloring, using Fitset's generic CSP API through WebAssembly. Every node is a variable; its domain contains colors. Each edge reuses a binary inequality relation. This example does not use WFC.

From the repository root:

```sh
scripts/zig build wasm --release=safe -Dprofile=wfc-count
cd examples/graph-react
npm ci
npm run dev
```

Open the local URL printed by Vite. Requires Node.js 20.19+ or 22.12+. No CDN, browser extension, backend service, or Python dependency. `predev` and `prebuild` copy the compiled Wasm into `public/`; rerun the command after rebuilding Fitset.

```sh
npm run build
npm run preview
npm test
```

`dist/` is a standalone static site. Serve it over HTTP; its Wasm and JavaScript URLs are relative. The gallery link points to the repository gallery at `/examples/`.

## Explore

- **Run / pause / step:** execute real bounded solver work. Work per step adjusts the quantum, not the algorithm. Running advances once every 55 ms so domain changes remain visible.
- **Domains:** dots inside an unassigned node show its remaining colors. A filled node has a singleton domain. The total counts singleton domains, including temporary assignments during search. Only **solved** confirms a complete valid coloring.
- **Pins:** pick a palette swatch, then tap or keyboard-activate a node. A ring marks a pinned node; activate again with the same color to release it. Pin changes restart search. Reset keeps pins; Clear pins removes them.
- **Policies:** compare AC-3, cached-support AC-3 and AC-4; choose MRV or dom/wdeg and optionally last-conflict. The library uses complete search with backtracking.
- **Contradictions:** K₄ and the seven-spoke wheel require four colors. Petersen requires three, the prism two. Adjacent equal-color pins also make a model impossible.

Changing the graph or available colors clears pins. Other configuration changes keep them. Solver/model handles are released when configuration changes or the app unmounts. `window.exampleState` exposes status, singleton count, total and any error for browser checks.

## Dependencies

React/React DOM 19.2.8 and Vite 8.2.2 are pinned with a lockfile. Registry versions and recent publication activity were checked on 2026-09-07. React and Vite have active upstream maintenance and broad adoption; only these three packages are direct dependencies. See the [React release notes](https://react.dev/blog/2025/10/01/react-19-2), [React versions](https://react.dev/versions) and [Vite guide](https://vite.dev/guide/) for maintained upstream documentation.

`npm test` exercises every graph with 2/3/4 colors under all three propagation algorithms, verifies solved edges and domain snapshots, and checks contradictory pins. It runs the actual Wasm binary, not a JavaScript coloring implementation.
