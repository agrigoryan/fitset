/** Solver outcomes. Only SOLVED permits reading a complete assignment. */
export const State = Object.freeze({
  RUNNING: 0,
  STABLE: 1,
  SOLVED: 2,
  UNSAT: 3,
  ATTEMPT_FAILED: 4,
  LIMIT_REACHED: 5,
  RESOURCE_LIMIT: 6,
  CANCELLED: 7,
  INTERNAL_ERROR: 8,
});

function u32(value) {
  if (!Number.isInteger(value) || value < 0 || value > 0xffffffff) {
    throw new RangeError("Expected uint32");
  }
  return value;
}

function u64(value) {
  if (typeof value === "number" && !Number.isSafeInteger(value)) {
    throw new RangeError("Use BigInt for large integers");
  }
  const integer = BigInt(value);
  if (integer < 0n || integer > 0xffffffffffffffffn) {
    throw new RangeError("Expected uint64");
  }
  return integer;
}

function check(code) {
  if (code) throw Object.assign(new Error(`Fitset status ${code}`), { code });
}

/** Owns one Wasm instance and its handles. Inputs and returned arrays are copied. */
export class Fitset {
  #exports;
  #models = new Map();
  #solvers = new Map();
  #closed = false;

  static async create(
    source = new URL(/* @vite-ignore */ "./fitset.wasm", import.meta.url),
  ) {
    let bytes = source;
    if (!(source instanceof ArrayBuffer || ArrayBuffer.isView(source))) {
      const response = await fetch(source);
      if (!response.ok) throw new Error(`Wasm HTTP ${response.status}`);
      bytes = await response.arrayBuffer();
    }

    const { instance } = await WebAssembly.instantiate(bytes, {});
    return new Fitset(instance.exports);
  }

