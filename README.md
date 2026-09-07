# Fitset

Small embeddable finite-domain CSP library in Zig, with Wave Function Collapse on top and a public C ABI. Intended for desktop/mobile games and applications, plus browser WebAssembly.

**Status: v0.1 implementation complete; release qualification has remaining platform gates.** Binary CSP, complete/greedy search, authored 2D/3D WFC, optional counts, C ABI and Wasm/worker bindings are implemented. No runtime package dependencies. Licensing awaits owner selection.

- [Build and use](./docs/BUILDING.md)
- [Contributing and code style](./CONTRIBUTING.md)
- [Design and implementation documents](./docs/README.md)
- [API and ownership](./docs/API.md)
- [Kernel policies and extension validation](./docs/KERNEL-EVOLUTION.md)
- [Qualification report](./docs/QUALIFICATION.md)
- [Qualification evidence](./docs/evidence/STATUS.md)
- [Browser wrapper](./bindings/web/README.md)
- [Six interactive browser examples](./examples/README.md)
- [Spectrum: native C17 + raylib example](./examples/raylib-spectrum/README.md)

Generic CSP and WFC share configurable search: MRV or dom/wdeg, last-conflict, advisory value hints,
and AC-3, cached-support or AC-4 propagation. Defaults remain MRV/AC-3. Advanced propagation can be
excluded at build time; optional policy arrays are included in the solver workspace-size query.
