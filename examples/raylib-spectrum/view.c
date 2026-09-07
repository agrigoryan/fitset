#include "view.h"

#include <inttypes.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static const Color background = {12, 21, 31, 255};
static const Color panel = {19, 32, 45, 255};
static const Color ink = {231, 240, 236, 255};
static const Color muted = {150, 172, 182, 255};
static const Color line = {41, 63, 76, 255};
static const Color channels[] = {
    {94, 221, 186, 255}, {255, 190, 91, 255}, {128, 177, 255, 255}, {239, 147, 182, 255}};
static const Rectangle map = {30, 172, 780, 475};

static void label(const char *text, float x, float y, float size, Color color) {
    DrawTextEx(GetFontDefault(), text, (Vector2){x, y}, size, 1, color);
}

static bool hovered(const App *app, Rectangle bounds) {
    return CheckCollisionPointRec(app->mouse, bounds);
}

static bool clicked(const App *app, Rectangle bounds) {
    return hovered(app, bounds) && IsMouseButtonPressed(MOUSE_BUTTON_LEFT);
}

static Vector2 station_position(const Puzzle *puzzle, uint32_t station) {
    return (Vector2){map.x + puzzle->stations[station].x * map.width,
        map.y + puzzle->stations[station].y * map.height};
}

static int hit_station(const App *app) {
    for (uint32_t i = 0; i < app->puzzle.station_count; i++)
        if (CheckCollisionPointCircle(app->mouse, station_position(&app->puzzle, i), 24))
            return (int)i;
    return -1;
}

static void button(const App *app, Rectangle bounds, const char *text, bool active, bool enabled) {
    active = active && enabled;
    Color fill = active ? channels[0] : panel;
    if (enabled && hovered(app, bounds))
        fill = active ? (Color){135, 244, 207, 255} : (Color){34, 55, 68, 255};
    DrawRectangleRounded(bounds, 0.16f, 6, fill);
    DrawRectangleRoundedLinesEx(bounds, 0.16f, 6, 1, active ? channels[0] : line);
    float size = 18;
    Vector2 extent = MeasureTextEx(GetFontDefault(), text, size, 1);
    label(text,
        bounds.x + (bounds.width - extent.x) / 2,
        bounds.y + (bounds.height - size) / 2,
        size,
        !enabled ? muted
        : active ? background
                 : ink);
}

static void restart(App *app, bool rebuild) {
    app->running = false;
    app->history_count = 0;
    if (rebuild)
        puzzle_build(&app->puzzle, app->puzzle.preset, app->puzzle.channels);
    else
        puzzle_reset(&app->puzzle);
}

static void clear_pins(App *app) {
    for (uint32_t i = 0; i < app->puzzle.station_count; i++)
        app->puzzle.pins[i] = -1;
    restart(app, false);
}

static void choose_channel(App *app, int channel) {
    if (app->selected < 0)
        return;
    if (app->puzzle.pins[app->selected] == channel)
        channel = -1;
    puzzle_pin(&app->puzzle, (uint32_t)app->selected, channel);
    app->running = false;
    app->history_count = 0;
}

