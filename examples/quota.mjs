// Node example: count a base tile across all of its explicit rotations.
import { readFileSync } from "node:fs";
import { Fitset, State } from "../bindings/web/fitset.mjs";

const engine = await Fitset.create(
  readFileSync(new URL("../zig-out/bin/fitset.wasm", import.meta.url)),
);

try {
  const variants = [
    { tile: 10, rotation: 0 },
    { tile: 10, rotation: 1 },
    { tile: 20, rotation: 0 },
  ];
  const roadVariants = variants.flatMap((variant, index) =>
    variant.tile === 10 ? [index] : [],
  );
  const model = engine.compileWfc({
    variants,
    width: 4,
    height: 1,
    rules: [0, 1].flatMap((axis) =>
      variants.flatMap((_, from) =>
        variants.map((_, to) => ({ axis, from, to })),
      ),
    ),
    quotas: [{ scope: [0, 1, 2, 3], members: roadVariants, lo: 2, hi: 2 }],
  });
  const solver = engine.createSolver(model, { flags: 3 });

  let result;
  do {
    result = engine.step(solver, 257);
  } while (result.state === State.RUNNING);
  if (result.state !== State.SOLVED) {
    throw new Error("Generation ended with state " + result.state);
  }

  const output = [...engine.values(solver)].map((id) => variants[id]);
  if (output.filter((variant) => variant.tile === 10).length !== 2) {
    throw new Error("Invalid quota");
  }
  console.log(output);
} finally {
  engine.dispose();
}
