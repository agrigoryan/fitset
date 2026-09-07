import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { Fitset, State } from "../bindings/web/fitset.mjs";

const bytes = readFileSync("zig-out/bin/fitset-growth.wasm");
const { instance } = await WebAssembly.instantiate(bytes, {});
const exports = instance.exports;

// Growing memory invalidates the old ArrayBuffer, even if the address stays the same.
const before = exports.memory.buffer;
const pointer = exports.fitset_wasm_alloc(9 * 1024 * 1024);
assert.ok(pointer);
assert.equal(before.byteLength, 0);
assert.ok(exports.memory.buffer.byteLength > 16 * 1024 * 1024);
exports.fitset_wasm_free(pointer, 9 * 1024 * 1024);

const all = exports.fitset_wasm_alloc(32 * 1024 * 1024);
assert.ok(all);
assert.equal(exports.fitset_wasm_alloc(1), 0);
exports.fitset_wasm_free(all, 32 * 1024 * 1024);

const wrapped = new Fitset(exports);
const model = wrapped.compile({
  universes: [{ size: 2 }],
  variables: [{ universe: 0 }],
});
const solver = wrapped.createSolver(model);
let result;
do {
  result = wrapped.step(solver);
} while (result.state === State.RUNNING);
assert.equal(result.state, State.SOLVED);
wrapped.dispose();

console.log(
  "Optional heap growth, detached views, hard cap, reuse and wrapper after growth: PASS",
);
