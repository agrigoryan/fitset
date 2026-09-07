// Browser examples import the real bindings and the locally built Wasm artifact.
export { Fitset, State } from "../../bindings/web/fitset.mjs";
import { Fitset } from "../../bindings/web/fitset.mjs";

export function createEngine() {
  return Fitset.create(
    new URL("../../zig-out/bin/fitset.wasm", import.meta.url),
  );
}
