# Contributing

Use the pinned Zig compiler through `scripts/zig`. Run `scripts/zig fmt --check build.zig src tests`
and the relevant tests before committing. Solver changes require the profile/mode matrix:
`python3 scripts/qualify.py`. C ABI changes also require the installed C/C++ consumer checks:
`python3 scripts/ci-consumers.py`.

Follow [Zig's style guide](https://ziglang.org/documentation/0.16.0/#Style-Guide), then review readability
by hand. `zig fmt` does not decide where explanations or paragraph breaks belong.

- Separate functions, tests and major declaration groups with a blank line.
- Aim for 100 columns. Expand long signatures, initializers and nested control flow.
- Use descriptive names for persistent state, parameters and ownership. Short indices are fine in
  small loops; avoid chains of ambiguous one-letter aliases.
- Use `///` for public contracts: ownership, lifetime, failure conditions and important preconditions.
  Use `//!` for a short module overview and `//` for non-obvious invariants or tradeoffs. Do not
  restate a function name or narrate each statement.
- Preserve C ABI names and layouts. Prefer ordinary explicit code over clever compression or new
  abstractions that merely hide a few lines.
- Keep source files below 700 lines; split by responsibility when needed.

Use focused patches for substantive changes. Use language formatters for mechanical formatting,
then inspect their diff. Python should use conventional imports, functions and one statement per
line. C/C++ formatting follows `.clang-format`; JavaScript/TypeScript uses Prettier. Formatters are
development tools, not library dependencies. Historical research and machine-generated evidence
retain their original content; regenerate evidence through its scripts when required.
