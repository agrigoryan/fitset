import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { Fitset, State } from "../../../bindings/web/fitset.mjs";
import { cluesFor, peers, presets, sudokuModel } from "../src/model.js";

const engine = await Fitset.create(
  await readFile(
    process.env.FITSET_WASM ??
      new URL("../../../zig-out/bin/fitset.wasm", import.meta.url),
  ),
);
let checked = 0;

try {
  for (const propagation of ["ac3", "cached", "ac4"]) {
    for (const variableOrder of ["mrv", "dom/wdeg"]) {
      for (const [name, preset] of Object.entries(presets)) {
        const clues = cluesFor(preset);
        const model = engine.compile(sudokuModel(preset.size, clues));
        const solver = engine.createSolver(model, {
          propagation,
          variableOrder,
          lastConflict: true,
          workLimit: 100_000_000,
          seed: 42,
        });

        try {
          let result;
          do {
            result = engine.step(solver, 10_000);
          } while (result.state === State.RUNNING);

          if (name === "contradiction") {
            assert.equal(result.state, State.UNSAT);
          } else {
            assert.equal(
              result.state,
              State.SOLVED,
              `${name}/${propagation}/${variableOrder}`,
            );
            const values = engine.values(solver);
            for (let first = 0; first < values.length; first++) {
              if (clues[first]) assert.equal(values[first] + 1, clues[first]);
              for (let second = first + 1; second < values.length; second++) {
                if (peers(preset.size, first, second))
                  assert.notEqual(values[first], values[second]);
              }
            }
          }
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
  `Sudoku: ${checked} preset / propagation / heuristic combinations verified.`,
);
