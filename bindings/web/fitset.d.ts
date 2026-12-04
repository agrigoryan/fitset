export interface Model {
  readonly kind: "model";
}

export interface Solver {
  readonly kind: "solver";
}

export interface Options {
  /** Propagation only, complete search, or greedy generation. */
  mode?: 0 | 1 | 2;
  flags?: number;
  variableOrder?: "mrv" | "dom/wdeg";
  lastConflict?: boolean;
  propagation?: "ac3" | "cached" | "ac4";
  /** Reserves a hint map; supplying hints also enables it. */
  valueHints?: boolean;
  hints?: { variable: number; value: number }[];
  seed?: number | bigint;
  workLimit?: number | bigint;
  decisionLimit?: number | bigint;
  trailCapacity?: number;
  frameCapacity?: number;
  restarts?: number;
  restrictionCapacity?: number;
  valueCapacity?: number;
}

export interface Metrics {
  state: number;
  reason: number;
  work: bigint;
  decisions: bigint;
  failures: bigint;
  trailPeak: bigint;
  restarts: number;
}

export interface ModelInput {
  universes: { size: number; weights?: number[] }[];
  variables: { universe: number; values?: number[] }[];
  relations?: { x: number; y: number; pairs: [number, number][] }[];
  binaries?: { x: number; y: number; relation: number }[];
  counts?: {
    universe: number;
    scope: number[];
    members: number[];
    lo: number;
    hi: number;
  }[];
}

export interface WfcInput {
  variants: {
    tile: number;
    rotation?: number;
    weight?: number;
    sockets?: number[];
  }[];
  width: number;
  height: number;
  depth?: number;
  dimensions?: 2 | 3;
  periodic?: number;
  quotas?: { scope: number[]; members: number[]; lo: number; hi: number }[];
  rules: { axis: number; from: number; to: number }[];
  sockets?: boolean;
}

export const State: Readonly<
  Record<
    | "RUNNING"
    | "STABLE"
    | "SOLVED"
    | "UNSAT"
    | "ATTEMPT_FAILED"
    | "LIMIT_REACHED"
    | "RESOURCE_LIMIT"
    | "CANCELLED"
    | "INTERNAL_ERROR",
    number
  >
>;

/** Handles belong to this instance; dispose solvers before their model. */
export class Fitset {
  static create(
    source?: URL | string | ArrayBuffer | ArrayBufferView,
  ): Promise<Fitset>;
  constructor(exports: WebAssembly.Exports);

  readonly capabilities: number;

  compile(input: ModelInput): Model;

  compileWfc(input: WfcInput): Model;

  modelBytes(model: Model): bigint;

  createSolver(model: Model, options?: Options): Solver;

  /** Work units are deterministic primitives, not a wall-clock duration. */
  step(
    solver: Solver,
    quantum?: number | bigint,
  ): Metrics & { consumed: bigint };

  metrics(solver: Solver): Metrics;

  /** Replaces advisory values; requires hint storage reserved at creation. */
  setHints(solver: Solver, hints: { variable: number; value: number }[]): void;

  /** Copies the completed assignment; requires SOLVED. */
  values(solver: Solver): Uint32Array;

  /** Copies allowed values; null until initialization completes. Running domains are provisional. */
  domain(solver: Solver, variable: number): Uint32Array | null;

  /** Replaces all runtime pins; capacities are fixed at solver creation. */
  reset(
    solver: Solver,
    restrictions?: { variable: number; values: number[] }[],
    seed?: number | bigint,
  ): void;

  /** Continue a solved complete search. Copy values before calling; limits are cumulative. */
  next(solver: Solver): void;
  cancel(solver: Solver): void;

  disposeSolver(solver: Solver): void;

  disposeModel(model: Model): void;

  dispose(): void;
}