void view_update(App *app) {
    Puzzle *puzzle = &app->puzzle;
    int hit = hit_station(app);
    if (hit >= 0 && IsMouseButtonPressed(MOUSE_BUTTON_LEFT))
        app->selected = hit;
    if (hit >= 0 && IsMouseButtonPressed(MOUSE_BUTTON_RIGHT)) {
        app->selected = hit;
        choose_channel(app, -1);
    }
    if (IsKeyPressed(KEY_TAB))
        app->selected = (app->selected + 1) % (int)puzzle->station_count;
    for (uint32_t channel = 0; channel < puzzle->channels; channel++)
        if (IsKeyPressed(KEY_ONE + (int)channel) ||
            clicked(app, (Rectangle){840 + channel * 82.0f, 251, 70, 43}))
            choose_channel(app, (int)channel);
    if (IsKeyPressed(KEY_BACKSPACE) || IsKeyPressed(KEY_DELETE))
        choose_channel(app, -1);
    if (clicked(app, (Rectangle){840, 197, 330, 38}) || IsKeyPressed(KEY_N)) {
        puzzle_build(puzzle, (puzzle->preset + 1) % PRESET_COUNT, puzzle->channels);
        app->selected = -1;
        app->running = false;
        app->history_count = 0;
    }
    if (clicked(app, (Rectangle){840, 310, 159, 36})) {
        puzzle_build(puzzle, puzzle->preset, puzzle->channels == 4 ? 2 : puzzle->channels + 1);
        app->running = false;
        app->history_count = 0;
    }
    if (clicked(app, (Rectangle){1011, 310, 159, 36}) || IsKeyPressed(KEY_C))
        clear_pins(app);

    const uint32_t engines[] = {0, FITSET_CACHED_SUPPORTS, FITSET_AC4};
    uint32_t capabilities = fitset_capabilities();
    for (uint32_t i = 0; i < 3; i++) {
        bool enabled =
            i == 0 || (capabilities & (i == 1 ? FITSET_CAP_CACHED_SUPPORTS : FITSET_CAP_AC4));
        if (enabled && clicked(app, (Rectangle){840 + i * 113.0f, 405, 104, 36})) {
            puzzle->options.flags &= ~(uint32_t)(FITSET_CACHED_SUPPORTS | FITSET_AC4);
            puzzle->options.flags |= engines[i];
            restart(app, true);
        }
    }
    if (clicked(app, (Rectangle){840, 455, 159, 36})) {
        puzzle->options.flags ^= FITSET_DOM_WDEG;
        restart(app, true);
    }
    if (clicked(app, (Rectangle){1011, 455, 159, 36})) {
        puzzle->options.flags ^= FITSET_LAST_CONFLICT;
        restart(app, true);
    }
    if (clicked(app, (Rectangle){840, 508, 159, 36})) {
        puzzle->options.seed++;
        restart(app, false);
    }
    if (clicked(app, (Rectangle){1011, 508, 159, 36}))
        app->speed = (app->speed + 1) % 3;
    if (clicked(app, (Rectangle){1067, 566, 103, 46}) || IsKeyPressed(KEY_R))
        restart(app, false);
    bool ready = puzzle->solver && !puzzle->error[0] && puzzle->metrics.state == FITSET_RUNNING;
    if (ready && (clicked(app, (Rectangle){840, 566, 125, 46}) || IsKeyPressed(KEY_SPACE)))
        app->running = !app->running;
    if (ready && (clicked(app, (Rectangle){977, 566, 78, 46}) || IsKeyPressed(KEY_S))) {
        app->running = false;
        const uint64_t quanta[] = {32, 512, 8192};
        puzzle_step(puzzle, quanta[app->speed]);
        view_sample(app);
    }
    SetMouseCursor(hit >= 0 ? MOUSE_CURSOR_POINTING_HAND : MOUSE_CURSOR_DEFAULT);
}

void view_sample(App *app) {
    uint32_t candidates = 0;
    for (uint32_t i = 0; i < app->puzzle.station_count; i++)
        for (uint32_t c = 0; c < app->puzzle.channels; c++)
            candidates += (app->puzzle.domains[i] >> c) & 1u;
    if (app->history_count == HISTORY_SIZE) {
        memmove(app->history, app->history + 1, (HISTORY_SIZE - 1) * sizeof(float));
        app->history_count--;
    }
    app->history[app->history_count++] =
        (float)candidates / (float)(app->puzzle.station_count * app->puzzle.channels);
}

