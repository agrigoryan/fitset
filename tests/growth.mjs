import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fitset } from "../bindings/web/fitset.mjs";
const bytes = readFileSync("zig-out/bin/fitset-growth.wasm");
const { instance } = await WebAssembly.instantiate(bytes, {}),
  e = instance.exports;
const before = e.memory.buffer,
  ptr = e.fitset_wasm_alloc(9 * 1024 * 1024);
assert.ok(ptr);
assert.equal(before.byteLength, 0);
assert.ok(e.memory.buffer.byteLength > 16 * 1024 * 1024);
e.fitset_wasm_free(ptr, 9 * 1024 * 1024);
const all = e.fitset_wasm_alloc(32 * 1024 * 1024);
assert.ok(all);
assert.equal(e.fitset_wasm_alloc(1), 0);
e.fitset_wasm_free(all, 32 * 1024 * 1024);
const wrapped = new Fitset(e);
const m = wrapped.compile({
  universes: [{ size: 2 }],
  variables: [{ universe: 0 }],
});
const s = wrapped.createSolver(m);
let result;
do {
  result = wrapped.step(s);
} while (result.state === 0);
assert.equal(result.state, 2);
wrapped.dispose();
console.log(
  "Optional heap growth, detached views, hard cap, reuse and wrapper after growth: PASS",
);
