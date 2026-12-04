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

static void check_policies(const fitset_allocator *allocator) {
    fitset_builder *builder = NULL;
    fitset_model *model = NULL;
    uint32_t id;
    const uint32_t domain[] = {0, 64};
    const uint32_t pairs[][2] = {{0, 64}, {64, 0}};
    assert(!fitset_builder_create(allocator, &builder));
    assert(!fitset_add_universe(builder, 65, NULL, &id));
    for (unsigned i = 0; i < 2; i++)
        assert(!fitset_add_variable(builder, 0, domain, 2, 0, &id));
    assert(!fitset_add_relation(builder, 0, 0, pairs, 2, &id));
    assert(!fitset_add_binary(builder, 0, 1, id));
    assert(!fitset_compile(builder, &model));
    fitset_builder_destroy(builder);

    const uint32_t policies[] = {0, FITSET_CACHED_SUPPORTS, FITSET_AC4};
    for (unsigned i = 0; i < 3; i++) {
        fitset_options options;
        fitset_options_default(&options);
        options.flags = policies[i] | FITSET_DOM_WDEG | FITSET_LAST_CONFLICT | FITSET_VALUE_HINTS;
        options.trail_capacity = 32;
        options.frame_capacity = 4;
        options.restriction_capacity = 1;
        options.value_capacity = 1;
        uint64_t bytes;
        uint32_t alignment;
        uint32_t status = fitset_workspace_size(model, &options, &bytes, &alignment);
        if (i && !(fitset_capabilities() & FITSET_CAP_AC4)) {
            assert(status == FITSET_UNSUPPORTED_FEATURE);
            continue;
        }
        assert(status == FITSET_OK);
        void *workspace = allocate(NULL, bytes, alignment);
        assert(workspace);
        fitset_solver *solver = NULL;
        assert(!fitset_solver_init(model, &options, workspace, bytes, &solver));
        assert(fitset_next(solver) == FITSET_BAD_STATE);
        const fitset_hint hints[] = {{0, 64}, {1, 64}};
        assert(!fitset_set_hints(solver, hints, 2));
        assert(fitset_set_hints(solver, NULL, 1) == FITSET_INVALID_ARGUMENT);
        const fitset_hint duplicate[] = {{0, 0}, {0, 64}};
        assert(fitset_set_hints(solver, duplicate, 2) == FITSET_INVALID_ARGUMENT);

        for (unsigned run = 0; run < 3; run++) {
            fitset_metrics_record metrics = {.struct_size = sizeof(metrics)};
            const unsigned before = live_allocations;
            do {
                uint64_t used;
                assert(!fitset_step(solver, run ? 257 : 1, &used));
                assert(!fitset_metrics(solver, &metrics));
                assert(metrics.work < 100000);
            } while (metrics.state == FITSET_RUNNING);
            assert(live_allocations == before && metrics.state == FITSET_SOLVED);
            uint32_t values[2];
            uint64_t required;
            assert(!fitset_read_values(solver, 0, 2, values, 2, &required));
            assert(values[0] == (run == 1 ? 0 : 64));
            assert(values[1] == (run == 1 ? 64 : 0));
            if (run < 2) {
                const uint64_t solved_work = metrics.work;
                assert(!fitset_next(solver));
                assert(!fitset_metrics(solver, &metrics));
                assert(metrics.work == solved_work);
                assert(metrics.state == (run ? FITSET_UNSAT : FITSET_RUNNING));
                assert(fitset_read_values(solver, 0, 2, values, 2, &required) == FITSET_BAD_STATE);
                if (!run) {
                    uint64_t used;
                    do {
                        assert(!fitset_step(solver, 1, &used));
                        assert(used == 1);
                        assert(!fitset_metrics(solver, &metrics));
                    } while (metrics.state == FITSET_RUNNING);
                    assert(metrics.state == FITSET_SOLVED && metrics.work > solved_work);
                    assert(!fitset_read_values(solver, 0, 2, values, 2, &required));
                    assert(values[0] == 0 && values[1] == 64);
                    assert(!fitset_next(solver));
                    assert(!fitset_step(solver, 1000, &used));
                    assert(!fitset_metrics(solver, &metrics));
                    assert(metrics.state == FITSET_UNSAT && metrics.failures == 0);
                }
                assert(fitset_next(solver) == FITSET_BAD_STATE);
                assert(live_allocations == before);
            }
            const fitset_restriction pin = {0, 0, 1};
            const uint32_t value = 0;
            assert(!fitset_reset(solver,
                run == 0 ? &pin : NULL,
                run == 0 ? 1 : 0,
                run == 0 ? &value : NULL,
                run == 0 ? 1 : 0,
                42));
        }
        fitset_solver_destroy(solver);
        release(NULL, workspace, bytes, alignment);
    }
    fitset_model_destroy(model);
}

int main(void) {
    assert(fitset_capabilities() & FITSET_CAP_ENUMERATION);
    assert(fitset_next(NULL) == FITSET_INVALID_ARGUMENT);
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
    assert(fitset_set_hints(solver, NULL, 0) == FITSET_UNSUPPORTED_FEATURE);

    fitset_metrics_record metrics = {.struct_size = sizeof(metrics)};
    assert(!fitset_cancel(solver));
    assert(!fitset_metrics(solver, &metrics));
    assert(metrics.state == FITSET_CANCELLED);
    assert(fitset_next(solver) == FITSET_BAD_STATE);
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
    check_policies(&allocator);
    assert(live_allocations == 0);
    return 0;
}
