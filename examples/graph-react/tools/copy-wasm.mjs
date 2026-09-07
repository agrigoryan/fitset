import { copyFile, mkdir } from "node:fs/promises";

const source =
  process.env.FITSET_WASM ??
  new URL("../../../zig-out/bin/fitset.wasm", import.meta.url);
const destination = new URL("../public/fitset.wasm", import.meta.url);

await mkdir(new URL("../public/", import.meta.url), { recursive: true });
try {
  await copyFile(source, destination);
} catch (error) {
  console.error(
    "Build Wasm first: scripts/zig build wasm --release=safe -Dprofile=wfc-count",
  );
  throw error;
}
