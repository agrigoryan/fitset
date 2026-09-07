import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { performance } from "node:perf_hooks";
import { Fitset, State } from "../bindings/web/fitset.mjs";
import * as roads from "../examples/wfc-canvas/model.mjs";
import * as voxels from "../examples/wfc-voxels/model.mjs";

const bytes = readFileSync(
  process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm",
);
const median = (values) =>
  [...values].sort((a, b) => a - b)[Math.floor(values.length / 2)];
const records = [];
for (const [name, fixture] of [
  ["roads-280", roads],
  ["voxels-700", voxels],
]) {
  const engine = await Fitset.create(bytes);
  try {
    const model = engine.compileWfc(fixture.modelInput());
    const restrictions = fixture.restrictions();
    const cells = fixture.width * fixture.height * (fixture.depth ?? 1);
    const solver = engine.createSolver(model, {
      propagation: "cached",
      frameCapacity: 1024,
      trailCapacity: 32768,
      restrictionCapacity: restrictions.length,
      valueCapacity: restrictions.reduce(
        (sum, pin) => sum + pin.values.length,
        0,
      ),
    });
    const solveMs = [],
      snapshotMs = [],
      assignmentMs = [];
    for (let run = 0; run < 14; run++) {
      const start = performance.now();
      engine.reset(solver, restrictions, 42);
      let metrics;
      do {
        metrics = engine.step(solver, 1_000_000);
      } while (metrics.state === State.RUNNING);
      if (metrics.state !== State.SOLVED)
        throw new Error(`${name}: state ${metrics.state}`);
      const solved = performance.now();
      let total = 0;
      for (let cell = 0; cell < cells; cell++)
        total += engine.domain(solver, cell).length;
      const copied = performance.now();
      if (total !== cells) throw new Error("Expected singleton domains");
      const values = engine.values(solver);
      const assigned = performance.now();
      if (values.length !== cells) throw new Error("Short assignment");
      if (run >= 3) {
        solveMs.push(solved - start);
        snapshotMs.push(copied - solved);
        assignmentMs.push(assigned - copied);
      }
    }
    records.push({
      name,
      cells,
      solve_median_ms: median(solveMs),
      domains_median_ms: median(snapshotMs),
      assignment_median_ms: median(assignmentMs),
    });
  } finally {
    engine.dispose();
  }
}
console.log(
  JSON.stringify(
    {
      node: process.version,
      wasm_sha256: createHash("sha256").update(bytes).digest("hex"),
      notes:
        "Node/V8; three warmups then eleven samples; cached supports; reused workspace; domains copied one variable at a time; no rendering",
      records,
    },
    null,
    2,
  ),
);
