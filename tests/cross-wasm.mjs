import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fitset } from "../bindings/web/fitset.mjs";
const e = await Fitset.create(
  readFileSync(process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm"),
);
for (const v of JSON.parse(readFileSync("zig-out/vectors.json"))) {
  const m = e.compile(v.model);
  for (const q of [1, 7, 257]) {
    const s = e.createSolver(m, { seed: BigInt(v.seed), flags: 3 });
    let r;
    do {
      r = e.step(s, q);
    } while (r.state === 0);
    assert.equal(r.state, v.state);
    assert.equal(r.work.toString(), v.work);
    if (r.state === 2) assert.deepEqual([...e.values(s)], v.values);
    e.disposeSolver(s);
  }
  e.disposeModel(m);
}
e.dispose();
console.log(
  "40 native/Wasm vectors x 3 quanta: solution, state and work match",
);
