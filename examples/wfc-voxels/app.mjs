import { createEngine, State } from "../shared/runtime.mjs";
import {
  width,
  height,
  depth,
  AIR,
  BODY,
  CAP,
  index,
  modelInput,
  restrictions,
} from "./model.mjs";

const element = (id) => document.getElementById(id);
const canvas = element("terrain");
const context = canvas.getContext("2d");
const total = width * height * depth;
let engine;
let model;
let solver;
let frame = 0;
let playing = false;
let terminal = false;
let status = "loading";
let assigned = 0;
let error = null;
let rotation = 0;
let domains = Array.from({ length: total }, () => [AIR, BODY, CAP]);

Object.defineProperty(window, "exampleState", {
  get: () => ({ status, assigned, total, error }),
});

function setStatus(message) {
  status = message;
  element("status").textContent = message;
  element("run").textContent = playing ? "Pause" : terminal ? "Replay" : "Run";
}

function stop() {
  playing = false;
  cancelAnimationFrame(frame);
  frame = 0;
}

function fail(cause) {
  stop();
  error = cause instanceof Error ? cause.message : String(cause);
  element("error").textContent = error;
  element("error").hidden = false;
  setStatus("error");
}

function restart(autoplay = true) {
  stop();
  try {
    if (solver) engine.disposeSolver(solver);
    solver = null;
    const seed = Number(element("seed").value);
    if (!Number.isInteger(seed) || seed < 0 || seed > 0xffffffff) {
      throw new Error("Choose a whole-number seed between 0 and 4294967295.");
    }
    solver = engine.createSolver(model, {
      seed,
      flags: 3,
      propagation: element("propagation").value,
      variableOrder: element("order").value,
      lastConflict: element("conflict").checked,
      frameCapacity: total + 1,
      trailCapacity: 16384,
      restrictionCapacity: total,
      valueCapacity: total,
    });
    engine.reset(solver, restrictions(), seed);
    domains = Array.from({ length: total }, () => [AIR, BODY, CAP]);
    assigned = 0;
    terminal = false;
    error = null;
    element("error").hidden = true;
    for (const id of ["decisions", "failures", "work"])
      element(id).textContent = "0";
    playing = autoplay;
    setStatus(playing ? "running" : "ready");
    draw();
    if (playing) frame = requestAnimationFrame(tick);
  } catch (cause) {
    fail(cause);
  }
}

function advance() {
  const metrics = engine.step(solver, 2000);
  assigned = 0;
  domains = domains.map((previous, variable) => {
    const domain = engine.domain(solver, variable) ?? previous;
    if (domain.length === 1) assigned++;
    return domain;
  });
  for (const id of ["decisions", "failures", "work"]) {
    element(id).textContent = metrics[id].toLocaleString();
  }
  if (metrics.state !== State.RUNNING) {
    terminal = true;
    stop();
    const name = Object.keys(State).find((key) => State[key] === metrics.state);
    setStatus(name?.toLowerCase().replaceAll("_", " ") ?? "stopped");
  }
  draw();
}

function tick() {
  if (!playing) return;
  try {
    advance();
    if (playing) frame = requestAnimationFrame(tick);
  } catch (cause) {
    fail(cause);
  }
}

function turn(x, y) {
  for (let count = 0; count < rotation; count++) [x, y] = [width - 1 - y, x];
  return [x, y];
}

function polygon(points, color, outline = "#18312d") {
  context.beginPath();
  points.forEach(([x, y], point) =>
    point ? context.lineTo(x, y) : context.moveTo(x, y),
  );
  context.closePath();
  if (color) {
    context.fillStyle = color;
    context.fill();
  }
  context.strokeStyle = outline;
  context.lineWidth = 0.6;
  context.stroke();
}

