import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const module = await WebAssembly.compile(
  readFileSync(process.env.FITSET_WASM ?? "zig-out/bin/fitset.wasm"),
);
assert.deepEqual(WebAssembly.Module.imports(module), []);
const { exports: e } = await WebAssembly.instantiate(module);
assert.equal(e.fitset_abi_version(), 1);
const bytes = e.memory.buffer.byteLength;
for (let i = 0; i < 10; i++) {
  const p = e.fitset_wasm_alloc(8 * 1024 * 1024);
  assert.ok(p);
  assert.equal(e.fitset_wasm_alloc(1), 0);
  e.fitset_wasm_free(p, 8 * 1024 * 1024);
}
assert.equal(e.memory.buffer.byteLength, bytes);
console.log("Wasm ABI, no imports, bounded OOM and reuse: PASS");
