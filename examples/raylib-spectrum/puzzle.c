#include "puzzle.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Store malloc's address before the aligned block; works with the C17 allocator
 * on Windows too, without platform-specific aligned-free conventions. */
static void *allocate(void *context, uint64_t bytes, uint32_t alignment) {
    (void)context;
    size_t align = alignment < sizeof(void *) ? sizeof(void *) : alignment;
    if (bytes > SIZE_MAX - align - sizeof(void *))
        return NULL;
    void *base = malloc((size_t)bytes + align + sizeof(void *));
    if (!base)
        return NULL;
    uintptr_t address = ((uintptr_t)base + sizeof(void *) + align - 1) & ~(uintptr_t)(align - 1);
    ((void **)address)[-1] = base;
    return (void *)address;
}

static void release(void *context, void *pointer, uint64_t bytes, uint32_t alignment) {
    (void)context;
    (void)bytes;
    (void)alignment;
    if (pointer)
        free(((void **)pointer)[-1]);
}

static bool checked(Puzzle *puzzle, uint32_t result, const char *operation) {
    if (result == FITSET_OK)
        return true;
    snprintf(puzzle->error, sizeof(puzzle->error), "%s failed (Fitset code %u)", operation, result);
    return false;
}

void puzzle_destroy(Puzzle *puzzle) {
    fitset_solver_destroy(puzzle->solver);
    puzzle->solver = NULL;
    release(NULL, puzzle->workspace, 0, 0);
    puzzle->workspace = NULL;
    fitset_model_destroy(puzzle->model);
    puzzle->model = NULL;
}

void puzzle_init(Puzzle *puzzle) {
    memset(puzzle, 0, sizeof(*puzzle));
    fitset_options_default(&puzzle->options);
    puzzle->options.flags = FITSET_RANDOM_TIES | FITSET_LAST_CONFLICT;
    if (fitset_capabilities() & FITSET_CAP_CACHED_SUPPORTS)
        puzzle->options.flags |= FITSET_CACHED_SUPPORTS;
    puzzle->options.frame_capacity = STATION_LIMIT + 1;
    puzzle->options.trail_capacity = 8192;
    puzzle->options.restriction_capacity = STATION_LIMIT;
    puzzle->options.value_capacity = STATION_LIMIT;
    puzzle->options.work_limit = 10000000;
    for (uint32_t i = 0; i < STATION_LIMIT; i++)
        puzzle->pins[i] = -1;
}

static void link_stations(Puzzle *puzzle, uint32_t from, uint32_t to) {
    puzzle->links[puzzle->link_count][0] = from;
    puzzle->links[puzzle->link_count++][1] = to;
}

static void layout(Puzzle *puzzle) {
    puzzle->station_count = puzzle->link_count = 0;
    if (puzzle->preset == 0) {
        for (uint32_t row = 0; row < 5; row++) {
            for (uint32_t col = 0; col < 7; col++) {
                uint32_t id = row * 7 + col;
                puzzle->stations[id] =
                    (Station){0.1f + (col + 0.5f * (row % 2)) * 0.12f, 0.15f + row * 0.175f};
                if (col)
                    link_stations(puzzle, id - 1, id);
                if (row) {
                    link_stations(puzzle, id - 7, id);
                    if (row % 2 && col < 6)
                        link_stations(puzzle, id - 6, id);
                    if (row % 2 == 0 && col)
                        link_stations(puzzle, id - 8, id);
                }
            }
        }
        puzzle->station_count = 35;
    } else if (puzzle->preset == 1) {
        for (uint32_t group = 0; group < 4; group++) {
            float x = 0.29f + (group % 2) * 0.43f;
            float y = 0.28f + (group / 2) * 0.45f;
            uint32_t base = group * 4;
            puzzle->stations[base] = (Station){x, y - 0.12f};
            puzzle->stations[base + 1] = (Station){x - 0.13f, y + 0.09f};
            puzzle->stations[base + 2] = (Station){x + 0.13f, y + 0.09f};
            puzzle->stations[base + 3] = (Station){x, y + 0.015f};
            for (uint32_t a = 0; a < 4; a++)
                for (uint32_t b = a + 1; b < 4; b++)
                    link_stations(puzzle, base + a, base + b);
            if (group)
                link_stations(puzzle, base - 2, base + 1);
        }
        puzzle->station_count = 16;
    } else {
        puzzle->station_count = 17;
        for (uint32_t i = 0; i < 17; i++) {
            float angle = (float)i * 6.2831853f / 17.0f - 1.5707963f;
            puzzle->stations[i] = (Station){0.5f + 0.36f * cosf(angle), 0.5f + 0.38f * sinf(angle)};
            link_stations(puzzle, i, (i + 1) % 17);
        }
    }
}

static bool read_domains(Puzzle *puzzle) {
    puzzle->metrics.struct_size = sizeof(puzzle->metrics);
    if (!checked(puzzle, fitset_metrics(puzzle->solver, &puzzle->metrics), "Metrics"))
        return false;
    puzzle->domains_ready = true;
    for (uint32_t i = 0; i < puzzle->station_count; i++) {
        uint64_t required = 0;
        uint32_t result = fitset_read_domain(puzzle->solver, i, &puzzle->domains[i], 1, &required);
        if (result == FITSET_BAD_STATE) {
            puzzle->domains_ready = false;
            puzzle->domains[i] = (1u << puzzle->channels) - 1u;
        } else if (!checked(puzzle, result, "Read domain")) {
            return false;
        }
    }
    return true;
}

