<script>
    import { onMount } from "svelte";
    import { Fitset, State } from "../../../bindings/web/fitset.mjs";
    import {
        cluesFor,
        peers,
        presets,
        startingDomains,
        sudokuModel,
    } from "./model.js";

    let presetKey = $state("classic");
    let size = $state(9);
    let clues = $state(cluesFor(presets.classic));
    let domains = $state(
        startingDomains(presets.classic.size, cluesFor(presets.classic)),
    );
    let selected = $state(0);
    let propagation = $state("cached");
    let variableOrder = $state("mrv");
    let lastConflict = $state(true);
    let quantum = $state(1000);
    let status = $state("Loading engine");
    let running = $state(false);
    let ready = $state(false);
    let error = $state("");
    let metrics = $state({
        work: 0n,
        decisions: 0n,
        failures: 0n,
        trailPeak: 0n,
    });
    let constraintCount = $state(810);
    let engine;
    let model;
    let solver;
    let frame;
    let disposed = false;

    const assigned = $derived(
        domains.filter((domain) => domain.length === 1).length,
    );
    const remaining = $derived(
        domains.reduce((total, domain) => total + domain.length, 0),
    );
    const box = $derived(Math.sqrt(size));
    const terminal = $derived(
        [
            "Solved",
            "No solution",
            "Limit reached",
            "Workspace exhausted",
            "Engine error",
        ].includes(status),
    );

    onMount(() => {
        Object.defineProperty(window, "exampleState", {
            configurable: true,
            get: () => ({ status, assigned, total: size * size, error }),
        });

        Fitset.create(new URL("./fitset.wasm", document.baseURI))
            .then((instance) => {
                if (disposed) {
                    instance.dispose();
                    return;
                }
                engine = instance;
                ready = true;
                reset();
            })
            .catch(fail);

        return () => {
            disposed = true;
            cancelAnimationFrame(frame);
            engine?.dispose();
            delete window.exampleState;
        };
    });

    function pause() {
        running = false;
        cancelAnimationFrame(frame);
        if (status === "Running") status = "Paused";
    }

    function fail(cause) {
        pause();
        error = cause instanceof Error ? cause.message : String(cause);
        status = "Engine error";
    }

    function reset() {
        pause();
        if (!engine) return;
        try {
            if (solver) engine.disposeSolver(solver);
            solver = undefined;
            if (model) engine.disposeModel(model);
            model = undefined;
            const input = sudokuModel(size, clues);
            constraintCount = input.binaries.length;
            model = engine.compile(input);
            solver = engine.createSolver(model, {
                propagation,
                variableOrder,
                lastConflict,
                mode: 1,
                seed: 42,
                workLimit: 100_000_000,
            });
            domains = startingDomains(size, clues);
            metrics = engine.metrics(solver);
            status = "Ready";
            error = "";
        } catch (cause) {
            fail(cause);
        }
    }

    function choosePreset(event) {
        presetKey = event.currentTarget.value;
        const preset = presets[presetKey];
        size = preset.size;
        clues = cluesFor(preset);
        selected = 0;
        reset();
    }

    function setClue(value) {
        if (!ready) return;
        clues = clues.map((clue, index) => (index === selected ? value : clue));
        reset();
    }

    function cellKey(event, index) {
        selected = index;
        if (/^[1-9]$/.test(event.key) && Number(event.key) <= size) {
            event.preventDefault();
            setClue(Number(event.key));
        } else if (["Backspace", "Delete", "0"].includes(event.key)) {
            event.preventDefault();
            setClue(0);
        } else {
            const offset = {
                ArrowUp: -size,
                ArrowDown: size,
                ArrowLeft: -1,
                ArrowRight: 1,
            }[event.key];
            if (offset !== undefined) {
                event.preventDefault();
                selected = Math.max(
                    0,
                    Math.min(size * size - 1, index + offset),
                );
                document.getElementById(`cell-${selected}`)?.focus();
            }
        }
    }

    function step() {
        if (!solver || terminal) return;
        try {
            const result = engine.step(solver, Number(quantum));
            metrics = result;
            // Before initialization finishes, retain the original clue domains.
            domains = domains.map((domain, index) => {
                const current = engine.domain(solver, index);
                return current === null ? domain : [...current];
            });
            const names = {
                [State.RUNNING]: running ? "Running" : "Paused",
                [State.SOLVED]: "Solved",
                [State.UNSAT]: "No solution",
                [State.LIMIT_REACHED]: "Limit reached",
                [State.RESOURCE_LIMIT]: "Workspace exhausted",
                [State.INTERNAL_ERROR]: "Engine error",
                [State.CANCELLED]: "Cancelled",
            };
            status = names[result.state] ?? "Stopped";
            if (result.state !== State.RUNNING) pause();
        } catch (cause) {
            fail(cause);
        }
    }

    function tick() {
        if (!running) return;
        step();
        if (running) frame = requestAnimationFrame(tick);
    }

    function run() {
        if (!ready || terminal) return;
        running = true;
        status = "Running";
        frame = requestAnimationFrame(tick);
    }