static void draw_map(const App *app) {
    const Puzzle *puzzle = &app->puzzle;
    DrawRectangleRec(map, panel);
    /* Procedural survey contours are scenery; only drawn links are constraints. */
    for (int band = 0; band < 17; band++) {
        Vector2 previous = {map.x, map.y + 12 + band * 27.0f};
        for (int x = 8; x <= (int)map.width; x += 8) {
            float y = map.y + 12 + band * 27.0f + 9 * sinf(x * 0.012f + band * 0.3f) +
                      6 * cosf(x * 0.027f + band);
            Vector2 point = {map.x + x, y};
            DrawLineEx(previous, point, 1, (Color){26, 44, 56, 255});
            previous = point;
        }
    }
    for (int x = 0; x <= (int)map.width; x += 30)
        for (int y = 0; y <= (int)map.height; y += 30)
            DrawPixel((int)map.x + x, (int)map.y + y, line);
    int hovered_station = hit_station(app);
    for (uint32_t i = 0; i < puzzle->link_count; i++) {
        uint32_t a = puzzle->links[i][0], b = puzzle->links[i][1];
        bool focus = (int)a == app->selected || (int)b == app->selected ||
                     (int)a == hovered_station || (int)b == hovered_station;
        bool conflict = puzzle->pins[a] >= 0 && puzzle->pins[a] == puzzle->pins[b];
        DrawLineEx(station_position(puzzle, a),
            station_position(puzzle, b),
            focus ? 3 : 2,
            conflict ? channels[3]
            : focus  ? (Color){140, 174, 186, 255}
                     : (Color){59, 88, 102, 255});
    }
    for (uint32_t i = 0; i < puzzle->station_count; i++) {
        Vector2 at = station_position(puzzle, i);
        uint64_t domain = puzzle->domains[i];
        bool singleton = puzzle->domains_ready && domain && !(domain & (domain - 1));
        uint32_t count = 0, value = 0;
        for (uint32_t c = 0; c < puzzle->channels; c++)
            if (domain & (1u << c)) {
                count++;
                value = c;
            }
        DrawCircleV(at, 26, background);
        if ((int)i == app->selected) {
            DrawCircleLinesV(at, 30, ink);
            if (app->running) {
                float wave = fmodf((float)GetTime() * 0.65f, 1);
                DrawCircleLinesV(at, 30 + wave * 35, Fade(channels[0], (1 - wave) * 0.6f));
            }
        }
        for (uint32_t c = 0; c < puzzle->channels; c++) {
            float start = -90 + (float)c * 360 / puzzle->channels;
            bool allowed = (domain & (1u << c)) != 0;
            DrawRing(at,
                18,
                23,
                start + 5,
                start + 360.0f / puzzle->channels - 5,
                16,
                allowed ? channels[c] : line);
        }
        DrawCircleV(at, 15, singleton ? channels[value] : panel);
        char text[12];
        snprintf(text, sizeof(text), "%u", singleton ? value + 1 : count);
        label(text, at.x - 5, at.y - 8, 18, singleton ? background : ink);
        snprintf(text, sizeof(text), "%02u", i + 1);
        label(text, at.x - 8, at.y + 29, 12, muted);
        if (puzzle->pins[i] >= 0) {
            DrawRectangle((int)at.x + 12, (int)at.y - 27, 14, 14, channels[puzzle->pins[i]]);
            label("P", at.x + 15, at.y - 26, 12, background);
        }
    }
    DrawRectangleLinesEx(map, 1, line);
    label("N", 778, 190, 14, muted);
    DrawLine(783, 213, 783, 240, muted);
    DrawTriangle((Vector2){783, 207}, (Vector2){778, 218}, (Vector2){788, 218}, muted);
}

static void draw_trace(const App *app) {
    label("POSSIBILITIES REMAINING", 30, 682, 16, muted);
    Rectangle trace = {30, 711, 485, 62};
    DrawRectangleRec(trace, panel);
    float intervals = app->history_count > 1 ? (float)(app->history_count - 1) : 1;
    for (uint32_t i = 1; i < app->history_count; i++) {
        Vector2 a = {trace.x + (i - 1) * trace.width / intervals,
            trace.y + (1 - app->history[i - 1]) * (trace.height - 8) + 4};
        Vector2 b = {trace.x + i * trace.width / intervals,
            trace.y + (1 - app->history[i]) * (trace.height - 8) + 4};
        DrawLineEx(a, b, 2, channels[0]);
    }
    label("Colored arcs: candidates", 547, 715, 16, muted);
    label("Filled center: assigned", 547, 738, 16, muted);
    label("P marker: pinned by you", 547, 761, 16, muted);
}

