import { createServer } from "node:http";
import { readFile, realpath, stat } from "node:fs/promises";
import { extname, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const requestedWasmDirectory = resolve(
  process.env.FITSET_WASM_DIR ?? resolve(root, "zig-out/bin"),
);
const wasmDirectory = await realpath(requestedWasmDirectory).catch((error) => {
  if (error.code === "ENOENT") return requestedWasmDirectory;
  throw error;
});
const args = process.argv.slice(2);
if (args.length && (args.length !== 2 || args[0] !== "--port")) {
  throw new Error("Usage: node examples/serve.mjs [--port 8080]");
}
const port = args.length ? Number(args[1]) : 8080;
if (!Number.isInteger(port) || port < 1 || port > 65535) {
  throw new Error("Port must be an integer from 1 to 65535");
}
const mime = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".wasm": "application/wasm",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
  ".json": "application/json",
};
const allowed = await Promise.all(
  [resolve(root, "examples"), resolve(root, "bindings/web"), wasmDirectory].map(
    (directory) =>
      realpath(directory).catch((error) => {
        if (error.code === "ENOENT") return directory;
        throw error;
      }),
  ),
);
const permitted = (path) => allowed.some((dir) => path.startsWith(dir + sep));

const server = createServer(async (request, response) => {
  if (request.method !== "GET" && request.method !== "HEAD") {
    response.writeHead(405, { Allow: "GET, HEAD" }).end();
    return;
  }
  try {
    const url = new URL(request.url, "http://localhost");
    if (url.pathname === "/") {
      response.writeHead(302, { Location: "/examples/" }).end();
      return;
    }
    const pathname = decodeURIComponent(url.pathname);
    if (
      pathname
        .split("/")
        .some((part) => part.startsWith(".") || part === "node_modules")
    ) {
      response.writeHead(404).end();
      return;
    }
    let path = pathname.startsWith("/zig-out/bin/")
      ? resolve(wasmDirectory, pathname.slice("/zig-out/bin/".length))
      : resolve(root, `.${pathname}`);
    if ((await stat(path)).isDirectory()) {
      if (!url.pathname.endsWith("/")) {
        response.writeHead(302, { Location: `${url.pathname}/` }).end();
        return;
      }
      path = resolve(path, "index.html");
    }
    path = await realpath(path);
    if (!permitted(path)) {
      response.writeHead(404).end();
      return;
    }
    const bytes = await readFile(path);
    response.writeHead(200, {
      "Content-Type": mime[extname(path)] ?? "application/octet-stream",
      "Content-Length": bytes.length,
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    });
    response.end(request.method === "HEAD" ? undefined : bytes);
  } catch {
    response.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
    response.end(
      "Not found. Build the gallery with scripts/zig build examples first.\n",
    );
  }
});

server.on("error", (error) => {
  console.error(error.message);
  process.exitCode = 1;
});
server.listen(port, "127.0.0.1", () => {
  console.log(`Fitset examples: http://127.0.0.1:${port}/examples/`);
  console.log("Ctrl+C to stop.");
});
process.on("SIGINT", () => server.close());
process.on("SIGTERM", () => server.close());
