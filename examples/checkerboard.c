#ifndef _WIN32
#define _POSIX_C_SOURCE 200112L
#endif

#include "fitset_wfc.h"

#include <stdio.h>
#include <stdlib.h>

static void *allocate(void *context, uint64_t bytes, uint32_t alignment) {
    (void)context;
    void *pointer = NULL;
    size_t host_alignment = alignment < sizeof(void *) ? sizeof(void *) : alignment;
    if (posix_memalign(&pointer, host_alignment, (size_t)bytes)) {
        return NULL;
    }
    return pointer;
}

static void release(void *context, void *pointer, uint64_t bytes, uint32_t alignment) {
    (void)context;
    (void)bytes;
    (void)alignment;
    free(pointer);
}

#define CHECK(call)                                                                                \
    do {                                                                                           \
        if ((call) != FITSET_OK)                                                                   \
            return 1;                                                                              \
    } while (0)

int main(void) {
    fitset_allocator allocator = {
        .context = NULL,
        .allocate = allocate,
        .release = release,
    };
    fitset_variant variants[2] = {{.tile = 10, .weight = 1}, {.tile = 20, .weight = 1}};
    fitset_adjacency rules[] = {
        {0, 0, 1},
        {0, 1, 0},
        {1, 0, 1},
        {1, 1, 0},
    };
    fitset_grid grid = {
        .width = 8,
        .height = 8,
        .depth = 1,
        .dimensions = 2,
        .periodic = 0,
    };
    fitset_model *model = NULL;
    CHECK(fitset_wfc_compile(&allocator, variants, 2, &grid, rules, 4, 0, &model));

    fitset_options options;
    fitset_options_default(&options);
    uint64_t bytes;
    uint32_t alignment;
    CHECK(fitset_workspace_size(model, &options, &bytes, &alignment));
    void *workspace = allocate(NULL, bytes, alignment);
    if (!workspace)
        return 1;
    fitset_solver *solver = NULL;
    CHECK(fitset_solver_init(model, &options, workspace, bytes, &solver));

    fitset_metrics_record metrics = {.struct_size = sizeof(metrics)};
    do {
        uint64_t used;
        CHECK(fitset_step(solver, 257, &used));
        CHECK(fitset_metrics(solver, &metrics));
    } while (metrics.state == FITSET_RUNNING);
    if (metrics.state != FITSET_SOLVED)
        return 1;

    uint32_t values[64];
    uint64_t required;
    CHECK(fitset_read_values(solver, 0, 64, values, 64, &required));
    for (unsigned i = 0; i < 64; i++) {
        putchar(values[i] ? '#' : '.');
        if (i % 8 == 7)
            putchar('\n');
    }

    fitset_solver_destroy(solver);
    free(workspace);
    fitset_model_destroy(model);
    return 0;
}
