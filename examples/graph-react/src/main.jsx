import React, { useCallback, useEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { Fitset, State } from "../../../bindings/web/fitset.mjs";
import { graphs, modelInput } from "./graphs.mjs";
import "./style.css";

const colors = [
    { name: "Cobalt", hex: "#315bc3", ink: "#fff" },
    { name: "Vermilion", hex: "#c3452b", ink: "#fff" },
    { name: "Saffron", hex: "#e7bb45", ink: "#26312e" },
    { name: "Juniper", hex: "#397666", ink: "#fff" },
];
const stateNames = Object.fromEntries(
    Object.entries(State).map(([name, value]) => [value, name.toLowerCase()]),
);
const emptyMetrics = { work: 0n, decisions: 0n, failures: 0n, trailPeak: 0n };

function App() {
    const engine = useRef(null);
    const session = useRef(null);
    const [ready, setReady] = useState(false);
    const [graphId, setGraphId] = useState("petersen");
    const [colorCount, setColorCount] = useState(3);
    const [propagation, setPropagation] = useState("ac3");
    const [order, setOrder] = useState("mrv");
    const [lastConflict, setLastConflict] = useState(false);
    const [quantum, setQuantum] = useState(32);
    const [paint, setPaint] = useState(0);
    const [pins, setPins] = useState({});
    const [revision, setRevision] = useState(0);
    const [running, setRunning] = useState(false);
    const [error, setError] = useState("");
    const [snapshot, setSnapshot] = useState({
        status: "loading",
        domains: [],
        metrics: emptyMetrics,
    });
    const graph = graphs[graphId];

    useEffect(() => {
        let active = true;
        Fitset.create(new URL("./fitset.wasm", document.baseURI))
            .then((instance) => {
                if (!active) return instance.dispose();
                engine.current = instance;
                setReady(true);
            })
            .catch((failure) =>
                setError(`Could not load the solver: ${failure.message}`),
            );
        return () => {
            active = false;
            engine.current?.dispose();
            engine.current = null;
        };
    }, []);

    const readSnapshot = useCallback(
        (solver, metrics) => {
            const domains = graph.nodes.map((_, variable) => {
                const domain = engine.current.domain(solver, variable);
                return domain === null ? null : Array.from(domain);
            });
            setSnapshot({
                status: stateNames[metrics.state],
                domains,
                metrics,
            });
        },
        [graph],
    );

    useEffect(() => {
        if (!ready) return;
        setRunning(false);
        setError("");
        const instance = engine.current;
        let model;
        let solver;
        try {
            model = instance.compile(modelInput(graph, colorCount));
            solver = instance.createSolver(model, {
                mode: 1,
                propagation,
                variableOrder: order,
                lastConflict,
                seed: 42,
                restrictionCapacity: graph.nodes.length,
                valueCapacity: graph.nodes.length,
            });
            instance.reset(
                solver,
                Object.entries(pins).map(([variable, value]) => ({
                    variable: Number(variable),
                    values: [value],
                })),
                42,
            );
            session.current = { model, solver };
            readSnapshot(solver, instance.metrics(solver));
        } catch (failure) {
            setError(failure.message);
        }
        return () => {
            session.current = null;
            if (engine.current !== instance) return;
            if (solver) instance.disposeSolver(solver);
            if (model) instance.disposeModel(model);
        };
    }, [
        ready,
        graph,
        colorCount,
        propagation,
        order,
        lastConflict,
        pins,
        revision,
        readSnapshot,
    ]);

    const advance = useCallback(() => {
        if (!session.current) return;
        try {
            const metrics = engine.current.step(
                session.current.solver,
                quantum,
            );
            readSnapshot(session.current.solver, metrics);
            if (metrics.state !== State.RUNNING) setRunning(false);
        } catch (failure) {
            setRunning(false);
            setError(failure.message);
        }
    }, [quantum, readSnapshot]);

    useEffect(() => {
        if (!running) return;
        // Work is genuine solver work. A short visual cadence leaves time to inspect domains.
        const timer = window.setInterval(advance, 55);
        return () => window.clearInterval(timer);
    }, [running, advance]);

    const assigned = snapshot.domains.filter(
        (domain) => domain?.length === 1,
    ).length;
    const terminal = !["running", "loading"].includes(snapshot.status);
    const status = error
        ? "error"
        : snapshot.status === "running"
          ? running
              ? "running"
              : snapshot.metrics.work === 0n
                ? "ready"
                : "paused"
          : snapshot.status;
    const qaState = useRef(null);
    qaState.current = { status, assigned, total: graph.nodes.length, error };
    useEffect(() => {
        Object.defineProperty(window, "exampleState", {
            configurable: true,
            get: () => qaState.current,
        });
        return () => {
            delete window.exampleState;
        };
    }, []);

    function pin(variable) {
        setPins((previous) => {
            const next = { ...previous };
            if (next[variable] === paint) delete next[variable];
            else next[variable] = paint;
            return next;
        });
    }

    function changeGraph(event) {
        setGraphId(event.target.value);
        setPins({});
    }

    function changeColors(event) {
        const count = Number(event.target.value);
        setColorCount(count);
        setPaint((current) => Math.min(current, count - 1));
        setPins({});
    }

    let explanation =
        "Connected nodes must have different colors. Each small dot is a value still in that node’s domain.";
    if (snapshot.domains.every((domain) => domain === null))
        explanation =
            "Run or step to initialize the domains. Then each small dot shows a remaining color; connected nodes must differ.";
    if (snapshot.status === "solved")
        explanation =
            "Every edge is satisfied. One complete coloring, found by the generic CSP solver.";
    if (snapshot.status === "unsat")
        explanation =
            colorCount < graph.minimum
                ? `${graph.title} needs at least ${graph.minimum} colors. With ${colorCount}, every possible assignment leads to a contradiction.`
                : "These pins leave no valid coloring. Adjacent nodes cannot share a color; unpin a node or change its color to try again.";
    if (snapshot.status === "resource_limit")
        explanation =
            "The reserved solver workspace was exhausted. Reset or choose a smaller graph.";

    return (
        <div className="app-shell">
            <header className="masthead">
                <a href="/examples/" className="back-link">
                    ↖ Fitset / examples
                </a>
                <span className="edition">
                    FIELD STUDY 03 · REACT + SVG + WASM
                </span>
            </header>
            <section className="intro">
                <div>
                    <p className="eyebrow">A study in constraints</p>
                    <h1>
                        Chromatic<span>.</span>
                    </h1>
                </div>
                <p className="intro-copy">
                    A few colors.
                    <br />A web of possibilities.
                    <br />
                    <em>No two neighbors alike.</em>
                </p>
            </section>
            <main className="workbench">
                <aside className="controls" aria-label="Solver controls">
                    <div className="section-label">
                        <span>01</span> Compose
                    </div>
                    <label>
                        Graph
                        <select value={graphId} onChange={changeGraph}>
                            {Object.entries(graphs).map(([id, item]) => (
                                <option key={id} value={id}>
                                    {item.title}
                                </option>
                            ))}
                        </select>
                    </label>
                    <label>
                        Available colors
                        <select value={colorCount} onChange={changeColors}>
                            {[2, 3, 4].map((count) => (
                                <option key={count} value={count}>
                                    {count} colors
                                </option>
                            ))}
                        </select>
                    </label>
                    <div
                        className="palette"
                        role="group"
                        aria-label="Pin color"
                    >
                        {colors.slice(0, colorCount).map((color, index) => (
                            <button
                                key={color.name}
                                className={`swatch ${paint === index ? "selected" : ""}`}
                                style={{
                                    "--swatch": color.hex,
                                    color: color.ink,
                                }}
                                aria-label={`Pin ${color.name}`}
                                aria-pressed={paint === index}
                                onClick={() => setPaint(index)}
                            >
                                {paint === index ? "✓" : index + 1}
                            </button>
                        ))}
                    </div>
                    <p className="helper">
                        Pick a color, then tap a node to pin it. Tap again to
                        release.
                    </p>
                    <div className="section-label">
                        <span>02</span> Search
                    </div>
                    <label>
                        Propagation
                        <select
                            value={propagation}
                            onChange={(event) =>
                                setPropagation(event.target.value)
                            }
                        >
                            <option value="ac3">AC-3 · bitsets</option>
                            <option value="cached">
                                AC-3 · cached supports
                            </option>
                            <option value="ac4">AC-4 · support counters</option>
                        </select>
                    </label>
                    <label>
                        Variable order
                        <select
                            value={order}
                            onChange={(event) => setOrder(event.target.value)}
                        >
                            <option value="mrv">MRV · smallest domain</option>
                            <option value="dom/wdeg">
                                dom/wdeg · conflict weights
                            </option>
                        </select>
                    </label>
                    <label className="check-label">
                        <input
                            type="checkbox"
                            checked={lastConflict}
                            onChange={(event) =>
                                setLastConflict(event.target.checked)
                            }
                        />{" "}
                        Last-conflict preference
                    </label>
                    <label className="range-label">
                        Work per step <output>{quantum}</output>
                        <input
                            type="range"
                            aria-label="Work per step"
                            min="1"
                            max="256"
                            value={quantum}
                            onChange={(event) =>
                                setQuantum(Number(event.target.value))
                            }
                        />
                    </label>
                    <div className="actions">
                        <button
                            className="primary"
                            disabled={!ready || terminal || !!error}
                            onClick={() => setRunning(!running)}
                        >
                            {running ? "Ⅱ Pause" : "▶ Run solver"}
                        </button>
                        <button
                            disabled={!ready || running || terminal || !!error}
                            onClick={advance}
                        >
                            Step →
                        </button>
                        <button
                            disabled={!ready}
                            onClick={() => setRevision(revision + 1)}
                        >
                            Reset
                        </button>
                        <button
                            disabled={!Object.keys(pins).length}
                            onClick={() => setPins({})}
                        >
                            Clear pins
                        </button>
                    </div>
                    <p className="helper">
                        Changes restart the same seeded search. Reset keeps
                        pins. Coloring uses complete search, including
                        backtracking.
                    </p>
                </aside>
                <section
                    className="graph-panel"
                    aria-label="Graph visualization"
                >
                    <div className="graph-heading">
                        <div>
                            <h2>{graph.title}</h2>
                            <p>{graph.subtitle}</p>
                        </div>
                        <span
                            className={`status status-${status}`}
                            role="status"
                        >
                            {status.replaceAll("_", " ")}
                        </span>
                        <button
                            className="mobile-run"
                            aria-label={
                                running ? "Pause animation" : "Run animation"
                            }
                            disabled={!ready || terminal || !!error}
                            onClick={() => setRunning(!running)}
                        >
                            {running ? "Ⅱ Pause" : "▶ Run"}
                        </button>
                    </div>
                    <svg
                        className="graph"
                        viewBox="0 0 680 530"
                        aria-label={`${graph.title}: click or focus a node to pin a color`}
                    >
                        <defs>
                            <pattern
                                id="dots"
                                width="22"
                                height="22"
                                patternUnits="userSpaceOnUse"
                            >
                                <circle
                                    cx="1"
                                    cy="1"
                                    r="0.8"
                                    fill="#9caa9f"
                                    opacity="0.33"
                                />
                            </pattern>
                        </defs>
                        <rect width="680" height="530" fill="url(#dots)" />
                        {graph.edges.map(([left, right]) => {
                            const leftDomain = snapshot.domains[left];
                            const rightDomain = snapshot.domains[right];
                            const complete =
                                leftDomain?.length === 1 &&
                                rightDomain?.length === 1;
                            const conflict =
                                complete && leftDomain[0] === rightDomain[0];
                            return (
                                <line
                                    key={`${left}-${right}`}
                                    x1={graph.nodes[left].x}
                                    y1={graph.nodes[left].y}
                                    x2={graph.nodes[right].x}
                                    y2={graph.nodes[right].y}
                                    className={`edge ${complete ? "decided" : ""} ${conflict ? "conflict" : ""}`}
                                />
                            );
                        })}
                        {graph.nodes.map((item, index) => {
                            const domain = snapshot.domains[index];
                            const value =
                                domain?.length === 1 ? domain[0] : null;
                            const fixed = pins[index] !== undefined;
                            const description =
                                domain === null || domain === undefined
                                    ? "domain unavailable"
                                    : domain.length === 0
                                      ? "empty domain"
                                      : domain
                                            .map((entry) => colors[entry].name)
                                            .join(", ");
                            return (
                                <g
                                    key={item.label}
                                    transform={`translate(${item.x} ${item.y})`}
                                    role="button"
                                    tabIndex="0"
                                    className="node"
                                    aria-label={`Node ${item.label}: ${description}${fixed ? ", pinned" : ""}`}
                                    aria-pressed={fixed}
                                    onClick={() => pin(index)}
                                    onKeyDown={(event) => {
                                        if (
                                            event.key === "Enter" ||
                                            event.key === " "
                                        ) {
                                            event.preventDefault();
                                            pin(index);
                                        }
                                    }}
                                >
                                    <title>
                                        {item.label}: {description}
                                        {fixed ? " (pinned)" : ""}
                                    </title>
                                    <circle
                                        className="node-hit"
                                        r="36"
                                        fill="transparent"
                                    />
                                    <circle className="focus-ring" r="36" />
                                    {fixed && (
                                        <circle className="pin-ring" r="32" />
                                    )}
                                    <circle
                                        className="node-face"
                                        r="26"
                                        fill={
                                            value === null
                                                ? "#fbf8f0"
                                                : colors[value].hex
                                        }
                                    />
                                    <text
                                        y={value === null ? -3 : 5}
                                        fill={
                                            value === null
                                                ? "#243b3b"
                                                : colors[value].ink
                                        }
                                    >
                                        {item.label}
                                    </text>
                                    {value === null &&
                                        domain?.map((entry, position) => (
                                            <circle
                                                key={entry}
                                                cx={
                                                    (position -
                                                        (domain.length - 1) /
                                                            2) *
                                                    10
                                                }
                                                cy="12"
                                                r="3.3"
                                                fill={colors[entry].hex}
                                            />
                                        ))}
                                    {domain?.length === 0 && (
                                        <text className="empty-mark" y="16">
                                            ∅
                                        </text>
                                    )}
                                    {fixed && (
                                        <path
                                            d="M19 -27 l8 8 m-8 0 l8 -8"
                                            className="pin-mark"
                                        />
                                    )}
                                </g>
                            );
                        })}
                    </svg>
                    <div
                        className={`explanation ${snapshot.status === "unsat" || error ? "contradiction" : ""}`}
                        aria-live="polite"
                    >
                        <span className="explanation-mark">
                            {snapshot.status === "unsat" || error ? "!" : "↳"}
                        </span>
                        <p>{error || explanation}</p>
                    </div>
                    <div
                        className="metrics"
                        role="group"
                        aria-label="Solver metrics"
                    >
                        <div>
                            <strong>
                                {assigned}
                                <small> / {graph.nodes.length}</small>
                            </strong>
                            <span>singletons</span>
                        </div>
                        <div>
                            <strong>
                                {snapshot.metrics.work.toLocaleString()}
                            </strong>
                            <span>work units</span>
                        </div>
                        <div>
                            <strong>
                                {snapshot.metrics.decisions.toString()}
                            </strong>
                            <span>decisions</span>
                        </div>
                        <div>
                            <strong>
                                {snapshot.metrics.failures.toString()}
                            </strong>
                            <span>failures</span>
                        </div>
                    </div>
                </section>
            </main>
            <footer>
                <span>
                    <b>{graph.nodes.length}</b> variables ·{" "}
                    <b>{graph.edges.length}</b> binary constraints ·{" "}
                    <b>{colorCount}</b> values per initial domain
                </span>
                <span>Real domains. Real search. Fitset / Zig → Wasm.</span>
            </footer>
        </div>
    );
}

createRoot(document.getElementById("root")).render(<App />);
