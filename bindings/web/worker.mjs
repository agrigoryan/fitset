import { Fitset, State } from "./fitset.mjs";
let engine,
  model,
  solver,
  revision = 0,
  scheduled = false,
  quantum = 257,
  lastProgress = 0,
  initializing = false;
function clear() {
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
function failed(error) {
  if (error instanceof WebAssembly.RuntimeError) {
    engine = null;
    model = null;
    solver = null;
    initializing = false;
  } else clear();
}
function schedule() {
  if (!scheduled && solver) {
    scheduled = true;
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
    failed(error);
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
      if (!Number.isSafeInteger(data.revision) || data.revision <= revision)
        throw new Error("Revision must increase");
      clear();
      revision = data.revision;
      quantum = data.quantum ?? 257;
      if (!Number.isSafeInteger(quantum) || quantum <= 0)
        throw new RangeError("Positive quantum required");
      model = data.wfc
        ? engine.compileWfc(data.wfc)
        : engine.compile(data.model);
      solver = engine.createSolver(model, data.options);
      if (data.restrictions)
        engine.reset(solver, data.restrictions, data.options?.seed ?? 42n);
      schedule();
    } else if (data.type === "cancel") {
      if (data.revision !== revision) return;
      if (solver) {
        engine.cancel(solver);
        schedule();
      }
    } else if (data.type === "dispose") {
      clear();
      engine.dispose();
      engine = null;
      postMessage({ type: "disposed" });
      close();
    } else throw new Error("Unknown worker message");
  } catch (error) {
    if (data.type === "init") initializing = false;
    if (data.type === "start" || error instanceof WebAssembly.RuntimeError)
      failed(error);
    postMessage({ type: "error", revision, message: error.message });
  }
};
