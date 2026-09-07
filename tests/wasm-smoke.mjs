import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const module = await WebAssembly.compile(
  readFileSync(process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm"),
);
assert.deepEqual(WebAssembly.Module.imports(module), []);
const { exports } = await WebAssembly.instantiate(module);
assert.equal(exports.fitset_abi_version(), 1);

const bytes = exports.memory.buffer.byteLength;
for (let i = 0; i < 10; i++) {
  const pointer = exports.fitset_wasm_alloc(8 * 1024 * 1024);
  assert.ok(pointer);
  assert.equal(exports.fitset_wasm_alloc(1), 0);
  exports.fitset_wasm_free(pointer, 8 * 1024 * 1024);
}
assert.equal(exports.memory.buffer.byteLength, bytes);

console.log("Wasm ABI, no imports, bounded OOM and reuse: PASS");
