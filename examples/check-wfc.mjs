// Independent checks of the authored examples, using the actual Wasm solver.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Fitset, State } from "../bindings/web/fitset.mjs";
import * as roads from "./wfc-canvas/model.mjs";
import * as voxels from "./wfc-voxels/model.mjs";

const workLimit = 10_000_000n;
const quantum = 4096;
const seeds = [0, 42, 104];
const propagators = ["ac3", "cached", "ac4"];
const wasm =
  process.env.FITSET_WASM ??
  new URL("../zig-out/bin/fitset.wasm", import.meta.url);

function checkRoads(values) {
  assert.equal(values.length, roads.width * roads.height);
  const portsAt = (x, y) => roads.tiles[values[x + roads.width * y]];
  for (let y = 0; y < roads.height; y++) {
    for (let x = 0; x < roads.width; x++) {
      const ports = portsAt(x, y);
      assert.notEqual(ports, undefined, `Unknown road variant at ${x},${y}`);
      if (x + 1 < roads.width) {
        assert.equal(
          Boolean(ports & 2),
          Boolean(portsAt(x + 1, y) & 8),
          `Road mismatch east of ${x},${y}`,
        );
      }
      if (y + 1 < roads.height) {
        assert.equal(
          Boolean(ports & 4),
          Boolean(portsAt(x, y + 1) & 1),
          `Road mismatch south of ${x},${y}`,
        );
      }
      // Validate the intended border condition independently of the generated pins.
      if (y === 0) assert.equal(ports & 1, 0, "Open north border");
      if (x === roads.width - 1) assert.equal(ports & 2, 0, "Open east border");
      if (y === roads.height - 1)
        assert.equal(ports & 4, 0, "Open south border");
      if (x === 0) assert.equal(ports & 8, 0, "Open west border");
    }
  }
  assert.equal(
    portsAt(10, 7),
    15,
    "The authored center crossing must remain pinned",
  );
}

function checkVoxels(values) {
  assert.equal(values.length, voxels.width * voxels.height * voxels.depth);
  const tops = new Uint32Array(voxels.width * voxels.height);
  for (let y = 0; y < voxels.height; y++) {
    for (let x = 0; x < voxels.width; x++) {
      const column = Array.from(
        { length: voxels.depth },
        (_, z) => values[x + voxels.width * (y + voxels.height * z)],
      );
      const caps = column.flatMap((value, z) =>
        value === voxels.CAP ? [z] : [],
      );
      assert.equal(caps.length, 1, `Expected one surface at ${x},${y}`);
      const top = caps[0];
      tops[x + voxels.width * y] = top;
      assert(
        top > 0 && top < voxels.depth - 1,
        "Surface must lie between rock and sky",
      );

      // This material sequence checks vertical semantics without consulting rule pairs.
      for (let z = 0; z < voxels.depth; z++) {
        const expected =
          z < top ? voxels.BODY : z === top ? voxels.CAP : voxels.AIR;
        assert.equal(column[z], expected, `Invalid material at ${x},${y},${z}`);
      }
      if (
        x === 0 ||
        y === 0 ||
        x === voxels.width - 1 ||
        y === voxels.height - 1
      ) {
        assert.equal(top, 1, "Boundary surface must stay at layer 1");
      }
    }
  }
  assert.equal(
    tops[5 + voxels.width * 5],
    4,
    "Central surface must stay at layer 4",
  );
  for (let y = 0; y < voxels.height; y++) {
    for (let x = 0; x < voxels.width; x++) {
      const top = tops[x + voxels.width * y];
      if (x + 1 < voxels.width) {
        assert(
          Math.abs(top - tops[x + 1 + voxels.width * y]) <= 1,
          `Height discontinuity east of ${x},${y}`,
        );
      }
      if (y + 1 < voxels.height) {
        assert(
          Math.abs(top - tops[x + voxels.width * (y + 1)]) <= 1,
          `Height discontinuity south of ${x},${y}`,
        );
      }
    }
  }
}

function checkModel(engine, name, author, validate) {
  const input = author.modelInput();
  const model = engine.compileWfc(input);
  const total = input.width * input.height * (input.depth ?? 1);
  try {
    for (const propagation of propagators) {
      for (const seed of seeds) {
        const fixture = `${name}, ${propagation}, seed ${seed}`;
        const solver = engine.createSolver(model, {
          seed,
          flags: 3,
          propagation,
          variableOrder: "dom/wdeg",
          lastConflict: true,
          workLimit,
          frameCapacity: total + 1,
          trailCapacity: 16384,
          restrictionCapacity: total,
          valueCapacity: total * input.variants.length,
        });
        try {
          const pins = author.restrictions();
          engine.reset(solver, pins, seed);
          let metrics;
          let steps = 0;
          do {
            metrics = engine.step(solver, quantum);
            assert(
              metrics.consumed <= BigInt(quantum),
              `${fixture}: exceeded quantum`,
            );
            assert(
              ++steps <= Math.ceil(Number(workLimit) / quantum) + 1,
              `${fixture}: solver failed to terminate within the work budget`,
            );
            if (metrics.state === State.RUNNING) {
              assert(
                metrics.consumed > 0n,
                `${fixture}: running without progress`,
              );
            }
          } while (metrics.state === State.RUNNING);
          assert.equal(
            metrics.state,
            State.SOLVED,
            `${fixture}: stopped with state ${metrics.state}, reason ${metrics.reason}`,
          );

          const values = engine.values(solver);
          for (const pin of pins) {
            assert(
              pin.values.includes(values[pin.variable]),
              `${fixture}: violated pin for variable ${pin.variable}`,
            );
          }
          validate(values);
          for (let variable = 0; variable < total; variable++) {
            assert.deepEqual(
              engine.domain(solver, variable),
              Uint32Array.of(values[variable]),
              `${fixture}: completed domain disagrees with assignment`,
            );
          }
          console.log(`${fixture}: ${metrics.work} work units PASS`);
        } finally {
          engine.disposeSolver(solver);
        }
      }
    }
  } finally {
    engine.disposeModel(model);
  }
}

const engine = await Fitset.create(readFileSync(wasm));
try {
  checkModel(engine, "roads", roads, checkRoads);
  checkModel(engine, "voxels", voxels, checkVoxels);
  console.log(
    "WFC examples: 18 fixtures, independent model and domain checks PASS",
  );
} finally {
  engine.dispose();
}
