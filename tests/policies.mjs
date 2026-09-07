import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { Fitset, State } from "../bindings/web/fitset.mjs";

const engine = await Fitset.create(
  await readFile(process.env.FITSET_WASM || "zig-out/bin/fitset.wasm"),
);
const model = engine.compile({
  universes: [{ size: 2 }],
  variables: [{ universe: 0 }, { universe: 0 }, { universe: 0 }],
  relations: [
    {
      x: 0,
      y: 0,
      pairs: [
        [0, 0],
        [1, 0],
        [1, 1],
      ],
    },
    {
      x: 0,
      y: 0,
      pairs: [
        [0, 1],
        [1, 0],
        [1, 1],
      ],
    },
    {
      x: 0,
      y: 0,
      pairs: [
        [0, 0],
        [1, 1],
      ],
    },
  ],
  binaries: [
    { x: 0, y: 1, relation: 0 },
    { x: 0, y: 2, relation: 1 },
    { x: 1, y: 2, relation: 2 },
  ],
});
for (const [variableOrder, propagation] of ["mrv", "dom/wdeg"].flatMap(
  (order) =>
    (engine.capabilities & 16 ? ["ac3", "cached", "ac4"] : ["ac3"]).map(
      (policy) => [order, policy],
    ),
)) {
  const solver = engine.createSolver(model, {
    variableOrder,
    propagation,
    lastConflict: true,
    hints: [{ variable: 0, value: 0 }],
  });
  for (let run = 0; run < 2; run++) {
    assert.throws(() => engine.setHints(solver, [{ variable: 3, value: 0 }]));
    let result;
    do {
      result = engine.step(solver, run === 0 ? 1 : 257);
      assert(result.work < 100000n);
    } while (result.state === State.RUNNING);
    assert.equal(result.state, State.SOLVED);
    assert.equal(engine.values(solver)[0], 1);
    assert(result.failures > 0n);
    engine.reset(solver);
  }
  engine.setHints(solver, []);
  engine.disposeSolver(solver);
}
assert.throws(() => engine.createSolver(model, { variableOrder: "unknown" }));
assert.throws(() => engine.createSolver(model, { propagation: "unknown" }));
assert.throws(() => engine.createSolver(model, { flags: 96 }));
assert.throws(() =>
  engine.createSolver(model, { hints: [{ variable: 4, value: 0 }] }),
);
engine.dispose();
console.log(
  "Browser CSP policies, advisory hints, transactional errors and reset: PASS",
);
