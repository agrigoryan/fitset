#ifndef _WIN32
#define _POSIX_C_SOURCE 200112L
#endif

#include "fitset.h"

/* This is an executable fixture even when its host is built with NDEBUG. */
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <stdlib.h>
#ifdef _WIN32
#include <malloc.h>
#endif

static unsigned live_allocations;

static void *allocate(void *context, uint64_t bytes, uint32_t alignment) {
    (void)context;
    void *pointer = NULL;
    const size_t host_alignment = alignment < sizeof(void *) ? sizeof(void *) : alignment;
#ifdef _WIN32
    pointer = _aligned_malloc((size_t)bytes, host_alignment);
    if (!pointer)
        return NULL;
#else
    if (posix_memalign(&pointer, host_alignment, (size_t)bytes))
        return NULL;
#endif
    live_allocations++;
    return pointer;
}

static void release(void *context, void *pointer, uint64_t bytes, uint32_t alignment) {
    (void)context;
    (void)bytes;
    (void)alignment;
    if (!pointer)
        return;

    live_allocations--;
#ifdef _WIN32
    _aligned_free(pointer);
#else
    free(pointer);
#endif
}

int main(void) {
    fitset_allocator allocator = {NULL, allocate, release};
    fitset_builder *builder = NULL;
    fitset_model *model = NULL;
    uint32_t id;

    assert(!fitset_builder_create(&allocator, &builder));
    assert(!fitset_add_universe(builder, 65, NULL, &id));
    assert(id == 0);
    uint32_t values[] = {0, 64};
    assert(!fitset_add_variable(builder, 0, values, 2, 0, &id));

    /* Self-inequality has no diagonal support, including across a word boundary. */
    uint32_t pairs[][2] = {{0, 64}, {64, 0}};
    assert(!fitset_add_relation(builder, 0, 0, pairs, 2, &id));
    assert(!fitset_add_binary(builder, 0, 0, 0));
    assert(!fitset_compile(builder, &model));
    fitset_builder_destroy(builder);
    assert(fitset_model_variables(model) == 1);

    fitset_options options;
    fitset_options_default(&options);
    options.mode = FITSET_PROPAGATE;
    uint64_t bytes;
    uint32_t alignment;
    assert(!fitset_workspace_size(model, &options, &bytes, &alignment));
    void *workspace = allocate(NULL, bytes, alignment);
    fitset_solver *solver = NULL;
    assert(!fitset_solver_init(model, &options, workspace, bytes, &solver));

    fitset_metrics_record metrics = {.struct_size = sizeof(metrics)};
    assert(!fitset_cancel(solver));
    assert(!fitset_metrics(solver, &metrics));
    assert(metrics.state == FITSET_CANCELLED);
    assert(!fitset_reset(solver, 0, 0, 0, 0, 42));
    const unsigned before = live_allocations;
    do {
        uint64_t used;
        assert(!fitset_step(solver, 1, &used));
        assert(used <= 1);
        assert(!fitset_metrics(solver, &metrics));
    } while (metrics.state == FITSET_RUNNING);
    assert(metrics.state == FITSET_UNSAT);
    assert(live_allocations == before);
    fitset_solver_destroy(solver);
    release(0, workspace, bytes, alignment);
    fitset_model_destroy(model);
    assert(live_allocations == 0);
    return 0;
}
