#ifndef FITSET_H
#define FITSET_H
#include <stdint.h>
#ifndef FITSET_API
#if defined(_WIN32) && defined(FITSET_SHARED_IMPORT)
#define FITSET_API __declspec(dllimport)
#else
#define FITSET_API
#endif
#endif
#ifndef FITSET_CALL
#ifdef _WIN32
#define FITSET_CALL __cdecl
#else
#define FITSET_CALL
#endif
#endif
#ifdef __cplusplus
extern "C" {
#endif
typedef struct fitset_handle fitset_builder;
typedef struct fitset_handle fitset_model;
typedef struct fitset_allocator {
    void *context;
    void *(FITSET_CALL *allocate)(void *context, uint64_t bytes, uint32_t alignment);
    void (FITSET_CALL *release)(void *context, void *pointer, uint64_t bytes, uint32_t alignment);
} fitset_allocator;
enum { FITSET_OK=0, FITSET_INVALID_ARGUMENT=1, FITSET_OUT_OF_MEMORY=2,
       FITSET_UNSUPPORTED_FEATURE=3, FITSET_OVERFLOW=4, FITSET_BUFFER_TOO_SMALL=5,
       FITSET_BAD_STATE=6 };
/* Constructors null output handles on failure. Array inputs are copied.
 * Mutations require a builder; models are immutable and independently owned.
 * Callbacks/context outlive all objects. Free each object through this library. */
FITSET_API uint32_t FITSET_CALL fitset_builder_create(const fitset_allocator *, fitset_builder **);
FITSET_API void FITSET_CALL fitset_builder_destroy(fitset_builder *);
FITSET_API uint32_t FITSET_CALL fitset_add_universe(fitset_builder *, uint32_t values, const uint32_t *weights, uint32_t *id);
/* full=1: all values, len must be zero. full=0: listed values (empty is valid). */
FITSET_API uint32_t FITSET_CALL fitset_add_variable(fitset_builder *, uint32_t universe, const uint32_t *values, uint64_t len, uint32_t full, uint32_t *id);
FITSET_API uint32_t FITSET_CALL fitset_add_relation(fitset_builder *, uint32_t x_universe, uint32_t y_universe, const uint32_t (*pairs)[2], uint64_t len, uint32_t *id);
FITSET_API uint32_t FITSET_CALL fitset_add_binary(fitset_builder *, uint32_t x, uint32_t y, uint32_t relation);
FITSET_API uint32_t FITSET_CALL fitset_add_count(fitset_builder *, uint32_t universe, const uint32_t *scope, uint64_t scope_len,
    const uint32_t *members, uint64_t member_len, uint32_t lo, uint32_t hi);
FITSET_API uint32_t FITSET_CALL fitset_compile(fitset_builder *, fitset_model **);
FITSET_API void FITSET_CALL fitset_model_destroy(fitset_model *);
/* Sum of requested live model allocations, including handle/mapping; excludes allocator overhead.
 * Preparation query: scans model metadata; no allocation. */
FITSET_API uint32_t FITSET_CALL fitset_model_bytes(const fitset_model *, uint64_t *bytes);
FITSET_API uint32_t FITSET_CALL fitset_model_variables(const fitset_model *);
typedef struct fitset_solver fitset_solver;
typedef struct fitset_options {
    uint32_t struct_size, abi_version, mode, flags;
    uint64_t seed, work_limit, decision_limit;
    uint32_t trail_capacity, frame_capacity, restarts, restriction_capacity, value_capacity, reserved;
} fitset_options;
typedef struct fitset_metrics_record {
    uint32_t struct_size, abi_version, state, reason;
    uint64_t work, decisions, failures, trail_peak;
    uint32_t restarts, reserved;
} fitset_metrics_record;
enum { FITSET_PROPAGATE=0, FITSET_COMPLETE=1, FITSET_GREEDY=2 };
enum { FITSET_RANDOM_TIES=1, FITSET_WEIGHTED=2 };
enum { FITSET_RUNNING=0, FITSET_STABLE=1, FITSET_SOLVED=2, FITSET_UNSAT=3,
       FITSET_ATTEMPT_FAILED=4, FITSET_LIMIT_REACHED=5, FITSET_RESOURCE_LIMIT=6,
       FITSET_CANCELLED=7, FITSET_INTERNAL_ERROR=8 };
enum { FITSET_REASON_NONE=0, FITSET_REASON_WORK=1, FITSET_REASON_DECISIONS=2,
       FITSET_REASON_RESTARTS=3, FITSET_REASON_TRAIL=4, FITSET_REASON_FRAMES=5 };
enum { FITSET_CAP_CORE=1, FITSET_CAP_WFC=2, FITSET_CAP_COUNT=4 };
FITSET_API void FITSET_CALL fitset_options_default(fitset_options *);
FITSET_API uint32_t FITSET_CALL fitset_workspace_size(const fitset_model *, const fitset_options *, uint64_t *bytes, uint32_t *alignment);
FITSET_API uint32_t FITSET_CALL fitset_solver_init(const fitset_model *, const fitset_options *, void *workspace, uint64_t bytes, fitset_solver **);
/* No allocation in step. Model/workspace outlive solver; same-solver calls never overlap. */
FITSET_API uint32_t FITSET_CALL fitset_step(fitset_solver *, uint64_t quantum, uint64_t *consumed);
FITSET_API uint32_t FITSET_CALL fitset_cancel(fitset_solver *);
typedef struct fitset_restriction { uint32_t variable, offset, len; } fitset_restriction;
/* Reset copies replacement restrictions; inputs must not alias solver workspace.
 * Invalid/oversized inputs leave the prior run unchanged. Empty entries unpin all. */
FITSET_API uint32_t FITSET_CALL fitset_reset(fitset_solver *, const fitset_restriction *, uint64_t count, const uint32_t *values, uint64_t value_count, uint64_t seed);
FITSET_API void FITSET_CALL fitset_solver_destroy(fitset_solver *);
FITSET_API uint32_t FITSET_CALL fitset_metrics(const fitset_solver *, fitset_metrics_record *);
FITSET_API uint32_t FITSET_CALL fitset_read_values(const fitset_solver *, uint32_t start, uint64_t count, uint32_t *out, uint64_t capacity, uint64_t *required);
FITSET_API uint32_t FITSET_CALL fitset_read_domain(const fitset_solver *, uint32_t variable, uint64_t *out, uint64_t capacity, uint64_t *required);
FITSET_API uint32_t FITSET_CALL fitset_abi_version(void);
FITSET_API uint32_t FITSET_CALL fitset_capabilities(void);
#ifdef __cplusplus
}
#endif
#endif
