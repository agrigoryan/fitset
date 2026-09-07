import { copyFile, mkdir } from "node:fs/promises";

const source =
  process.env.FITSET_WASM ??
  new URL("../../../zig-out/bin/fitset.wasm", import.meta.url);
const destination = new URL("../public/fitset.wasm", import.meta.url);

await mkdir(new URL("../public/", import.meta.url), { recursive: true });
try {
  await copyFile(source, destination);
} catch (error) {
  throw new Error(
    "Build Fitset first: from the repository root run zig build wasm --release=safe -Dprofile=wfc-count",
    { cause: error },
  );
}