bool puzzle_reset(Puzzle *puzzle) {
    if (!puzzle->solver)
        return false;
    fitset_restriction restrictions[STATION_LIMIT];
    uint32_t values[STATION_LIMIT], count = 0;
    for (uint32_t i = 0; i < puzzle->station_count; i++) {
        if (puzzle->pins[i] >= 0) {
            restrictions[count] = (fitset_restriction){i, count, 1};
            values[count++] = (uint32_t)puzzle->pins[i];
        }
    }
    puzzle->error[0] = '\0';
    return checked(puzzle,
               fitset_reset(
                   puzzle->solver, restrictions, count, values, count, puzzle->options.seed),
               "Reset") &&
           read_domains(puzzle);
}

bool puzzle_build(Puzzle *puzzle, uint32_t preset, uint32_t channels) {
    if (preset >= PRESET_COUNT || channels < 2 || channels > 4)
        return checked(puzzle, FITSET_INVALID_ARGUMENT, "Configuration");
    bool new_layout = puzzle->preset != preset || puzzle->station_count == 0;
    puzzle_destroy(puzzle);
    puzzle->preset = preset;
    puzzle->channels = channels;
    puzzle->error[0] = '\0';
    layout(puzzle);
    for (uint32_t i = 0; i < STATION_LIMIT; i++)
        if (new_layout || puzzle->pins[i] >= (int32_t)channels)
            puzzle->pins[i] = -1;

    fitset_allocator allocator = {.allocate = allocate, .release = release};
    fitset_builder *builder = NULL;
    uint32_t universe, relation, pairs[12][2], pair_count = 0;
    if (!checked(puzzle, fitset_builder_create(&allocator, &builder), "Builder"))
        return false;
#define TRY(call)                                                                                  \
    do {                                                                                           \
        if (!checked(puzzle, (call), #call))                                                       \
            goto failure;                                                                          \
    } while (0)
    TRY(fitset_add_universe(builder, channels, NULL, &universe));
    for (uint32_t i = 0; i < puzzle->station_count; i++) {
        uint32_t id;
        TRY(fitset_add_variable(builder, universe, NULL, 0, 1, &id));
    }
    for (uint32_t a = 0; a < channels; a++)
        for (uint32_t b = 0; b < channels; b++)
            if (a != b) {
                pairs[pair_count][0] = a;
                pairs[pair_count++][1] = b;
            }
    TRY(fitset_add_relation(
        builder, universe, universe, (const uint32_t (*)[2])pairs, pair_count, &relation));
    for (uint32_t i = 0; i < puzzle->link_count; i++)
        TRY(fitset_add_binary(builder, puzzle->links[i][0], puzzle->links[i][1], relation));
    TRY(fitset_compile(builder, &puzzle->model));
    uint32_t alignment;
    TRY(fitset_workspace_size(
        puzzle->model, &puzzle->options, &puzzle->workspace_bytes, &alignment));
    puzzle->workspace = allocate(NULL, puzzle->workspace_bytes, alignment);
    if (!puzzle->workspace) {
        checked(puzzle, FITSET_OUT_OF_MEMORY, "Workspace");
        goto failure;
    }
    TRY(fitset_solver_init(puzzle->model,
        &puzzle->options,
        puzzle->workspace,
        puzzle->workspace_bytes,
        &puzzle->solver));
    fitset_builder_destroy(builder);
    return puzzle_reset(puzzle);
failure:
    fitset_builder_destroy(builder);
    puzzle_destroy(puzzle);
    return false;
#undef TRY
}

bool puzzle_step(Puzzle *puzzle, uint64_t quantum) {
    if (!puzzle->solver || puzzle->error[0])
        return false;
    uint64_t used;
    return checked(puzzle, fitset_step(puzzle->solver, quantum, &used), "Step") &&
           read_domains(puzzle);
}

bool puzzle_pin(Puzzle *puzzle, uint32_t station, int32_t channel) {
    if (station >= puzzle->station_count || channel < -1 || channel >= (int32_t)puzzle->channels)
        return false;
    puzzle->pins[station] = channel;
    return puzzle_reset(puzzle);
}

uint32_t puzzle_assigned(const Puzzle *puzzle) {
    uint32_t count = 0;
    if (puzzle->domains_ready)
        for (uint32_t i = 0; i < puzzle->station_count; i++) {
            uint64_t mask = puzzle->domains[i];
            count += mask && !(mask & (mask - 1));
        }
    return count;
}

bool puzzle_valid(const Puzzle *puzzle) {
    uint32_t values[STATION_LIMIT];
    uint64_t required;
    if (!puzzle->solver || puzzle->metrics.state != FITSET_SOLVED ||
        fitset_read_values(
            puzzle->solver, 0, puzzle->station_count, values, STATION_LIMIT, &required))
        return false;
    for (uint32_t i = 0; i < puzzle->station_count; i++)
        if (values[i] >= puzzle->channels ||
            (puzzle->pins[i] >= 0 && values[i] != (uint32_t)puzzle->pins[i]))
            return false;
    for (uint32_t i = 0; i < puzzle->link_count; i++)
        if (values[puzzle->links[i][0]] == values[puzzle->links[i][1]])
            return false;
    return true;
}

const char *puzzle_name(uint32_t preset) {
    const char *names[] = {"Harbor mesh", "Dense relays", "Island loop"};
    return names[preset % PRESET_COUNT];
}

const char *puzzle_state(const Puzzle *puzzle) {
    if (puzzle->error[0])
        return "API ERROR";
    const char *names[] = {"SEARCHING",
        "STABLE",
        "ALL CLEAR",
        "NO SOLUTION",
        "ATTEMPT FAILED",
        "WORK LIMIT",
        "WORKSPACE LIMIT",
        "CANCELLED",
        "ENGINE ERROR"};
    return puzzle->metrics.state <= FITSET_INTERNAL_ERROR ? names[puzzle->metrics.state]
                                                          : "UNKNOWN";
}