</script>

<svelte:head>
    <meta
        name="description"
        content="Watch a generic constraint solver solve Sudoku, one domain at a time. A Svelte and Fitset WebAssembly example."
    />
</svelte:head>

<div class="page">
    <header class="masthead">
        <a href="/examples/" class="brand">fitset <span>/ field notes</span></a>
        <span class="edition">No. 04 — Constraint studies</span>
        <span class="tech">Svelte + WebAssembly</span>
    </header>

    <main>
        <section class="intro">
            <p class="eyebrow">
                A puzzle is a conversation between possibilities.
            </p>
            <h1>Sudoku <em>notes.</em></h1>
            <p class="lede">
                One number per cell. No repeats. Watch small constraints work
                together until only an answer remains.
            </p>
        </section>

        <div class="workspace">
            <section class="board-panel" aria-label="Sudoku puzzle">
                <div class="board-heading">
                    <span class="small-label">The working page</span>
                    <span
                        class:solved={status === "Solved"}
                        class:impossible={status === "No solution"}
                        class="status"
                        aria-live="polite"
                    >
                        <i></i>{status}
                    </span>
                </div>

                <div class="board" style={`--size: ${size}; --box: ${box}`}>
                    {#each domains as domain, index}
                        <button
                            id={`cell-${index}`}
                            class="cell"
                            class:given={clues[index] !== 0}
                            class:selected={selected === index}
                            class:peer={selected !== index &&
                                peers(size, selected, index)}
                            class:empty={domain.length === 0}
                            class:box-right={((index % size) + 1) % box === 0 &&
                                index % size !== size - 1}
                            class:box-bottom={(Math.floor(index / size) + 1) %
                                box ===
                                0 && Math.floor(index / size) !== size - 1}
                            aria-label={`Row ${Math.floor(index / size) + 1}, column ${(index % size) + 1}: ${clues[index] ? `clue ${clues[index]}` : domain.length === 1 ? `value ${domain[0] + 1}` : `${domain.length} candidates`}`}
                            aria-pressed={selected === index}
                            onclick={() => (selected = index)}
                            onkeydown={(event) => cellKey(event, index)}
                        >
                            {#if domain.length === 1}
                                <span class="digit">{domain[0] + 1}</span>
                            {:else if domain.length === 0}
                                <span class="empty-mark">×</span>
                            {:else}
                                <span class="pencil" aria-hidden="true">
                                    {#each Array.from({ length: size }, (_, value) => value) as value}
                                        <span
                                            class:removed={!domain.includes(
                                                value,
                                            )}>{value + 1}</span
                                        >
                                    {/each}
                                </span>
                            {/if}
                        </button>
                    {/each}
                </div>

                <div class="board-footer">
                    <span><i class="legend-dot clue-dot"></i> Your clues</span>
                    <span
                        ><i class="legend-dot result-dot"></i> Solver values</span
                    >
                    <span class="coordinates"
                        >r{Math.floor(selected / size) + 1} · c{(selected %
                            size) +
                            1}</span
                    >
                </div>
                <div class="clue-editor">
                    <span class="small-label">Edit selected cell</span>
                    <div class="number-pad">
                        {#each Array.from({ length: size }, (_, value) => value + 1) as value}
                            <button
                                disabled={!ready}
                                aria-label={`Set clue ${value}`}
                                class:active={clues[selected] === value}
                                onclick={() => setClue(value)}>{value}</button
                            >
                        {/each}
                        <button
                            disabled={!ready}
                            class="erase"
                            onclick={() => setClue(0)}>Erase</button
                        >
                    </div>
                    <p>
                        Click a cell, then type a number. Editing restarts the
                        solver.
                    </p>
                </div>
            </section>

            <aside class="notebook" aria-label="Solver controls">
                <div class="section-number">01 / Choose a page</div>
                <label for="preset">Puzzle</label>
                <select
                    id="preset"
                    value={presetKey}
                    onchange={choosePreset}
                    disabled={!ready}
                >
                    {#each Object.entries(presets) as [key, preset]}
                        <option value={key}>{preset.label}</option>
                    {/each}
                </select>
                <p class="annotation">{presets[presetKey].note}</p>

                <div class="section-number">02 / Set the approach</div>
                <div class="settings-row">
                    <div>
                        <label for="propagation">Propagation</label>
                        <select
                            id="propagation"
                            value={propagation}
                            onchange={(event) => {
                                propagation = event.currentTarget.value;
                                reset();
                            }}
                            disabled={!ready}
                        >
                            <option value="ac3">AC-3</option>
                            <option value="cached">Cached AC-3</option>
                            <option value="ac4">AC-4</option>
                        </select>
                    </div>
                    <div>
                        <label for="order">Variable choice</label>
                        <select
                            id="order"
                            value={variableOrder}
                            onchange={(event) => {
                                variableOrder = event.currentTarget.value;
                                reset();
                            }}
                            disabled={!ready}
                        >
                            <option value="mrv">MRV</option>
                            <option value="dom/wdeg">dom/wdeg</option>
                        </select>
                    </div>
                </div>
                <label class="checkbox"
                    ><input
                        type="checkbox"
                        checked={lastConflict}
                        onchange={(event) => {
                            lastConflict = event.currentTarget.checked;
                            reset();
                        }}
                        disabled={!ready}
                    /> Revisit the last conflict first</label
                >
                <label for="speed" class="range-label"
                    >Work per frame <span
                        >{Number(quantum).toLocaleString()}</span
                    ></label
                >
                <input
                    id="speed"
                    type="range"
                    min="100"
                    max="10000"
                    step="100"
                    bind:value={quantum}
                />
                <p class="small-note">
                    Lower values reveal propagation in slow motion. Algorithm
                    changes restart the page.
                </p>

                <div class="actions">
                    {#if running}
                        <button class="primary" onclick={pause}
                            >Pause <span>Ⅱ</span></button
                        >
                    {:else}
                        <button
                            class="primary"
                            onclick={run}
                            disabled={!ready || terminal}
                            >Run solver <span>↗</span></button
                        >
                    {/if}
                    <button
                        onclick={step}
                        disabled={!ready || running || terminal}>Step</button
                    >
                    <button onclick={reset} disabled={!ready}>Reset</button>
                </div>

                <div class="section-number">03 / Read the margins</div>
                <div class="progress-caption">
                    <strong>{assigned}<span> / {size * size}</span></strong
                    ><span>single-value cells</span>
                </div>
                <div class="progress-track">
                    <div
                        style={`width: ${(assigned / (size * size)) * 100}%`}
                    ></div>
                </div>
                <dl class="metrics">
                    <div>
                        <dt>Work units</dt>
                        <dd>{metrics.work.toLocaleString()}</dd>
                    </div>
                    <div>
                        <dt>Decisions</dt>
                        <dd>{metrics.decisions.toLocaleString()}</dd>
                    </div>
                    <div>
                        <dt>Failed branches</dt>
                        <dd>{metrics.failures.toLocaleString()}</dd>
                    </div>
                    <div>
                        <dt>Candidates left</dt>
                        <dd>{remaining}</dd>
                    </div>
                </dl>
                {#if status === "No solution"}
                    <p class="result-note">
                        These clues cannot coexist. An empty domain means every
                        possibility has been ruled out.
                    </p>
                {:else if status === "Solved"}
                    <p class="result-note success">
                        Every row, column and box agrees. Try the sparse puzzle
                        to see the search work harder.
                    </p>
                {:else if status === "Limit reached" || status === "Workspace exhausted"}
                    <p class="result-note">
                        This run reached its configured resource budget. Reset
                        or choose another approach.
                    </p>
                {/if}
                {#if error}<p class="error" role="alert">{error}</p>{/if}
            </aside>
        </div>

        <section class="explainer" aria-label="How the model works">
            <div>
                <span class="section-number">Under the pencil marks</span>
                <h2>Nothing Sudoku-specific<br />inside the solver.</h2>
            </div>
            <p>
                <strong>{size * size} variables.</strong> Each cell starts with
                a domain of 1–{size}. Clues shrink that domain to one value.
                <strong>{constraintCount} binary constraints</strong> say that two
                cells sharing a row, column or box must differ. The little numbers
                show the engine’s actual remaining domains.
            </p>
            <p>
                Propagation removes impossible values. Search picks a cell when
                propagation needs help; backtracking restores possibilities when
                a choice fails. A single step spends a fixed amount of work,
                keeping the page responsive.
            </p>
        </section>
    </main>

    <footer>
        <span>FITSET / SMALL SOLVER, OPEN POSSIBILITIES</span><a
            href="/examples/">More experiments ↗</a
        >
    </footer>
</div>
