import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { Fitset, State } from "../../../bindings/web/fitset.mjs";
import { graphs, modelInput } from "../src/graphs.mjs";

const engine = await Fitset.create(
  await readFile(
    process.env.FITSET_WASM ??
      new URL("../../../zig-out/bin/fitset.wasm", import.meta.url),
  ),
);
let checked = 0;
try {
  for (const graph of Object.values(graphs)) {
    for (const count of [2, 3, 4]) {
      for (const propagation of ["ac3", "cached", "ac4"]) {
        const model = engine.compile(modelInput(graph, count));
        const solver = engine.createSolver(model, {
          propagation,
          variableOrder: "dom/wdeg",
          lastConflict: true,
          seed: 42,
          restrictionCapacity: graph.nodes.length,
          valueCapacity: graph.nodes.length,
        });
        try {
          let metrics;
          do {
            metrics = engine.step(solver, 31);
            assert(metrics.work < 10_000_000n, "fixture exceeded work bound");
          } while (metrics.state === State.RUNNING);
          assert.equal(
            metrics.state,
            count >= graph.minimum ? State.SOLVED : State.UNSAT,
            `${graph.title}, ${count} colors, ${propagation}`,
          );
          if (metrics.state === State.SOLVED) {
            const values = engine.values(solver);
            for (const [left, right] of graph.edges)
              assert.notEqual(values[left], values[right]);
            for (let variable = 0; variable < graph.nodes.length; variable++) {
              assert.deepEqual(Array.from(engine.domain(solver, variable)), [
                values[variable],
              ]);
            }
          }
          const [left, right] = graph.edges[0];
          engine.reset(
            solver,
            [
              { variable: left, values: [0] },
              { variable: right, values: [0] },
            ],
            42,
          );
          do {
            metrics = engine.step(solver, 17);
          } while (metrics.state === State.RUNNING);
          assert.equal(
            metrics.state,
            State.UNSAT,
            "adjacent equal-color pins must contradict",
          );
          checked++;
        } finally {
          engine.disposeSolver(solver);
          engine.disposeModel(model);
        }
      }
    }
  }
} finally {
  engine.dispose();
}
console.log(
  `${checked} graph / palette / propagation combinations and contradictory pins: PASS`,
);
