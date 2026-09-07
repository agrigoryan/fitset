# Strata

A real three-dimensional authored WFC model, rendered with dependency-free Canvas
2D isometric graphics. No WebGL library, npm install or external assets.

From the repository root:

```sh
scripts/zig build serve-examples --release=safe -Dprofile=wfc-count
```

Open <http://localhost:8080/examples/wfc-voxels/>.

Each of the 10 × 10 × 7 voxels is a CSP variable with three possible values: air,
body and surface cap. This is not a two-dimensional height field disguised as a
3D solver. Explicit binary rules on all three axes enforce the volume:

- Above body: another body or a cap.
- Above a cap: air. Above air: air.
- Sideways: body and air cannot touch; all other pairs are allowed.

Root restrictions fix the lowest layer to body, highest layer to air, boundary
caps to layer 1, and a central cap to layer 4. Consequently every column has one
cap and adjacent heights differ by at most one. Rendering skips air; wireframes
show the highest still-possible cap within the visible slice. The orange marker
identifies the fixed central surface.

Run/pause schedules bounded 2,000-work-unit steps on animation frames; Step
executes one quantum. Reset repeats the selected seed. Changing seed, propagation,
variable ordering or last-conflict creates a fresh solver and releases the old
one. Layer slicing and quarter-turn rotation affect only the view. Reduced-motion
preferences start the example paused.

Every displayed material comes from copied live solver domains. A singleton is
provisional until the state is solved. Metrics and terminal statuses reflect the
real solver. The page disposes its engine when leaving; `window.exampleState`
exposes status, assigned count, total and error for browser qualification.

`model.mjs` contains the authoring rules and pins; `app.mjs` owns the engine and
isometric renderer.