  constructor(exports) {
    this.#exports = Object.fromEntries(
      Object.entries(exports).map(([name, value]) => [
        name,
        typeof value === "function" ? this.#guard(value) : value,
      ]),
    );
    if (
      exports.fitset_abi_version() !== 1 ||
      exports.fitset_wasm_options_size() !== 64 ||
      exports.fitset_wasm_metrics_size() !== 56
    ) {
      throw new Error("Incompatible Fitset ABI");
    }
  }

  #guard(nativeFunction) {
    return (...args) => {
      if (this.#closed) throw new Error("Fitset disposed or trapped");
      try {
        return nativeFunction(...args);
      } catch (error) {
        // A trap invalidates the entire instance, including its allocator.
        if (error instanceof WebAssembly.RuntimeError) {
          this.#closed = true;
          this.#models.clear();
          this.#solvers.clear();
        }
        throw error;
      }
    };
  }

  get capabilities() {
    return this.#exports.fitset_capabilities();
  }

  #view() {
    // memory.grow detaches old views; acquire one after each native call.
    return new DataView(this.#exports.memory.buffer);
  }

  #scope(callback) {
    if (this.#closed) throw new Error("Fitset disposed");
    const owned = [];

    const allocate = (bytes) => {
      u32(bytes);
      if (!bytes) return 0;
      const pointer = this.#exports.fitset_wasm_alloc(bytes) >>> 0;
      if (!pointer) {
        throw Object.assign(new Error("Wasm heap exhausted"), { code: 2 });
      }
      owned.push([pointer, bytes]);
      return pointer;
    };

    const stageArray = (values) => {
      const copy = Array.from(values, u32);
      const pointer = allocate(copy.length * 4);
      const view = this.#view();
      copy.forEach((value, index) =>
        view.setUint32(pointer + index * 4, value, true),
      );
      return [pointer, copy.length];
    };

    try {
      return callback(allocate, stageArray);
    } finally {
      // Staging is temporary. Do not reenter cleanup while unwinding a trap.
      if (!this.#closed) {
        for (const [pointer, bytes] of owned.reverse()) {
          this.#exports.fitset_wasm_free(pointer, bytes);
        }
      }
    }
  }

  #model(handle) {
    const model = this.#models.get(handle);
    if (!model) throw new Error("Disposed or foreign model");
    return model;
  }

  #solver(handle) {
    const solver = this.#solvers.get(handle);
    if (!solver) throw new Error("Disposed or foreign solver");
    return solver;
  }

  #ownModel(pointer, variableCount) {
    const handle = Object.freeze({ kind: "model" });
    this.#models.set(handle, { pointer, variableCount, solvers: new Set() });
    return handle;
  }

  /** Compiles an independent model; omitted variable values mean the full universe. */
  compile({
    universes,
    variables,
    relations = [],
    binaries = [],
    counts = [],
  }) {
    return this.#scope((allocate, stageArray) => {
      const out = allocate(4);
      check(this.#exports.fitset_wasm_builder_create(out));
      const builder = this.#view().getUint32(out, true);

      try {
        for (const universe of universes) {
          const [weights, weightCount] = universe.weights
            ? stageArray(universe.weights)
            : [0, 0];
          if (universe.weights && weightCount !== universe.size) {
            throw new RangeError("Weight length");
          }
          check(
            this.#exports.fitset_add_universe(
              builder,
              u32(universe.size),
              weights,
              out,
            ),
          );
        }

        for (const variable of variables) {
          const [values, length] =
            variable.values === undefined
              ? [0, 0]
              : stageArray(variable.values);
          check(
            this.#exports.fitset_add_variable(
              builder,
              u32(variable.universe),
              values,
              BigInt(length),
              variable.values === undefined ? 1 : 0,
              out,
            ),
          );
        }

        for (const relation of relations) {
          for (const pair of relation.pairs) {
            if (pair.length !== 2) throw new RangeError("Pair length");
          }
          const [pairs, length] = stageArray(relation.pairs.flat());
          check(
            this.#exports.fitset_add_relation(
              builder,
              u32(relation.x),
              u32(relation.y),
              pairs,
              BigInt(length / 2),
              out,
            ),
          );
        }

        for (const binary of binaries) {
          check(
            this.#exports.fitset_add_binary(
              builder,
              u32(binary.x),
              u32(binary.y),
              u32(binary.relation),
            ),
          );
        }

        for (const count of counts) {
          const [scope, scopeLength] = stageArray(count.scope);
          const [members, memberLength] = stageArray(count.members);
          check(
            this.#exports.fitset_add_count(
              builder,
              u32(count.universe),
              scope,
              BigInt(scopeLength),
              members,
              BigInt(memberLength),
              u32(count.lo),
              u32(count.hi),
            ),
          );
        }

        check(this.#exports.fitset_compile(builder, out));
        return this.#ownModel(
          this.#view().getUint32(out, true),
          variables.length,
        );
      } finally {
        if (!this.#closed) this.#exports.fitset_builder_destroy(builder);
      }
    });
  }

  /** Variant order defines value IDs. Quota members must include each intended rotation. */
  compileWfc({
    variants,
    width,
    height,
    depth = 1,
    dimensions = 2,
    periodic = 0,
    rules,
    sockets = false,
    quotas = [],
  }) {
    return this.#scope((allocate, stageArray) => {
      const packedVariants = variants.flatMap((variant) => {
        const labels = variant.sockets ?? [0, 0, 0, 0, 0, 0];
        if (labels.length !== 6) throw new RangeError("Six sockets required");
        return [
          variant.tile,
          variant.rotation ?? 0,
          variant.weight ?? 1,
          ...labels,
        ];
      });
      const [variantPointer] = stageArray(packedVariants);
      const [gridPointer] = stageArray([
        width,
        height,
        depth,
        dimensions,
        periodic,
      ]);
      const [rulePointer] = stageArray(
        rules.flatMap((rule) => [rule.axis, rule.from, rule.to]),
      );
      const out = allocate(4);

      if (quotas.length) {
        // wasm32 quota records use 32-bit pointers but 64-bit lengths/alignment.
        const quotaPointer = allocate(quotas.length * 40);
        quotas.forEach((quota, index) => {
          const [scope, scopeLength] = stageArray(quota.scope);
          const [members, memberLength] = stageArray(quota.members);
          const view = this.#view();
          const record = quotaPointer + index * 40;
          view.setUint32(record, scope, true);
          view.setBigUint64(record + 8, BigInt(scopeLength), true);
          view.setUint32(record + 16, members, true);
          view.setBigUint64(record + 24, BigInt(memberLength), true);
          view.setUint32(record + 32, u32(quota.lo), true);
          view.setUint32(record + 36, u32(quota.hi), true);
        });
        check(
          this.#exports.fitset_wasm_wfc_quotas(
            variantPointer,
            variants.length,
            gridPointer,
            rulePointer,
            rules.length,
            sockets ? 1 : 0,
            quotaPointer,
            quotas.length,
            out,
          ),
        );
      } else {
        check(
          this.#exports.fitset_wasm_wfc_compile(
            variantPointer,
            variants.length,
            gridPointer,
            rulePointer,
            rules.length,
            sockets ? 1 : 0,
            out,
          ),
        );
      }

      return this.#ownModel(
        this.#view().getUint32(out, true),
        width * height * depth,
      );
    });
  }

  /** Requested model allocation bytes, excluding allocator bookkeeping. */
  modelBytes(model) {
    const record = this.#model(model);
    return this.#scope((allocate) => {
      const out = allocate(8);
      check(this.#exports.fitset_model_bytes(record.pointer, out));
      return this.#view().getBigUint64(out, true);
    });
  }

  /** The model remains borrowed until this solver is disposed. */
  createSolver(model, options = {}) {
    const record = this.#model(model);
    let flags = u32(options.flags ?? 0);
    if (options.variableOrder !== undefined) {
      if (!["mrv", "dom/wdeg"].includes(options.variableOrder)) {
        throw new RangeError("Unknown variable order");
      }
      flags = (flags & ~4) | (options.variableOrder === "dom/wdeg" ? 4 : 0);
    }
    if (options.lastConflict !== undefined) {
      flags = (flags & ~8) | (options.lastConflict ? 8 : 0);
    }
    if (options.valueHints || options.hints !== undefined) flags |= 16;
    if (options.propagation !== undefined) {
      const policies = { ac3: 0, cached: 32, ac4: 64 };
      if (!Object.hasOwn(policies, options.propagation)) {
        throw new RangeError("Unknown propagation policy");
      }
      flags = (flags & ~96) | policies[options.propagation];
    }
    return this.#scope((allocate) => {
      const optionsPointer = allocate(64);
      const out = allocate(4);
      this.#exports.fitset_options_default(optionsPointer);
      const view = this.#view();

      // Version-1 C ABI offsets; constructor and native layout tests check this contract.
      for (const [key, offset] of Object.entries({
        mode: 8,
        trailCapacity: 40,
        frameCapacity: 44,
        restarts: 48,
        restrictionCapacity: 52,
        valueCapacity: 56,
      })) {
        if (options[key] !== undefined) {
          view.setUint32(optionsPointer + offset, u32(options[key]), true);
        }
      }
      view.setUint32(optionsPointer + 12, flags, true);
      for (const [key, offset] of Object.entries({
        seed: 16,
        workLimit: 24,
        decisionLimit: 32,
      })) {
        if (options[key] !== undefined) {
          view.setBigUint64(optionsPointer + offset, u64(options[key]), true);
        }
      }

      check(
        this.#exports.fitset_wasm_solver_create(
          record.pointer,
          optionsPointer,
          out,
        ),
      );
      const handle = Object.freeze({ kind: "solver" });
      this.#solvers.set(handle, {
        pointer: this.#view().getUint32(out, true),
        model,
      });
      record.solvers.add(handle);
      try {
        if (options.hints !== undefined) this.setHints(handle, options.hints);
      } catch (error) {
        if (!this.#closed) this.disposeSolver(handle);
        throw error;
      }
      return handle;
    });
  }

  /** Copies a replacement hint map. Hints guide choices without pinning variables. */
  setHints(solver, hints) {
    const record = this.#solver(solver);
    return this.#scope((allocate) => {
      const pointer = allocate(hints.length * 8);
      const view = this.#view();
      hints.forEach((hint, index) => {
        view.setUint32(pointer + index * 8, u32(hint.variable), true);
        view.setUint32(pointer + index * 8 + 4, u32(hint.value), true);
      });
      check(
        this.#exports.fitset_set_hints(
          record.pointer,
          pointer,
          BigInt(hints.length),
        ),
      );
    });
  }

  /** Runs at most quantum primitive work units; the caller schedules between calls. */
  step(solver, quantum = 257) {
    const record = this.#solver(solver);
    return this.#scope((allocate) => {
      const used = allocate(8);
      check(this.#exports.fitset_step(record.pointer, u64(quantum), used));
      return {
        ...this.metrics(solver),
        consumed: this.#view().getBigUint64(used, true),
      };
    });
  }

  metrics(solver) {
    const record = this.#solver(solver);
    return this.#scope((allocate) => {
      const out = allocate(56);
      this.#view().setUint32(out, 56, true);
      check(this.#exports.fitset_metrics(record.pointer, out));
      const view = this.#view();
      return {
        state: view.getUint32(out + 8, true),
        reason: view.getUint32(out + 12, true),
        work: view.getBigUint64(out + 16, true),
        decisions: view.getBigUint64(out + 24, true),
        failures: view.getBigUint64(out + 32, true),
        trailPeak: view.getBigUint64(out + 40, true),
        restarts: view.getUint32(out + 48, true),
      };
    });
  }

  /** Returns an owned copy; throws unless the solver has reached SOLVED. */
  values(solver) {
    const record = this.#solver(solver);
    const { variableCount } = this.#model(record.model);
    return this.#scope((allocate) => {
      const out = allocate(variableCount * 4);
      const required = allocate(8);
      check(
        this.#exports.fitset_read_values(
          record.pointer,
          0,
          BigInt(variableCount),
          out,
          BigInt(variableCount),
          required,
        ),
      );
      return new Uint32Array(
        this.#exports.memory.buffer,
        out,
        variableCount,
      ).slice();
    });
  }

  /** Copies allowed value IDs; null means domain initialization has not finished yet. */
  domain(solver, variable) {
    const record = this.#solver(solver);
    variable = u32(variable);
    return this.#scope((allocate) => {
      const required = allocate(8);
      const status = this.#exports.fitset_read_domain(
        record.pointer,
        variable,
        0,
        0n,
        required,
      );
      if (status === 6) return null;
      if (status !== 5) check(status);
      const words = Number(this.#view().getBigUint64(required, true));
      const output = allocate(words * 8);
      check(
        this.#exports.fitset_read_domain(
          record.pointer,
          variable,
          output,
          BigInt(words),
          required,
        ),
      );
      const view = this.#view();
      const values = [];
      for (let word = 0; word < words * 2; word++) {
        let bits = view.getUint32(output + word * 4, true);
        while (bits !== 0) {
          values.push(word * 32 + 31 - Math.clz32(bits & -bits));
          bits = (bits & (bits - 1)) >>> 0;
        }
      }
      return Uint32Array.from(values);
    });
  }

  /** Replaces runtime pins. Restriction/value capacities were reserved at creation. */
  reset(solver, restrictions = [], seed = 42n) {
    const record = this.#solver(solver);
    this.#scope((allocate, stageArray) => {
      const values = [];
      const entries = [];
      for (const restriction of restrictions) {
        entries.push(
          restriction.variable,
          values.length,
          restriction.values.length,
        );
        values.push(...restriction.values);
      }
      const [entryPointer, entryLength] = stageArray(entries);
      const [valuePointer, valueLength] = stageArray(values);
      check(
        this.#exports.fitset_reset(
          record.pointer,
          entryPointer,
          BigInt(entryLength / 3),
          valuePointer,
          BigInt(valueLength),
          u64(seed),
        ),
      );
    });
  }

  /** Continue a solved complete search; inspect metrics or call step afterward. */
  next(solver) {
    const { pointer } = this.#solver(solver);
    if (!this.#exports.fitset_next) check(3); // UNSUPPORTED_FEATURE on older Wasm builds.
    check(this.#exports.fitset_next(pointer));
  }

  cancel(solver) {
    check(this.#exports.fitset_cancel(this.#solver(solver).pointer));
  }

  disposeSolver(solver) {
    const record = this.#solver(solver);
    this.#exports.fitset_wasm_solver_destroy(record.pointer);
    this.#model(record.model).solvers.delete(solver);
    this.#solvers.delete(solver);
  }

  disposeModel(model) {
    const record = this.#model(model);
    if (record.solvers.size) throw new Error("Dispose dependent solvers first");
    this.#exports.fitset_model_destroy(record.pointer);
    this.#models.delete(model);
  }

  /** Disposes solvers before models. Repeated disposal is harmless. */
  dispose() {
    if (this.#closed) return;
    for (const solver of this.#solvers.keys()) this.disposeSolver(solver);
    for (const model of this.#models.keys()) this.disposeModel(model);
    this.#closed = true;
  }
}
