import { Fitset, State } from "./fitset.mjs";

let engine;
let model;
let solver;
let revision = 0;
let scheduled = false;
let quantum = 257;
let lastProgress = 0;
let initializing = false;

function clearJob() {
  if (solver) {
    engine.cancel(solver);
    engine.disposeSolver(solver);
    solver = null;
  }
  if (model) {
    engine.disposeModel(model);
    model = null;
  }
}

function handleFailure(error) {
  if (error instanceof WebAssembly.RuntimeError) {
    // The entire instance is invalid; releasing its handles would reenter Wasm.
    engine = null;
    model = null;
    solver = null;
    initializing = false;
  } else {
    clearJob();
  }
}

function schedule() {
  if (!scheduled && solver) {
    scheduled = true;
    // A task boundary lets cancel/edit messages run before the next quantum.
    setTimeout(tick, 0);
  }
}

function tick() {
  scheduled = false;
  if (!solver) return;
  try {
    const metrics = engine.step(solver, quantum);
    if (metrics.state === State.RUNNING) {
      const now = performance.now();
      if (now - lastProgress >= 100) {
        postMessage({ type: "progress", revision, metrics });
        lastProgress = now;
      }
      schedule();
    } else {
      const values =
        metrics.state === State.SOLVED ? engine.values(solver) : null;
      postMessage(
        { type: "result", revision, metrics, values },
        values ? [values.buffer] : [],
      );
      engine.disposeSolver(solver);
      solver = null;
    }
  } catch (error) {
    postMessage({ type: "error", revision, message: error.message });
    handleFailure(error);
  }
}

self.onmessage = async ({ data }) => {
  try {
    if (data.type === "init") {
      if (engine || initializing) throw new Error("Already initialized");
      initializing = true;
      engine = await Fitset.create(
        data.wasm ?? new URL("./fitset.wasm", import.meta.url),
      );
      postMessage({ type: "ready" });
      return;
    }
    if (!engine) throw new Error("Initialize first");
    if (data.type === "start") {
      if (!Number.isSafeInteger(data.revision) || data.revision <= revision) {
        throw new Error("Revision must increase");
      }
      clearJob();
      revision = data.revision;
      quantum = data.quantum ?? 257;
      if (!Number.isSafeInteger(quantum) || quantum <= 0) {
        throw new RangeError("Positive quantum required");
      }
      model = data.wfc
        ? engine.compileWfc(data.wfc)
        : engine.compile(data.model);
      solver = engine.createSolver(model, data.options);
      if (data.restrictions) {
        engine.reset(solver, data.restrictions, data.options?.seed ?? 42n);
      }
      schedule();
    } else if (data.type === "cancel") {
      if (data.revision !== revision) return;
      if (solver) {
        engine.cancel(solver);
        schedule();
      }
    } else if (data.type === "dispose") {
      clearJob();
      engine.dispose();
      engine = null;
      postMessage({ type: "disposed" });
      close();
    } else {
      throw new Error("Unknown worker message");
    }
  } catch (error) {
    if (data.type === "init") initializing = false;
    if (data.type === "start" || error instanceof WebAssembly.RuntimeError) {
      handleFailure(error);
    }
    postMessage({ type: "error", revision, message: error.message });
  }
};
