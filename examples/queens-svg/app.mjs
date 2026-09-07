import { createEngine, State } from "../shared/runtime.mjs";

const $ = (id) => document.getElementById(id);
const pins = new Map();
let engine,
  model,
  solver,
  size = 8,
  playing = false,
  frame = 0;
let domains = [],
  metrics,
  error = null;
const names = [
  "Running",
  "Stable",
  "Solved",
  "Impossible",
  "Attempt failed",
  "Limit reached",
  "Workspace limit",
  "Cancelled",
  "Internal error",
];

function stop() {
  playing = false;
  cancelAnimationFrame(frame);
  $("run").textContent = "Run";
}

function dispose() {
  stop();
  if (solver) engine.disposeSolver(solver);
  if (model) engine.disposeModel(model);
  solver = model = null;
}

function render() {
  let markup = "";
  const cell = 640 / size;
  for (let row = 0; row < size; row++) {
    const allowed =
      domains[row] ?? Array.from({ length: size }, (_, value) => value);
    for (let col = 0; col < size; col++) {
      const selected = allowed.length === 1 && allowed[0] === col;
      markup += `<g class="square ${(row + col) % 2 ? "dark" : ""} ${allowed.length ? "" : "empty-row"}" data-row="${row}" data-col="${col}" role="button" tabindex="0" aria-label="Row ${row + 1}, column ${col + 1}${pins.get(row) === col ? ", pinned" : ""}" aria-pressed="${pins.get(row) === col}" transform="translate(${col * cell} ${row * cell})"><rect class="tile" width="${cell}" height="${cell}"/>`;
      if (selected)
        markup += `<text class="queen" x="${cell / 2}" y="${cell * 0.79}" text-anchor="middle" style="font-size:${cell * 0.8}px">♛</text>`;
      else if (allowed.includes(col))
        markup += `<circle class="candidate" cx="${cell / 2}" cy="${cell / 2}" r="${cell * 0.065}"/>`;
      if (pins.get(row) === col)
        markup += `<rect class="pin" x="3" y="3" width="${cell - 6}" height="${cell - 6}"/>`;
      markup += "</g>";
    }
  }
  const focused = document.activeElement?.closest?.(".square");
  const focusKey = focused ? [focused.dataset.row, focused.dataset.col] : null;
  $("board").innerHTML = markup;
  if (focusKey)
    $("board")
      .querySelector(`[data-row="${focusKey[0]}"][data-col="${focusKey[1]}"]`)
      ?.focus();
  $("assigned").textContent =
    `${domains.filter((domain) => domain?.length === 1).length} / ${size}`;
  for (const key of ["decisions", "failures", "work"])
    $(key).textContent = String(metrics?.[key] ?? 0);
  $("status").textContent =
    error ??
    (metrics?.state === State.UNSAT
      ? "Impossible with these constraints"
      : metrics?.work === 0n
        ? "Ready · choose a square or run"
        : `${names[metrics.state]}${metrics.state === State.RUNNING && !playing ? " · paused" : ""}`);
  $("status").classList.toggle(
    "error",
    Boolean(error) || metrics?.state === State.UNSAT,
  );
  $("run").disabled = $("step").disabled =
    !solver || metrics?.state !== State.RUNNING;
  $("reset").disabled = $("clear").disabled = !engine;
}

function build() {
  if (!engine) return;
  dispose();
  error = null;
  size = Number($("size").value);
  for (const row of pins.keys())
    if (row >= size || pins.get(row) >= size) pins.delete(row);
  try {
    const relations = Array.from({ length: size - 1 }, (_, index) => ({
      x: 0,
      y: 0,
      pairs: Array.from({ length: size }, (_, a) =>
        Array.from({ length: size }, (_, b) => [a, b]),
      )
        .flat()
        .filter(([a, b]) => a !== b && Math.abs(a - b) !== index + 1),
    }));
    const binaries = [];
    for (let x = 0; x < size; x++)
      for (let y = x + 1; y < size; y++)
        binaries.push({ x, y, relation: y - x - 1 });
    model = engine.compile({
      universes: [{ size }],
      variables: Array.from({ length: size }, () => ({ universe: 0 })),
      relations,
      binaries,
    });
    solver = engine.createSolver(model, {
      propagation: $("propagation").value,
      variableOrder: $("order").value,
      lastConflict: $("conflict").checked,
      seed: Number($("seed").value),
      restrictionCapacity: size,
      valueCapacity: size,
      frameCapacity: 128,
      trailCapacity: 16384,
    });
    engine.reset(
      solver,
      [...pins].map(([variable, value]) => ({ variable, values: [value] })),
      Number($("seed").value),
    );
    domains = Array(size).fill(null);
    metrics = engine.metrics(solver);
  } catch (failure) {
    error = failure.message;
    dispose();
  }
  render();
}

function advance() {
  try {
    metrics = engine.step(solver, Number($("quantum").value));
    domains = Array.from({ length: size }, (_, row) =>
      engine.domain(solver, row),
    );
    if (metrics.state !== State.RUNNING) stop();
  } catch (failure) {
    error = failure.message;
    stop();
  }
  render();
}

function tick() {
  if (!playing) return;
  advance();
  if (playing) frame = requestAnimationFrame(tick);
}

$("run").onclick = () => {
  if (playing) stop();
  else {
    playing = true;
    $("run").textContent = "Pause";
    frame = requestAnimationFrame(tick);
  }
  render();
};
$("step").onclick = () => {
  stop();
  advance();
};
$("reset").onclick = build;
$("clear").onclick = () => {
  pins.clear();
  build();
};
for (const id of ["size", "propagation", "order", "conflict", "seed"])
  $(id).onchange = build;
function pin(event) {
  const square = event.target.closest(".square");
  if (!square || !engine) return;
  const row = Number(square.dataset.row),
    col = Number(square.dataset.col);
  if (pins.get(row) === col) pins.delete(row);
  else pins.set(row, col);
  build();
}
$("board").onclick = pin;
$("board").onkeydown = (event) => {
  if (event.key === "Enter" || event.key === " ") {
    event.preventDefault();
    pin(event);
  }
};
window.addEventListener("pagehide", () => {
  dispose();
  engine?.dispose();
});
window.addEventListener("pageshow", (event) => {
  if (event.persisted) location.reload();
});
Object.defineProperty(window, "exampleState", {
  get: () => ({
    status: error
      ? "error"
      : metrics
        ? names[metrics.state].toLowerCase()
        : "loading",
    assigned: domains.filter((domain) => domain?.length === 1).length,
    total: size,
    error,
    values: domains.map((domain) => (domain?.length === 1 ? domain[0] : null)),
    playing,
  }),
});
try {
  engine = await createEngine();
  build();
} catch (failure) {
  error = `Build Wasm first: ${failure.message}`;
  render();
}
