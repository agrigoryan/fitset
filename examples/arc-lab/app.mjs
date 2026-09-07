import { createEngine, State } from "../shared/runtime.mjs";

const $ = (id) => document.getElementById(id);
const labels = ["X", "Y", "Z"];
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
let engine,
  model,
  solver,
  metrics,
  playing = false,
  frame = 0,
  error = null;
let domains = labels.map(() => [0, 1, 2, 3, 4]);
let events = [];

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
  $("domains").innerHTML = labels
    .map(
      (name, variable) =>
        `<div class="variable"><h2>${name}</h2><div class="chips">${[0, 1, 2, 3, 4].map((value) => `<span role="img" class="chip ${domains[variable].includes(value) ? (domains[variable].length === 1 ? "sole" : "") : "removed"}" aria-label="${name} ${value}${domains[variable].includes(value) ? " allowed" : " removed"}">${value}</span>`).join("")}</div></div>`,
    )
    .join("");
  $("remaining").textContent = domains.reduce(
    (sum, values) => sum + values.length,
    0,
  );
  $("assigned").textContent =
    `${domains.filter((values) => values.length === 1).length} / 3`;
  $("work").textContent = String(metrics?.work ?? 0);
  $("decisions").textContent = String(metrics?.decisions ?? 0);
  $("status").textContent =
    error ??
    (metrics?.work === 0n
      ? "Ready · no work performed"
      : `${names[metrics?.state ?? 0]}${metrics?.state === 0 && !playing ? " · paused" : ""}`);
  $("status").classList.toggle(
    "error",
    Boolean(error) || metrics?.state === State.UNSAT,
  );
  $("run").disabled = $("step").disabled =
    !solver || metrics?.state !== State.RUNNING;
  $("reset").disabled = !engine;
  $("events").innerHTML = events.length
    ? events.map((event) => `<li>${event}</li>`).join("")
    : "<li>No domain changes yet.</li>";
  $("explain").textContent =
    metrics?.state === State.STABLE
      ? "Stable is not solved. Every remaining value has local support, but several assignments remain. Choose Complete search to find one."
      : metrics?.state === State.SOLVED
        ? "Solved. The complete assignment satisfies all three original rules."
        : metrics?.state === State.UNSAT
          ? "Impossible. At least one variable has no supported value under these restrictions. Remove the X restriction and reset."
          : "The engine advances in bounded work units. A step may scan a support without removing any value.";
}

function build() {
  if (!engine) return;
  dispose();
  error = null;
  events = [];
  domains = labels.map(() => [0, 1, 2, 3, 4]);
  try {
    const pairs = Array.from({ length: 5 }, (_, a) =>
      Array.from({ length: 5 }, (_, b) => [a, b]),
    ).flat();
    model = engine.compile({
      universes: [{ size: 5 }],
      variables: labels.map(() => ({ universe: 0 })),
      relations: [
        { x: 0, y: 0, pairs: pairs.filter(([a, b]) => a < b) },
        { x: 0, y: 0, pairs: pairs.filter(([a, b]) => a + b === 4) },
      ],
      binaries: [
        { x: 0, y: 1, relation: 0 },
        { x: 1, y: 2, relation: 0 },
        { x: 0, y: 2, relation: 1 },
      ],
    });
    solver = engine.createSolver(model, {
      mode: Number($("mode").value),
      propagation: $("propagation").value,
      restrictionCapacity: 1,
      valueCapacity: 1,
      frameCapacity: 16,
      trailCapacity: 128,
    });
    if ($("pin").value !== "")
      engine.reset(solver, [{ variable: 0, values: [Number($("pin").value)] }]);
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
    for (let variable = 0; variable < 3; variable++) {
      const current = engine.domain(solver, variable);
      if (current === null) continue;
      const removed = domains[variable].filter(
        (value) => !current.includes(value),
      );
      const restored = [...current].filter(
        (value) => !domains[variable].includes(value),
      );
      if (removed.length)
        events.unshift(
          `<b>${labels[variable]}</b> removed ${removed.join(", ")} · work ${metrics.work}`,
        );
      if (restored.length)
        events.unshift(
          `<b>${labels[variable]}</b> restored ${restored.join(", ")} · work ${metrics.work}`,
        );
      domains[variable] = [...current];
    }
    events = events.slice(0, 12);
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
for (const id of ["propagation", "mode", "pin"]) $(id).onchange = build;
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
    assigned: domains.filter((values) => values.length === 1).length,
    total: 3,
    error,
    domains,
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
