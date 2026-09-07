# Mobile/web constraint puzzle opportunities

Research snapshot: September 7, 2026. Market and mechanics research used two independent
subagents, followed by source checks and comparison against Fitset's current API.
Research only; no game implementation. Assume a small independent project, portrait
phones and browsers, with short solo sessions and optional daily sharing.

Recommendation: prototype **Tidepool Almanac** first. **Borrowed Light** offers a more
ambitious spatial mechanic. **Pocket Ordinances** is the most useful WFC experiment,
but needs an early test of player agency. Names are working labels, not checked names.
These are proposed recombinations, not verified first-ever inventions.

## 1. Demand and competition

| Family | Examples and core appeal | Evidence of demand |
| --- | --- | --- |
| Number deduction | Sudoku; Killer Sudoku adds arithmetic cages; other variants add ordering and geometry | Sudoku.com **100M+**, Killer Sudoku **10M+**, Logic Wiz **1M+** lifetime Android downloads. [Sudoku](https://play.google.com/store/apps/details?hl=en&id=com.easybrain.sudoku.android), [Killer](https://play.google.com/store/apps/details?hl=en&id=com.easybrain.killer.sudoku.free), [Logic Wiz](https://play.google.com/store/apps/details?hl=en_CA&id=com.uvmlab.usudoku). |
| Picture deduction | Nonograms: infer filled runs from row/column clues; completion reveals an image | Nonogram.com **50M+** lifetime Android downloads. [Store listing](https://play.google.com/store/apps/details?hl=en&id=com.easybrain.nonogram). |
| Region placement | Queens and Star Battle: quotas across overlapping row, column and region scopes, plus separation rules | brennerd Star Battle **100K+** Android downloads. Queens-specific active audience not verified. [Star Battle](https://play.google.com/store/apps/details?hl=en&id=com.brennerd.grid_puzzle.star_battle), [Queens](https://www.linkedin.com/showcase/queens-game). |
| Paths and networks | Flow Free connects matching endpoints; Infinity Loop rotates connection tiles | Flow Free **100M+**, Infinity Loop **50M+** lifetime Android downloads. [Flow](https://play.google.com/store/apps/details?hl=en&id=com.bigduckgames.flow), [Loop](https://play.google.com/store/apps/details?id=com.balysv.loop). |
| Daily visual puzzles | LinkedIn's Queens, Tango, Zip, Mini Sudoku and Patches | LinkedIn reported **millions of daily players** and **86% returning next day**, March 18, 2026, for Games collectively. [Company announcement](https://news.linkedin.com/2026/LinkedIn-Announces-Patches-A-New-Thinking-Oriented-Game-Inspired-by-Zip/LinkedIn-Announces-Patches-A-New-Thinking-Oriented-Game-Inspired-by-Zip). |
| Tactile constraint placement | Pips: arrange a domino inventory to cover a board and satisfy regional conditions | NYT launched Pips August 18, 2025. This is product investment evidence; no verified Pips-specific audience number found. [NYT release, syndicated](https://ebs.publicnow.com/view/C69018E076CF867C1FBF85569BF2D736F993EEDB). |
| Creative landscape puzzles | Dorfromantik: tile placement, landscape groups, quests and scoring | Steam displayed **15,746 English reviews, 96% positive** when checked. Reviews are engagement evidence, not sales estimates. [Publisher listing](https://store.steampowered.com/app/1455840/Dorfromantik/). |
| Physical spatial board games | Cascadia: draft terrain and wildlife; spatial animal patterns and habitat corridors score | Won the **2022 Spiel des Jahres**. Recognition supports studying the design; it is not an audience count. [Creator page](https://www.flatout.games/cascadia). |

Store brackets are cumulative Android downloads, not monthly active users, revenue or
cross-platform totals. LinkedIn's return rate is a statement about its existing daily
audience, not a new-install D1 retention benchmark. Its built-in distribution matters.
NYT's reported **11.2 billion plays in 2025** cover its whole portfolio, including word
games; they do not establish a market size for a new visual logic game.
[AP, January 21, 2026](https://apnews.com/article/4ab76097d6155a022f089d03e94807c3).

Interpretation: demand extends well beyond numbers. However, cloning a familiar rule
set competes against substantial catalogs and distribution. A small project needs a
recognizable mechanic, a pleasant interaction, and consistently good boards. Neither
a solver nor unlimited procedural content is sufficient differentiation.

## 2. Mechanics worth borrowing

These games have constraint-like rules. This report does not assert that their
developers used a generic CSP library internally.

| Design ingredient | References | Useful lesson; important boundary |
| --- | --- | --- |
| Intersecting local and global clues | Sudoku, Star Battle, nonograms | A choice should affect several visible clues. Increasing board size alone is a weak source of variety. |
| Shading, regions and loops | [Nurikabe](https://www.nikoli.co.jp/en/puzzles/nurikabe/), [Slitherlink](https://www.nikoli.co.jp/en/puzzles/slitherlink/) | Global connectivity creates strong deductions; ordinary neighboring-tile compatibility does not guarantee it. |
| Light and visibility | [Akari](https://www.nikoli.co.jp/en/puzzles/akari/) | One placement affects distant cells in an understandable way; ray relationships need an explicit model. |
| Familiar pieces with new obligations | [Pips](https://ebs.publicnow.com/view/C69018E076CF867C1FBF85569BF2D736F993EEDB) | Physical-looking pieces can explain the interaction before the player understands all the logic. |
| A completed board becomes a place | [Dorfromantik](https://store.steampowered.com/app/1455840/Dorfromantik/), [Cascadia](https://www.flatout.games/cascadia) | Landscape and wildlife give decisions meaning and a visible reward. These are scoring/placement precedents, not necessarily single-answer deduction puzzles. |
| Automatic visual completion | [Townscaper](https://www.townscapergame.com/) | Simple input can produce rich scenery. Its official description presents it as a toy without goals; a puzzle needs additional stakes. |
| Geography as a manipulable object | [Carto](https://www.humblegames.com/games/carto/) | Moving map pieces changes the world. Reachability and progression are extra systems beyond edge matching. |
| Route consequences | [Railbound](https://afterburn.games/press/sheet.php?p=railbound), [Mini Metro](https://old.dinopoloclub.com/minimetro/) | Routes become more meaningful when something travels through them. Timing, capacities and order introduce substantial simulation work. |
| Small mechanical surprises | [20 Small Mazes](https://store.steampowered.com/app/2570630/20_Small_Mazes/) | A compact authored collection can have an identity without an endless content system. |

Before choosing a rule set, compare it against [Nikoli's catalog](https://www.nikoli.co.jp/en/puzzles/)
and [Simon Tatham's collection](https://www.chiark.greenend.org.uk/~sgtatham/puzzles/doc/indexpage.html).
Many apparently new combinations of loops, areas, counts and non-touching objects
already have established names.

Two especially relevant competitors:

- [Is This Seat Taken?](https://store.steampowered.com/app/3035120/Is_This_Seat_Taken/)
  already turns character preferences into seating puzzles. A train full of quirky
  people who dislike particular neighbors would be a close variation.
- [Twilight Grids](https://twilightgrids.com/) already advertises linked Day/Night
  boards with different rule families and cross-board clues. Its existence is prior
  design evidence; its uniqueness and deduction guarantees are unverified publisher
  claims, and no audience figure was established.

## 3. Six game concepts

### A. Tidepool Almanac — recommended first prototype

**Pitch:** reconstruct a little coastline that satisfies observations at both low
and high tide. One landscape produces both views.

Start with a 5×5 or 6×6 board and three terrain heights: permanent water, tidal flat,
and permanent land. Tap to assign a terrain; use a tide slider to see it flood and
recede. Survey markers give counts in clearly outlined areas. Fixed animal markers
can add local habitat clues after the basic rule is understood.

**Signature deduction:** the same survey area contains two water cells at low tide
and five at high tide. Therefore exactly three cells are tidal flats. Overlapping
survey areas and a few fixed rocks let the player locate them.

The important distinction from two independent boards: the transformation is
physical and deterministic. Players reason about a shared cause, terrain height,
rather than merely copying marks between screens. This still has close neighbors:
Twilight Grids, nonograms, habitat placement and island puzzles.

**Aesthetic:** illustrated naturalist notebook; cut-paper rocks, cream annotation
cards, sea-glass water, small animated creatures. Height also has a shape/contour
indicator; color alone never carries a rule. Finish by adding the completed bay to
an almanac with a short flood/recede animation.

**Fitset:** excellent fit today. Each cell has one height variable. A high-tide water
count includes both permanent-water and tidal-flat values; a low-tide count includes
only permanent water. Fixed-marker neighborhood clues are ordinary count scopes.
Optional forbidden neighboring heights are binary relations. No connectivity rule
is required in the first version. Conditional animal behavior needs additional
modeling if animals become movable, so keep their positions fixed initially.

**Main risk:** two views can hide useful information. Show low/high clue pairs
together; use the slider for explanation and reward rather than making players
memorize the other view. Target a 3–8 minute board, to be validated in playtests.

### B. Borrowed Light — strongest visual/spatial alternative

**Pitch:** arrange a shared courtyard so each window or plant receives its required
morning light and evening shade.

Place a small inventory of short buildings, tall buildings, trees or screens. Fixed
sun directions cast discrete shadows. One building may shelter a fern while stealing
light from a neighbor's window. The solution must satisfy all visible requests at
both times of day.

**Signature deduction:** a fern needs evening shade, but the window behind it needs
sun. The tall screen cannot stand in that ray; a shorter object must occupy a nearer
position. The exact rules must be defined on discrete cells before art is added.

**Aesthetic:** warm architectural models, paper roofs, terracotta, long readable
shadows; a sun dial provides the main animation. Architectural/lighting meaning
supports the rules rather than merely decorating symbols.

**Nearest neighbors:** Akari's lighting logic; [Shadowmatic](https://www.triadastudiogames.com/shadowmatic)
for projected-shadow puzzles; Townscaper for visual construction. The proposed
distinction is shared discrete architecture satisfying competing requests under
multiple sun directions. Originality beyond that recombination is not established.

**Fitset:** medium modeling effort. Enumerate finite height/orientation options;
precompute relevant blocker positions and encode visibility with auxiliary variables
or game-specific constraints. WFC adjacency alone is insufficient. No continuous
physics simulation is necessary, but shadow rules and touch selection need testing.

**Main risk:** beautiful shadows may be hard to reason about on a phone. Start with
two sun directions and two heights. Reject the concept if players cannot predict a
shadow before placing an object.

### C. Pocket Ordinances — the WFC experiment

**Pitch:** shape a tiny settlement by placing a few explicit rule cards, while the
world fills in around those rules.

Give the player fixed survey goals and a limited inventory of landmark/rule cards:
a garden wants two neighboring homes; a kiln cannot touch a garden; a shrine reserves
an open area. Players choose where the cards apply. A constrained tile solver builds
a valid town from those placements. Completion means satisfying the survey goals
within the available cards, not merely producing any attractive town.

**Signature interaction:** moving one landmark changes which areas can contain
homes, revealing that another goal is now impossible. The player learns to compose
rules and plan their spatial overlap.

**Aesthetic:** a folding paper town with physical stamp cards and visible constraint
outlines. The final town can be shared as an image; different valid towns are allowed.

**Nearest neighbors:** Townscaper's automatic construction, Dorfromantik's objectives,
and WFC completion of partial layouts. The proposed hook is that the player's main
pieces are spatial rules, not every terrain tile. The [original WFC project](https://github.com/mxgmn/WaveFunctionCollapse)
demonstrates constrained completion; this does not by itself prove a fun game loop.

**Fitset:** local compatibility, pins and quotas fit well. Model rule-card placement
at the game layer, then compile/reset a small world model. Current Fitset can rerun
with pins and advisory value preferences; it does not offer guaranteed minimal-change
repair. Freeze player commitments and preview regenerated scenery before accepting it.

**Main risk:** the solver does the interesting work. Test player agency before any
progression system. Also avoid rewarding repeated random rerolls: requirements must
constrain the generated board explicitly. This is a many-solution planning game,
not a single-answer daily deduction puzzle.

### D. Relay Garden — compact abstract daily

**Pitch:** choose one beacon location per garden district and draw a single loop
through every beacon. A few districts constrain entrances or bends.

Beacon placement and routing constrain each other. A lantern circuit makes the
completed loop visually satisfying; an abstract transit-map treatment works too.
Nearest neighbors include Queens, Zip, Yajilin, Masyu, Slitherlink and Country Road.
This family is crowded: audit exact rules before calling the combination distinctive.

**Fitset:** count scopes and local line-piece compatibility fit directly, but a single
global loop requires connectivity machinery or an auxiliary encoding. Local degree
two can leave multiple disconnected cycles. Relative implementation effort: medium.
Best if the priority is a clean two-minute daily gesture, rather than a rich world.

### E. Quiet Hours — character-driven constraint puzzle

**Pitch:** assign homes in one apartment building so the residents' weekly schedules
can coexist. The same placement must work during several visible time snapshots.

A baker sleeps early, a musician rehearses at night, and a shift worker sleeps during
the day. Fixed floor-to-floor sound neighborhoods create conflicts that change by
time. Keep schedules fixed initially so placement is the only player variable.

**Aesthetic:** a warm illustrated building cross-section with character routines and
small visual jokes. Nearest competitor: Is This Seat Taken? Scheduling and vertical
sound transmission distinguish the proposal, but novelty confidence is lower here.

**Fitset:** low modeling effort for fixed schedules and hard preferences: compile
pair compatibility and occupancy counts. Flexible schedules, shared-room bookings
and soft satisfaction scores increase scope. Main risks: too much text on mobile,
localization cost, and feeling like a seating-game variation.

### F. Folded Ferry Map — larger board-game direction

**Pitch:** rotate and rearrange island map tiles so cargo can reach its destinations
within specified ferry crossings. Geography is the route editor.

Shoreline matching competes with delivery requirements: a visually valid island
arrangement may isolate a dock or force a longer trip. Art can resemble a folding
tourist map with tiny animated ferries. Nearest neighbors: Carto, Railbound and
landscape tile-laying games.

**Fitset:** tile placement and edge matching are straightforward; reachability and
crossing counts require a graph layer or auxiliary encoding. Shipment order and
moving boats add time/state modeling. Highest scope of the shortlist. Avoid as the
first prototype unless route planning is the central personal interest.

## 4. What changes the game, and what changes its presentation?

| Existing logic | Theme/aesthetic change | Mechanical change worth testing |
| --- | --- | --- |
| Nonogram or region counts | Naturalist notebook, aquarium, archaeological map | One physical board has two derived observation states; deductions compare them. |
| Akari or visibility puzzles | Courtyard, greenhouse, stained-glass workshop | Multiple sun directions and finite-height objects create competing light needs. |
| Placement compatibility | Apartments, theater rehearsal, space-station bunks | A fixed assignment must satisfy several overlapping schedules. |
| Tile matching and quotas | Paper town, embroidery, reef restoration | Player places constraints; generation fills the rest, under fixed goals and a budget. |
| Loop/region puzzles | Lantern festival, postal route, garden irrigation | Jointly choose required visit locations and the route, with very few clue types. |

A strong presentation can justify a familiar mechanic. These extra rules are design
hypotheses, not mandatory complexity. Remove a proposed twist if it adds explanation
without adding satisfying deductions.

## 5. Where CSP and WFC belong

For Tidepool, Borrowed Light and Quiet Hours, CSP primarily verifies boards, finds
alternatives and supports puzzle construction. WFC can decorate or propose local
arrangements, but it is not necessary for their fundamental deduction loop.

For Pocket Ordinances, generation is visible gameplay. The simple tiled WFC model
propagates allowed neighbor combinations; broader goals must be represented separately.
Matching edges alone does not ensure a connected river, a unique solution, human
solvability, or a good difficulty curve. See [the original algorithm description](https://raw.githubusercontent.com/mxgmn/WaveFunctionCollapse/master/README.md).

Against [Fitset's current API](../API.md), the main product work is:

1. **Puzzle construction:** generate a complete candidate, choose/remove clues,
   check the resulting puzzle, then curate the boards that play well. Start with
   authored boards; procedural output does not have to ship immediately.
2. **Uniqueness:** current solve returns one solution, not a solution count. A game
   helper can seek an alternative by separately excluding each solved cell value
   and rerunning complete search. Any alternative disproves uniqueness; every such
   run must prove UNSAT to establish it. A budget/resource limit is inconclusive.
   Count only player-visible states when auxiliary variables or equivalent tile
   rotations exist.
3. **Explainable hints:** add game-specific deduction rules and explanation text.
   Fitset's existing value hints are solver search preferences, not player-facing
   explanations. A unique board can still require unpleasant trial and error.
4. **Difficulty:** classify the human deductions required, then validate with players.
   Solver milliseconds, backtracks and clue counts are not reliable stand-alone
   measures of human difficulty.
5. **Additional rules:** connectivity, general visibility, arithmetic sums and
   scheduling may need auxiliary encodings or new game logic. Current count quotas
   are not a generic arithmetic or connectivity API.

No new general solver algorithm is necessary to explore Tidepool's minimal rules.
The generation and explanation layer is likely more important than further kernel
optimization at these board sizes; this is an engineering judgment, not a benchmark.

## 6. Recommended validation plan

Build paper or disposable UI prototypes of **Tidepool** and **Borrowed Light** before
choosing a production game. Separately test **Pocket Ordinances** if visible generation
is the attraction. Keep the first comparison small:

- Three teaching boards and roughly ten authored challenge boards per candidate.
- One screen, large tap targets, undo, notes, and no forced timer or lives.
- Watch 8–12 people spanning regular logic-puzzle players and casual mobile players.
  This is exploratory research, not statistically reliable market validation.
- Observe whether they can explain a deduction, predict an action's effect, recover
  from a mistake, and voluntarily choose another board. Record touch errors and
  time spent switching views as well as completion time.
- Compare an abstract presentation with the themed one. Check whether the theme
  makes the rules easier to understand and the finished board more rewarding.
- Test a free browser sampler and later a daily seed with an optional archive or
  paid chapter packs. These are business hypotheses; no conversion rate or revenue
  forecast is established by this research.

An almanac of completed scenes is a plausible progression reward. Start with optional
asynchronous result sharing, not live chat or multiplayer infrastructure. Puzzmo's
February 2025 redesign described stronger interest in leaderboards, news and profiles
than its chat/cooperative Typeshift experiment; that is one developer's experience,
not a universal rule. [Developer post](https://blog.puzzmo.com/posts/2025/02/06/redesign/).

The first decision should be whether players enjoy making the deductions. Generation,
daily scheduling and polished scenery should follow evidence that the core board works.
