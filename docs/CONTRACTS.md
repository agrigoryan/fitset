# Fitset implementation contracts

ABI major: 1. Public symbols use `fitset_`; headers use fixed-width scalars, opaque handles and explicitly sized buffers. Zig package/module: `fitset`. Typed Zig errors are mapped to named stable status numbers. No Zig layout or compiler error number is public.

PCG: XSH-RR 64/32, multiplier 6364136223846793005, increment 109 (stream 54). Initialize zero state, transition once, add the unsigned 64-bit seed with wrapping, transition once. A 64-bit draw concatenates the first 32-bit draw as high bits and the next as low bits. Bounded draws reject values below `(0 - bound) % bound`, using unsigned wrapping. Every draw consumes work, including rejected draws. Seed 42 golden words: a15c02b7 7b47f409 ba1d3330 83d2f293 bfa4784b cbed606e.

Step work: each dispatch of a resumable primitive consumes one unit. A primitive performs at most one bitset-word examination/mutation, incidence visit, queue slot operation, variable/value examination, trail restoration or RNG draw. Constant phase changes may also consume a unit. No bulk operation proportional to model size is allowed in step. Initialization, queue cleanup, decisions, count scans and final validation retain cursors. Work units are an implementation-versioned scheduling contract, not elapsed time.

Browser fixed bridge: 8 MiB reusable heap in fixed 16 MiB linear memory, 1 MiB reserved stack. The bridge uses 256-byte units and supports alignment up to 256; allocation fails without growth. Host wrappers own exact allocation lengths and must free each allocation once. This is a first implementation, subject to measured memory overhead. No core allocator choice is prescribed by it. Native clients supply allocator callbacks; the browser bridge supplies its bounded allocator internally.

Builder/model creation and compilation allocate. Solver construction only partitions caller workspace and initializes a header. Solver reset validates/copies restrictions synchronously before incremental reconstruction. Public sizes are checked before narrowing to `usize`. Resource capacity failures never imply UNSAT. A C caller must supply valid addressable memory; arbitrary pointers and data races violate API preconditions.

Public headers are implemented and checked against C/C++ consumers. See [API.md](./API.md) for the finalized ownership, state, profile and preparation contracts. Packaging licensing remains pending the owner's choice; no third-party code is vendored.
