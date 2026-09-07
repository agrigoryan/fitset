# Queens · SVG + JavaScript

From the repository root: `scripts/zig build serve-examples --release=safe -Dprofile=wfc-count`.
Open http://127.0.0.1:8080/examples/queens-svg/.

No frontend dependencies. Each row is one CSP variable; column choices are values. Shared binary
relations per row distance reject column and diagonal attacks. Click or keyboard-select a square
to pin a row, then step or run. A three-queen board is an intentional UNSAT example.

The real Wasm solver exposes provisional copied domains. Animation advances bounded work quanta,
including initialization and undo; it does not invent placements or guarantee one decision per frame.
Reconfiguration disposes old objects. The SVG is keyboard-accessible and scales to mobile screens.
