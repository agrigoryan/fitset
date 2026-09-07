import { createEngine, State } from "../shared/runtime.mjs";
import { width, height, tiles, modelInput, restrictions } from "./model.mjs";

const element = (id) => document.getElementById(id);
const canvas = element("map");
const context = canvas.getContext("2d");
const total = width * height;
const candidates = tiles.map((_, index) => index);
let engine;
let model;
let solver;
let frame = 0;
let playing = false;
let status = "loading";
let error = null;
let domains = Array.from({ length: total }, () => candidates);
let assigned = 0;
let terminal = false;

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
      valueCapacity: total * tiles.length,
    });
    engine.reset(solver, restrictions(), seed);
    domains = Array.from({ length: total }, () => candidates);
    terminal = false;
    error = null;
    element("error").hidden = true;
    assigned = 0;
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
  const quantum = [500, 2000, 7000, 20000, 60000][
    Number(element("pace").value) - 1
  ];
  const metrics = engine.step(solver, quantum);
  assigned = 0;
  domains = domains.map((previous, variable) => {
    const domain = engine.domain(solver, variable) ?? previous;
    if (domain.length === 1) assigned++;
    return domain;
  });
  element("progress").textContent = `${assigned} / ${total}`;
  for (const id of ["decisions", "failures", "work"]) {
    element(id).textContent = metrics[id].toLocaleString();
  }
  if (metrics.state !== State.RUNNING) {
    terminal = true;
    stop();
    if (metrics.state === State.SOLVED) {
      setStatus("solved");
    } else {
      const name = Object.keys(State).find(
        (key) => State[key] === metrics.state,
      );
      setStatus(name?.toLowerCase().replaceAll("_", " ") ?? "stopped");
    }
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

function tile(variant, x, y, size, opacity = 1) {
  const ports = tiles[variant];
  const middleX = x + size / 2;
  const middleY = y + size / 2;
  context.globalAlpha = opacity;
  if (ports === 0) {
    context.fillStyle = "#91a17e";
    context.beginPath();
    context.arc(middleX, middleY, Math.max(1, size * 0.065), 0, Math.PI * 2);
    context.fill();
    return;
  }
  context.strokeStyle = "#344b40";
  context.lineWidth = Math.max(1.1, size * 0.2);
  context.lineCap = "butt";
  context.lineJoin = "round";
  context.beginPath();
  for (const [port, dx, dy] of [
    [1, 0, -1],
    [2, 1, 0],
    [4, 0, 1],
    [8, -1, 0],
  ]) {
    if (ports & port) {
      context.moveTo(middleX, middleY);
      context.lineTo(middleX + (dx * size) / 2, middleY + (dy * size) / 2);
    }
  }
  context.stroke();
  context.fillStyle = "#344b40";
  context.beginPath();
  context.arc(middleX, middleY, size * 0.1, 0, Math.PI * 2);
  context.fill();
}

function draw() {
  const bounds = canvas.getBoundingClientRect();
  const scale = Math.min(devicePixelRatio || 1, 2);
  const pixels = Math.round(bounds.width * scale);
  if (canvas.width !== pixels) {
    canvas.width = pixels;
    canvas.height = Math.round((pixels * height) / width);
  }
  context.setTransform(scale, 0, 0, scale, 0, 0);
  const size = bounds.width / width;
  context.globalAlpha = 1;
  context.fillStyle = "#e4e8d5";
  context.fillRect(0, 0, bounds.width, (bounds.width * height) / width);
  domains.forEach((domain, variable) => {
    const x = (variable % width) * size;
    const y = Math.floor(variable / width) * size;
    context.globalAlpha = 1;
    context.strokeStyle = "#c5ccb7";
    context.lineWidth = 0.5;
    context.strokeRect(x, y, size, size);
    if (domain.length === 1) {
      tile(domain[0], x, y, size);
    } else if (domain.length === 0) {
      context.fillStyle = "#b84e3260";
      context.fillRect(x, y, size, size);
    } else {
      domain.forEach((variant, index) => {
        const small = size / 3;
        tile(
          variant,
          x + (index % 3) * small,
          y + Math.floor(index / 3) * small,
          small,
          0.36,
        );
      });
    }
  });
  context.globalAlpha = 1;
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
