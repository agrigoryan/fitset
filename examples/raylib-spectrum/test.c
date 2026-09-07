#include "puzzle.h"

#include <stdio.h>

#define REQUIRE(condition)                                                                         \
    do {                                                                                           \
        if (!(condition)) {                                                                        \
            fprintf(stderr, "line %d: %s\n", __LINE__, #condition);                                \
            return false;                                                                          \
        }                                                                                          \
    } while (0)

static bool finish(Puzzle *puzzle) {
    uint32_t steps = 0;
    while (puzzle->metrics.state == FITSET_RUNNING && steps++ < 100000)
        REQUIRE(puzzle_step(puzzle, 257));
    REQUIRE(!puzzle->error[0]);
    REQUIRE(puzzle->metrics.state != FITSET_RUNNING);
    return true;
}

static bool fixture(Puzzle *puzzle, uint32_t preset, uint32_t channels, uint32_t flags) {
    puzzle->options.flags = flags;
    REQUIRE(puzzle_build(puzzle, preset, channels));
    REQUIRE(!puzzle->domains_ready);
    REQUIRE(finish(puzzle));
    uint32_t minimum = preset == 1 ? 4 : 3;
    REQUIRE(puzzle->metrics.state == (channels >= minimum ? FITSET_SOLVED : FITSET_UNSAT));
    if (puzzle->metrics.state == FITSET_SOLVED) {
        REQUIRE(puzzle_valid(puzzle));
        REQUIRE(puzzle_assigned(puzzle) == puzzle->station_count);
    }
    REQUIRE(puzzle_pin(puzzle, puzzle->links[0][0], 0));
    REQUIRE(puzzle_pin(puzzle, puzzle->links[0][1], 0));
    REQUIRE(finish(puzzle));
    REQUIRE(puzzle->metrics.state == FITSET_UNSAT);
    REQUIRE(puzzle_pin(puzzle, puzzle->links[0][0], -1));
    REQUIRE(puzzle_pin(puzzle, puzzle->links[0][1], -1));
    REQUIRE(finish(puzzle));
    REQUIRE(puzzle->metrics.state == (channels >= minimum ? FITSET_SOLVED : FITSET_UNSAT));
    return true;
}

static bool check_all(Puzzle *puzzle) {
    uint32_t engines[] = {0, FITSET_CACHED_SUPPORTS, FITSET_AC4};
    uint32_t capabilities = fitset_capabilities(), checked = 0;
    for (uint32_t e = 0; e < 3; e++) {
        if (e == 1 && !(capabilities & FITSET_CAP_CACHED_SUPPORTS))
            continue;
        if (e == 2 && !(capabilities & FITSET_CAP_AC4))
            continue;
        for (uint32_t heuristic = 0; heuristic < 2; heuristic++)
            for (uint32_t preset = 0; preset < PRESET_COUNT; preset++)
                for (uint32_t colors = 2; colors <= 4; colors++) {
                    uint32_t flags = engines[e] | FITSET_RANDOM_TIES |
                                     (heuristic ? FITSET_DOM_WDEG | FITSET_LAST_CONFLICT : 0);
                    REQUIRE(fixture(puzzle, preset, colors, flags));
                    checked++;
                }
    }
    REQUIRE(!puzzle_pin(puzzle, STATION_LIMIT, 0));
    REQUIRE(!puzzle_pin(puzzle, 0, 4));
    REQUIRE(puzzle_build(puzzle, 0, 4));
    REQUIRE(puzzle_pin(puzzle, 0, 3));
    REQUIRE(puzzle_build(puzzle, 0, 3));
    REQUIRE(puzzle->pins[0] == -1);
    for (uint32_t cycle = 0; cycle < 100; cycle++) {
        REQUIRE(puzzle_reset(puzzle));
        REQUIRE(finish(puzzle));
        REQUIRE(puzzle_valid(puzzle));
    }
    printf("Spectrum: %u configurations, conflicting pins, domain reads and 100 resets PASS\n",
        checked);
    return true;
}

int main(void) {
    Puzzle puzzle;
    puzzle_init(&puzzle);
    bool ok = check_all(&puzzle);
    if (!ok && puzzle.error[0])
        fprintf(stderr, "%s\n", puzzle.error);
    puzzle_destroy(&puzzle);
    return ok ? 0 : 1;
}