function draw() {
  const bounds = canvas.getBoundingClientRect();
  const scale = Math.min(devicePixelRatio || 1, 2);
  const pixels = Math.round(bounds.width * scale);
  if (canvas.width !== pixels) {
    canvas.width = pixels;
    canvas.height = Math.round(pixels / 1.35);
  }
  context.setTransform(scale, 0, 0, scale, 0, 0);
  const viewWidth = bounds.width;
  const viewHeight = viewWidth / 1.35;
  context.clearRect(0, 0, viewWidth, viewHeight);
  const unit = viewWidth / 26;
  const rise = unit * 0.78;
  const project = (x, y, z) => [
    viewWidth / 2 + (x - y) * unit,
    viewHeight * 0.37 + (x + y) * unit * 0.48 - z * rise,
  ];
  const ceiling = Number(element("layer").value);

  // The floor grid remains visible through unresolved or empty columns.
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      polygon(
        [
          project(x, y, 0),
          project(x + 1, y, 0),
          project(x + 1, y + 1, 0),
          project(x, y + 1, 0),
        ],
        "#203934",
        "#436257",
      );
    }
  }

  const columns = [];
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const [screenX, screenY] = turn(x, y);
      columns.push({ x, y, screenX, screenY });
    }
  }
  columns.sort(
    (left, right) =>
      left.screenX + left.screenY - right.screenX - right.screenY,
  );
  for (const column of columns) {
    const { x, y, screenX, screenY } = column;
    let possibleSurface = -1;
    for (let z = 0; z <= ceiling; z++) {
      const domain = domains[index(x, y, z)];
      if (domain.length > 1 && domain.includes(CAP)) possibleSurface = z;
      if (domain.length !== 1 || domain[0] === AIR) continue;
      const top = [
        project(screenX, screenY, z + 1),
        project(screenX + 1, screenY, z + 1),
        project(screenX + 1, screenY + 1, z + 1),
        project(screenX, screenY + 1, z + 1),
      ];
      const base = [
        project(screenX, screenY, z),
        project(screenX + 1, screenY, z),
        project(screenX + 1, screenY + 1, z),
        project(screenX, screenY + 1, z),
      ];
      const cap = domain[0] === CAP;
      const light = 36 + z * 4;
      polygon(
        [top[1], top[2], base[2], base[1]],
        cap ? "#688d72" : `hsl(156 15% ${light - 10}%)`,
      );
      polygon(
        [top[2], top[3], base[3], base[2]],
        cap ? "#446d5c" : `hsl(160 20% ${light - 19}%)`,
      );
      polygon(
        top,
        cap
          ? `hsl(${146 - z * 4} 27% ${63 + z * 2}%)`
          : `hsl(155 18% ${light}%)`,
      );
      if (cap && x === 5 && y === 5 && z === 4) {
        const [markerX, markerY] = project(screenX + 0.5, screenY + 0.5, z + 1);
        context.strokeStyle = "#f1a373";
        context.lineWidth = 1.5;
        context.beginPath();
        context.moveTo(markerX, markerY);
        context.lineTo(markerX, markerY - unit * 0.85);
        context.stroke();
        polygon(
          [
            [markerX, markerY - unit * 0.85],
            [markerX + unit * 0.35, markerY - unit * 0.7],
            [markerX, markerY - unit * 0.55],
          ],
          "#f1a373",
          "#f1a373",
        );
      }
    }
    if (possibleSurface >= 0) {
      const z = possibleSurface + 1;
      context.globalAlpha = 0.42;
      polygon(
        [
          project(screenX, screenY, z),
          project(screenX + 1, screenY, z),
          project(screenX + 1, screenY + 1, z),
          project(screenX, screenY + 1, z),
        ],
        null,
        "#a8c6ab",
      );
      context.globalAlpha = 1;
    }
  }
  element("progress").textContent = `${assigned} / ${total}`;
}

element("run").addEventListener("click", () => {
  if (terminal || error) return restart(true);
  if (playing) {
    stop();
    setStatus("paused");
  } else {
    playing = true;
    setStatus("running");
    frame = requestAnimationFrame(tick);
  }
});
element("step").addEventListener("click", () => {
  stop();
  if (terminal || error) restart(false);
  try {
    if (!solver || error) return;
    setStatus("paused");
    advance();
  } catch (cause) {
    fail(cause);
  }
});
element("reset").addEventListener("click", () => restart(true));
for (const id of ["seed", "propagation", "order", "conflict"]) {
  element(id).addEventListener("change", () => {
    if (engine && model) restart(true);
  });
}
element("rotate").addEventListener("click", () => {
  rotation = (rotation + 1) % 4;
  draw();
});
element("layer").addEventListener("input", () => {
  const layer = Number(element("layer").value);
  element("layer-label").textContent =
    `Layer ${layer}${layer === depth - 1 ? " · full volume" : ""}`;
  draw();
});
new ResizeObserver(draw).observe(canvas);
window.addEventListener("pagehide", () => {
  stop();
  engine?.dispose();
});
window.addEventListener("pageshow", (event) => {
  if (event.persisted) location.reload();
});

try {
  engine = await createEngine();
  model = engine.compileWfc(modelInput());
  for (const id of ["run", "step", "reset"]) element(id).disabled = false;
  restart(!matchMedia("(prefers-reduced-motion: reduce)").matches);
} catch (cause) {
  fail(cause);
}
