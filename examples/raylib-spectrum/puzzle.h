#ifndef SPECTRUM_PUZZLE_H
#define SPECTRUM_PUZZLE_H

#include "fitset.h"
#include <stdbool.h>

enum { STATION_LIMIT = 40, LINK_LIMIT = 160, PRESET_COUNT = 3 };

typedef struct Station {
    float x, y;
} Station;

/* Application-owned storage. Destroy the solver before its workspace and model. */
typedef struct Puzzle {
    fitset_model *model;
    fitset_solver *solver;
    void *workspace;
    uint64_t workspace_bytes;
    fitset_options options;
    fitset_metrics_record metrics;
    Station stations[STATION_LIMIT];
    uint32_t links[LINK_LIMIT][2];
    uint32_t station_count, link_count;
    uint64_t domains[STATION_LIMIT];
    int32_t pins[STATION_LIMIT];
    uint32_t preset, channels;
    bool domains_ready;
    char error[128];
} Puzzle;

void puzzle_init(Puzzle *puzzle);
void puzzle_destroy(Puzzle *puzzle);
bool puzzle_build(Puzzle *puzzle, uint32_t preset, uint32_t channels);
bool puzzle_reset(Puzzle *puzzle);
bool puzzle_step(Puzzle *puzzle, uint64_t quantum);
bool puzzle_pin(Puzzle *puzzle, uint32_t station, int32_t channel);
bool puzzle_valid(const Puzzle *puzzle);
uint32_t puzzle_assigned(const Puzzle *puzzle);
const char *puzzle_name(uint32_t preset);
const char *puzzle_state(const Puzzle *puzzle);

#endif
