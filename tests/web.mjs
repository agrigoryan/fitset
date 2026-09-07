import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fitset, State } from "../bindings/web/fitset.mjs";
const wasm = readFileSync(process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm");
const engine = await Fitset.create(wasm);
const input = {
  universes: [{ size: 2 }],
  variables: [{ universe: 0 }, { universe: 0 }],
  relations: [
    {
      x: 0,
      y: 0,
      pairs: [
        [0, 1],
        [1, 0],
      ],
    },
  ],
  binaries: [{ x: 0, y: 1, relation: 0 }],
};
for (let i = 0; i < 100; i++) {
  const model = engine.compile(input),
    s = engine.createSolver(model, {
      restrictionCapacity: 1,
      valueCapacity: 1,
    });
  assert(engine.modelBytes(model) > 0n);
  let result;
  do {
    result = engine.step(s, 1);
  } while (result.state === State.RUNNING);
  assert.equal(result.state, State.SOLVED);
  const values = engine.values(s);
  assert.notEqual(values[0], values[1]);
  assert.throws(() => engine.disposeModel(model));
  engine.reset(s, [{ variable: 0, values: [1] }]);
  do {
    result = engine.step(s, 7);
  } while (result.state === State.RUNNING);
  assert.deepEqual([...engine.values(s)], [1, 0]);
  engine.disposeSolver(s);
  assert.throws(() => engine.step(s));
  engine.disposeModel(model);
}
const other = await Fitset.create(wasm),
  model = engine.compile(input);
assert.throws(() => other.createSolver(model));
engine.disposeModel(model);
other.dispose();
const m = engine.compile(input),
  s = engine.createSolver(m);
engine.cancel(s);
assert.equal(engine.step(s).state, State.CANCELLED);
engine.dispose();
engine.dispose();
assert.throws(() => engine.compile(input));
console.log(
  "Web ownership, copied outputs, reset, cancellation and 100 disposal cycles: PASS",
);

const { instance } = await WebAssembly.instantiate(wasm, {});
let callsAfterTrap = 0,
  trapped = false;
const exports = Object.fromEntries(
  Object.entries(instance.exports).map(([name, value]) => [
    name,
    typeof value === "function"
      ? (...args) => {
          if (trapped) callsAfterTrap++;
          return value(...args);
        }
      : value,
  ]),
);
exports.fitset_step = () => {
  trapped = true;
  throw new WebAssembly.RuntimeError("injected trap");
};
const broken = new Fitset(exports),
  bm = broken.compile(input),
  bs = broken.createSolver(bm);
assert.throws(() => broken.step(bs), WebAssembly.RuntimeError);
broken.dispose();
assert.throws(() => broken.compile(input));
assert.equal(callsAfterTrap, 0);
console.log("Trapped instances discarded without native cleanup calls: PASS");
const quotaEngine = await Fitset.create(wasm);
assert.throws(
  () =>
    quotaEngine.compile({ ...input, universes: [{ size: 2, weights: [1] }] }),
  RangeError,
);
assert.throws(() =>
  quotaEngine.compile({ ...input, variables: [{ universe: 0, values: [2] }] }),
);
const huge = quotaEngine.compile(input);
assert.throws(
  () => quotaEngine.createSolver(huge, { trailCapacity: 0xffffffff }),
  (error) => error.code === 2 || error.code === 4,
);
quotaEngine.disposeModel(huge);
if (quotaEngine.capabilities & 4) {
  const m = quotaEngine.compileWfc({
    variants: [{ tile: 7 }, { tile: 9 }],
    width: 4,
    height: 1,
    rules: [0, 1].flatMap((axis) =>
      [0, 1].flatMap((from) => [0, 1].map((to) => ({ axis, from, to }))),
    ),
    quotas: [{ scope: [0, 1, 2, 3], members: [1], lo: 2, hi: 2 }],
  });
  const s = quotaEngine.createSolver(m);
  let result;
  do {
    result = quotaEngine.step(s, 7);
  } while (result.state === 0);
  assert.equal(result.state, State.SOLVED);
  assert.equal([...quotaEngine.values(s)].filter((v) => v === 1).length, 2);
}
quotaEngine.dispose();
console.log("Wrapper invalid input/OOM recovery and enabled WFC quotas: PASS");
