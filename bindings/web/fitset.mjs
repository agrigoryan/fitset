/** Fitset's browser/Node wrapper. Handles belong to exactly one instance. */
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
const u32 = (n) => {
  if (!Number.isInteger(n) || n < 0 || n > 0xffffffff)
    throw new RangeError("Expected uint32");
  return n;
};
const u64 = (n) => {
  if (typeof n === "number" && !Number.isSafeInteger(n))
    throw new RangeError("Use BigInt for large integers");
  const v = BigInt(n);
  if (v < 0n || v > 0xffffffffffffffffn)
    throw new RangeError("Expected uint64");
  return v;
};
const check = (code) => {
  if (code) throw Object.assign(new Error(`Fitset status ${code}`), { code });
};
export class Fitset {
  #e;
  #models = new Map();
  #solvers = new Map();
  #closed = false;
  static async create(source = new URL("./fitset.wasm", import.meta.url)) {
    const bytes =
      source instanceof ArrayBuffer || ArrayBuffer.isView(source)
        ? source
        : await (async () => {
            const r = await fetch(source);
            if (!r.ok) throw new Error(`Wasm HTTP ${r.status}`);
            return r.arrayBuffer();
          })();
    const { instance } = await WebAssembly.instantiate(bytes, {});
    return new Fitset(instance.exports);
  }
  constructor(exports) {
    // A trap invalidates the whole instance; never call its allocator during unwind.
    this.#e = Object.fromEntries(
      Object.entries(exports).map(([name, value]) => [
        name,
        typeof value === "function"
          ? (...args) => {
              if (this.#closed) throw new Error("Fitset disposed or trapped");
              try {
                return value(...args);
              } catch (error) {
                if (error instanceof WebAssembly.RuntimeError) {
                  this.#closed = true;
                  this.#models.clear();
                  this.#solvers.clear();
                }
                throw error;
              }
            }
          : value,
      ]),
    );
    if (
      exports.fitset_abi_version() !== 1 ||
      exports.fitset_wasm_options_size() !== 64 ||
      exports.fitset_wasm_metrics_size() !== 56
    )
      throw new Error("Incompatible Fitset ABI");
  }
  get capabilities() {
    return this.#e.fitset_capabilities();
  }
  #view() {
    return new DataView(this.#e.memory.buffer);
  }
  #scope(fn) {
    if (this.#closed) throw new Error("Fitset disposed");
    const owned = [];
    const alloc = (bytes) => {
      u32(bytes);
      if (!bytes) return 0;
      const p = this.#e.fitset_wasm_alloc(bytes) >>> 0;
      if (!p)
        throw Object.assign(new Error("Wasm heap exhausted"), { code: 2 });
      owned.push([p, bytes]);
      return p;
    };
    const array = (values) => {
      const copy = Array.from(values, u32);
      const p = alloc(copy.length * 4);
      const v = this.#view();
      copy.forEach((x, i) => v.setUint32(p + i * 4, x, true));
      return [p, copy.length];
    };
    try {
      return fn(alloc, array);
    } finally {
      if (!this.#closed)
        for (const [p, n] of owned.reverse()) this.#e.fitset_wasm_free(p, n);
    }
  }
  #model(handle) {
    const m = this.#models.get(handle);
    if (!m) throw new Error("Disposed or foreign model");
    return m;
  }
  #solver(handle) {
    const s = this.#solvers.get(handle);
    if (!s) throw new Error("Disposed or foreign solver");
    return s;
  }
  /** domains are explicit arrays; universes contain {size,weights?}. */
  compile({
    universes,
    variables,
    relations = [],
    binaries = [],
    counts = [],
  }) {
    return this.#scope((alloc, array) => {
      const out = alloc(4);
      check(this.#e.fitset_wasm_builder_create(out));
      const b = this.#view().getUint32(out, true);
      try {
        for (const u of universes) {
          const w = u.weights ? array(u.weights) : [0, 0];
          if (u.weights && w[1] !== u.size)
            throw new RangeError("Weight length");
          check(this.#e.fitset_add_universe(b, u32(u.size), w[0], out));
        }
        for (const v of variables) {
          const [p, n] = v.values === undefined ? [0, 0] : array(v.values);
          check(
            this.#e.fitset_add_variable(
              b,
              u32(v.universe),
              p,
              BigInt(n),
              v.values === undefined ? 1 : 0,
              out,
            ),
          );
        }
        for (const r of relations) {
          for (const pair of r.pairs)
            if (pair.length !== 2) throw new RangeError("Pair length");
          const [p, n] = array(r.pairs.flat());
          check(
            this.#e.fitset_add_relation(
              b,
              u32(r.x),
              u32(r.y),
              p,
              BigInt(n / 2),
              out,
            ),
          );
        }
        for (const bnd of binaries)
          check(
            this.#e.fitset_add_binary(
              b,
              u32(bnd.x),
              u32(bnd.y),
              u32(bnd.relation),
            ),
          );
        for (const c of counts) {
          const [sp, sn] = array(c.scope),
            [mp, mn] = array(c.members);
          check(
            this.#e.fitset_add_count(
              b,
              u32(c.universe),
              sp,
              BigInt(sn),
              mp,
              BigInt(mn),
              u32(c.lo),
              u32(c.hi),
            ),
          );
        }
        check(this.#e.fitset_compile(b, out));
        return this.#ownModel(
          this.#view().getUint32(out, true),
          variables.length,
        );
      } finally {
        if (!this.#closed) this.#e.fitset_builder_destroy(b);
      }
    });
  }
  #ownModel(ptr, n) {
    const handle = Object.freeze({ kind: "model" });
    this.#models.set(handle, { ptr, n, solvers: new Set() });
    return handle;
  }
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
    return this.#scope((alloc, array) => {
      const packed = variants.flatMap((v) => {
        const sockets = v.sockets ?? [0, 0, 0, 0, 0, 0];
        if (sockets.length !== 6) throw new RangeError("Six sockets required");
        return [v.tile, v.rotation ?? 0, v.weight ?? 1, ...sockets];
      });
      const [vp] = array(packed),
        [gp] = array([width, height, depth, dimensions, periodic]);
      const [rp] = array(rules.flatMap((r) => [r.axis, r.from, r.to]));
      const out = alloc(4);
      if (quotas.length) {
        const qp = alloc(quotas.length * 40);
        quotas.forEach((q, i) => {
          const [sp, sn] = array(q.scope),
            [mp, mn] = array(q.members),
            v = this.#view(),
            p = qp + i * 40;
          v.setUint32(p, sp, true);
          v.setBigUint64(p + 8, BigInt(sn), true);
          v.setUint32(p + 16, mp, true);
          v.setBigUint64(p + 24, BigInt(mn), true);
          v.setUint32(p + 32, u32(q.lo), true);
          v.setUint32(p + 36, u32(q.hi), true);
        });
        check(
          this.#e.fitset_wasm_wfc_quotas(
            vp,
            variants.length,
            gp,
            rp,
            rules.length,
            sockets ? 1 : 0,
            qp,
            quotas.length,
            out,
          ),
        );
      } else
        check(
          this.#e.fitset_wasm_wfc_compile(
            vp,
            variants.length,
            gp,
            rp,
            rules.length,
            sockets ? 1 : 0,
            out,
          ),
        );
      return this.#ownModel(
        this.#view().getUint32(out, true),
        width * height * depth,
      );
    });
  }
  modelBytes(model) {
    const m = this.#model(model);
    return this.#scope((alloc) => {
      const p = alloc(8);
      check(this.#e.fitset_model_bytes(m.ptr, p));
      return this.#view().getBigUint64(p, true);
    });
  }
  createSolver(model, options = {}) {
    const m = this.#model(model);
    return this.#scope((alloc) => {
      const p = alloc(64),
        out = alloc(4);
      this.#e.fitset_options_default(p);
      const v = this.#view();
      for (const [key, offset] of Object.entries({
        mode: 8,
        flags: 12,
        trailCapacity: 40,
        frameCapacity: 44,
        restarts: 48,
        restrictionCapacity: 52,
        valueCapacity: 56,
      }))
        if (options[key] !== undefined)
          v.setUint32(p + offset, u32(options[key]), true);
      for (const [key, offset] of Object.entries({
        seed: 16,
        workLimit: 24,
        decisionLimit: 32,
      }))
        if (options[key] !== undefined)
          v.setBigUint64(p + offset, u64(options[key]), true);
      check(this.#e.fitset_wasm_solver_create(m.ptr, p, out));
      const handle = Object.freeze({ kind: "solver" });
      this.#solvers.set(handle, {
        ptr: this.#view().getUint32(out, true),
        model,
      });
      m.solvers.add(handle);
      return handle;
    });
  }
  step(solver, quantum = 257) {
    const s = this.#solver(solver);
    return this.#scope((alloc) => {
      const used = alloc(8);
      check(this.#e.fitset_step(s.ptr, u64(quantum), used));
      return {
        ...this.metrics(solver),
        consumed: this.#view().getBigUint64(used, true),
      };
    });
  }
  metrics(solver) {
    const s = this.#solver(solver);
    return this.#scope((alloc) => {
      const p = alloc(56);
      this.#view().setUint32(p, 56, true);
      check(this.#e.fitset_metrics(s.ptr, p));
      const v = this.#view();
      return {
        state: v.getUint32(p + 8, true),
        reason: v.getUint32(p + 12, true),
        work: v.getBigUint64(p + 16, true),
        decisions: v.getBigUint64(p + 24, true),
        failures: v.getBigUint64(p + 32, true),
        trailPeak: v.getBigUint64(p + 40, true),
        restarts: v.getUint32(p + 48, true),
      };
    });
  }
  values(solver) {
    const s = this.#solver(solver),
      m = this.#model(s.model);
    return this.#scope((alloc) => {
      const p = alloc(m.n * 4),
        required = alloc(8);
      check(
        this.#e.fitset_read_values(
          s.ptr,
          0,
          BigInt(m.n),
          p,
          BigInt(m.n),
          required,
        ),
      );
      return new Uint32Array(this.#e.memory.buffer, p, m.n).slice();
    });
  }
  reset(solver, restrictions = [], seed = 42n) {
    const s = this.#solver(solver);
    this.#scope((alloc, array) => {
      const flat = [],
        entries = [];
      for (const r of restrictions) {
        entries.push(r.variable, flat.length, r.values.length);
        flat.push(...r.values);
      }
      const [ep, en] = array(entries),
        [vp, vn] = array(flat);
      check(
        this.#e.fitset_reset(
          s.ptr,
          ep,
          BigInt(en / 3),
          vp,
          BigInt(vn),
          u64(seed),
        ),
      );
    });
  }
  cancel(solver) {
    check(this.#e.fitset_cancel(this.#solver(solver).ptr));
  }
  disposeSolver(solver) {
    const s = this.#solver(solver);
    this.#e.fitset_wasm_solver_destroy(s.ptr);
    this.#model(s.model).solvers.delete(solver);
    this.#solvers.delete(solver);
  }
  disposeModel(model) {
    const m = this.#model(model);
    if (m.solvers.size) throw new Error("Dispose dependent solvers first");
    this.#e.fitset_model_destroy(m.ptr);
    this.#models.delete(model);
  }
  dispose() {
    if (this.#closed) return;
    for (const s of this.#solvers.keys()) this.disposeSolver(s);
    for (const m of this.#models.keys()) this.disposeModel(m);
    this.#closed = true;
  }
}
