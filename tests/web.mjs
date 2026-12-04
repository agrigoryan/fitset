import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fitset, State } from "../bindings/web/fitset.mjs";

const wasm = readFileSync(process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm");
const engine = await Fitset.create(wasm);
assert(engine.capabilities & 32);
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
  const model = engine.compile(input);
  const solver = engine.createSolver(model, {
    restrictionCapacity: 1,
    valueCapacity: 1,
  });
  assert(engine.modelBytes(model) > 0n);

  let result;
  do {
    result = engine.step(solver, 1);
  } while (result.state === State.RUNNING);
  assert.equal(result.state, State.SOLVED);
  const values = engine.values(solver);
  assert.notEqual(values[0], values[1]);
  assert.throws(() => engine.disposeModel(model));

  engine.reset(solver, [{ variable: 0, values: [1] }]);
  do {
    result = engine.step(solver, 7);
  } while (result.state === State.RUNNING);
  assert.deepEqual([...engine.values(solver)], [1, 0]);

  engine.disposeSolver(solver);
  assert.throws(() => engine.step(solver));
  engine.disposeModel(model);
}

const other = await Fitset.create(wasm);
// Cross both 32-bit halves and the next 64-bit domain word.
const domainValues = [0, 31, 32, 63, 64, 69];
const domainModel = engine.compile({
  universes: [{ size: 70 }],
  variables: [{ universe: 0, values: domainValues }],
  relations: [],
  binaries: [],
});
const domainSolver = engine.createSolver(domainModel, {
  mode: 0,
  restrictionCapacity: 1,
  valueCapacity: 1,
});
assert.equal(engine.domain(domainSolver, 0), null);
assert.throws(() => engine.domain(domainSolver, 1));
assert.throws(() => engine.domain(domainSolver, -1), RangeError);
let domainResult;
do {
  domainResult = engine.step(domainSolver, 1);
} while (domainResult.state === State.RUNNING);
assert.equal(domainResult.state, State.STABLE);
const domainSnapshot = engine.domain(domainSolver, 0);
assert(domainSnapshot instanceof Uint32Array);
assert.deepEqual([...domainSnapshot], domainValues);
engine.reset(domainSolver, [{ variable: 0, values: [64] }]);
assert.equal(engine.domain(domainSolver, 0), null);
do {
  domainResult = engine.step(domainSolver, 1);
} while (domainResult.state === State.RUNNING);
assert.deepEqual([...engine.domain(domainSolver, 0)], [64]);
assert.deepEqual([...domainSnapshot], domainValues);
engine.disposeSolver(domainSolver);
assert.throws(() => engine.domain(domainSolver, 0));
engine.disposeModel(domainModel);

const model = engine.compile(input);
assert.throws(() => other.createSolver(model));
engine.disposeModel(model);
other.dispose();

const cancelledModel = engine.compile(input);
const cancelledSolver = engine.createSolver(cancelledModel);
engine.cancel(cancelledSolver);
assert.equal(engine.step(cancelledSolver).state, State.CANCELLED);
engine.dispose();
engine.dispose();
assert.throws(() => engine.compile(input));
console.log(
  "Web ownership, copied outputs, reset, cancellation and 100 disposal cycles: PASS",
);

const { instance } = await WebAssembly.instantiate(wasm, {});
let callsAfterTrap = 0;
let trapped = false;

// A deliberately trapped instance must receive no further native calls, even frees.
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
const broken = new Fitset(exports);
const brokenModel = broken.compile(input);
const brokenSolver = broken.createSolver(brokenModel);
assert.throws(() => broken.step(brokenSolver), WebAssembly.RuntimeError);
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
const capacityModel = quotaEngine.compile(input);
assert.throws(
  () => quotaEngine.createSolver(capacityModel, { trailCapacity: 0xffffffff }),
  (error) => error.code === 2 || error.code === 4,
);
quotaEngine.disposeModel(capacityModel);

if (quotaEngine.capabilities & 4) {
  const quotaModel = quotaEngine.compileWfc({
    variants: [{ tile: 7 }, { tile: 9 }],
    width: 4,
    height: 1,
    rules: [0, 1].flatMap((axis) =>
      [0, 1].flatMap((from) => [0, 1].map((to) => ({ axis, from, to }))),
    ),
    quotas: [{ scope: [0, 1, 2, 3], members: [1], lo: 2, hi: 2 }],
  });
  const quotaSolver = quotaEngine.createSolver(quotaModel);
  let result;
  do {
    result = quotaEngine.step(quotaSolver, 7);
  } while (result.state === State.RUNNING);
  assert.equal(result.state, State.SOLVED);
  const solutions = new Set();
  while (result.state === State.SOLVED) {
    const values = [...quotaEngine.values(quotaSolver)];
    assert.equal(values.filter((value) => value === 1).length, 2);
    assert(!solutions.has(values.join()));
    solutions.add(values.join());
    quotaEngine.next(quotaSolver);
    assert.throws(() => quotaEngine.values(quotaSolver), (error) => error.code === 6);
    do {
      result = quotaEngine.step(quotaSolver, 7);
    } while (result.state === State.RUNNING);
  }
  assert.equal(result.state, State.UNSAT);
  assert.equal(solutions.size, 6);
  assert.throws(() => quotaEngine.next(quotaSolver), (error) => error.code === 6);
}
quotaEngine.dispose();
console.log("Wrapper invalid input/OOM recovery and enabled WFC quotas: PASS");