void view_draw(const App *app) {
    const Puzzle *puzzle = &app->puzzle;
    DrawRectangle(0, 0, VIEW_WIDTH, VIEW_HEIGHT, background);
    label("FITSET / NATIVE FIELD STUDY 07", 30, 24, 16, channels[0]);
    label("S P E C T R U M", 26, 55, 52, ink);
    label("One network. A few channels. No interference.", 30, 119, 19, muted);
    DrawLine(30, 154, 1170, 154, line);
    label("C17  /  RAYLIB  /  STATIC FITSET", 840, 28, 16, muted);
    label("CHANNEL ALLOCATION", 840, 66, 20, ink);
    label("Linked stations must disagree.", 840, 100, 17, muted);
    label("A small rule with global consequences.", 840, 124, 15, muted);
    draw_map(app);
    draw_trace(app);

    label("01 / ARRANGE THE NETWORK", 840, 172, 16, muted);
    char text[128];
    snprintf(text, sizeof(text), "%s   >", puzzle_name(puzzle->preset));
    button(app, (Rectangle){840, 197, 330, 38}, text, false, true);
    for (uint32_t c = 0; c < puzzle->channels; c++) {
        Rectangle bounds = {840 + c * 82.0f, 251, 70, 43};
        DrawRectangleRounded(bounds, 0.15f, 4, channels[c]);
        snprintf(text, sizeof(text), "%u", c + 1);
        label(text, bounds.x + 28, bounds.y + 11, 22, background);
        if (app->selected >= 0 && puzzle->pins[app->selected] == (int32_t)c)
            DrawRectangleRoundedLinesEx(
                (Rectangle){bounds.x - 3, bounds.y - 3, 76, 49}, 0.15f, 4, 2, ink);
    }
    snprintf(text, sizeof(text), "%u channels  +", puzzle->channels);
    button(app, (Rectangle){840, 310, 159, 36}, text, false, true);
    button(app, (Rectangle){1011, 310, 159, 36}, "Clear pins", false, true);
    if (app->selected < 0)
        label("Select a station, then pin a channel.", 840, 357, 15, muted);
    else {
        snprintf(text,
            sizeof(text),
            "Station %02d selected / keys 1-%u pin",
            app->selected + 1,
            puzzle->channels);
        label(text, 840, 357, 15, ink);
    }
    label("02 / CHOOSE THE SEARCH", 840, 383, 16, muted);
    uint32_t engine = puzzle->options.flags & (FITSET_CACHED_SUPPORTS | FITSET_AC4);
    button(app, (Rectangle){840, 405, 104, 36}, "AC-3", engine == 0, true);
    button(app,
        (Rectangle){953, 405, 104, 36},
        "Cached",
        engine == FITSET_CACHED_SUPPORTS,
        fitset_capabilities() & FITSET_CAP_CACHED_SUPPORTS);
    button(app,
        (Rectangle){1066, 405, 104, 36},
        "AC-4",
        engine == FITSET_AC4,
        fitset_capabilities() & FITSET_CAP_AC4);
    button(app,
        (Rectangle){840, 455, 159, 36},
        puzzle->options.flags & FITSET_DOM_WDEG ? "dom/wdeg" : "MRV",
        false,
        true);
    button(app,
        (Rectangle){1011, 455, 159, 36},
        "Last conflict",
        puzzle->options.flags & FITSET_LAST_CONFLICT,
        true);
    snprintf(text, sizeof(text), "Seed %" PRIu64 "  +", puzzle->options.seed);
    button(app, (Rectangle){840, 508, 159, 36}, text, false, true);
    const char *speeds[] = {"32 / frame", "512 / frame", "8192 / frame"};
    button(app, (Rectangle){1011, 508, 159, 36}, speeds[app->speed], false, true);
    bool ready = puzzle->solver && !puzzle->error[0] && puzzle->metrics.state == FITSET_RUNNING;
    button(app, (Rectangle){840, 566, 125, 46}, app->running ? "Pause" : "Run", true, ready);
    button(app, (Rectangle){977, 566, 78, 46}, "Step", false, ready);
    button(app, (Rectangle){1067, 566, 103, 46}, "Reset", false, true);
    bool bad = puzzle->error[0] || puzzle->metrics.state == FITSET_UNSAT;
    Color status_color = bad ? channels[3] : channels[0];
    DrawCircle(846, 638, 4, status_color);
    label(puzzle->metrics.work == 0 && !puzzle->error[0]             ? "READY TO TUNE"
          : puzzle->metrics.state == FITSET_RUNNING && !app->running ? "PAUSED"
                                                                     : puzzle_state(puzzle),
        861,
        629,
        20,
        status_color);
    if (bad)
        label(puzzle->error[0] ? "API error: see terminal." : "Try more channels or clear pins.",
            840,
            657,
            15,
            muted);
    snprintf(text, sizeof(text), "%u / %u", puzzle_assigned(puzzle), puzzle->station_count);
    label(text, 840, 686, 28, ink);
    label("ASSIGNED", 840, 720, 13, muted);
    snprintf(text, sizeof(text), "%" PRIu64, puzzle->metrics.decisions);
    label(text, 1005, 686, 28, ink);
    label("DECISIONS", 1005, 720, 13, muted);
    snprintf(text,
        sizeof(text),
        "WORK %" PRIu64 "    FAILURES %" PRIu64,
        puzzle->metrics.work,
        puzzle->metrics.failures);
    label(text, 840, 751, 15, muted);
    DrawLine(30, 791, 1170, 791, line);
    label("SPACE run/pause   S step   R reset   N network   C clear   TAB select   BACKSPACE unpin",
        30,
        801,
        13,
        muted);
}
