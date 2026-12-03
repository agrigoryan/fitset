import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fitset, State } from "../bindings/web/fitset.mjs";

const engine = await Fitset.create(
  readFileSync(process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm"),
);

for (const vector of JSON.parse(readFileSync("zig-out/vectors.json"))) {
  const model = engine.compile(vector.model);
  for (const quantum of [1, 7, 257, 0xffff_ffff_ffff_ffffn]) {
    const solver = engine.createSolver(model, {
      seed: BigInt(vector.seed),
      flags: 3,
    });
    let result;
    do {
      result = engine.step(solver, quantum);
    } while (result.state === State.RUNNING);

    assert.equal(result.state, vector.state);
    assert.equal(result.work.toString(), vector.work);
    if (result.state === State.SOLVED) {
      assert.deepEqual([...engine.values(solver)], vector.values);
    }
    engine.disposeSolver(solver);
  }
  engine.disposeModel(model);
}
engine.dispose();

console.log(
  "40 native/Wasm vectors x 4 quanta: solution, state and work match",
);
