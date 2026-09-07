#ifndef FITSET_H
#define FITSET_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct fitset_handle fitset_builder;
typedef struct fitset_handle fitset_model;
typedef struct fitset_allocator {
    void *context;
    void *(*allocate)(void *context, uint64_t bytes, uint32_t alignment);
    void (*release)(void *context, void *pointer, uint64_t bytes, uint32_t alignment);
} fitset_allocator;
enum { FITSET_OK=0, FITSET_INVALID_ARGUMENT=1, FITSET_OUT_OF_MEMORY=2,
       FITSET_UNSUPPORTED_FEATURE=3, FITSET_OVERFLOW=4, FITSET_BUFFER_TOO_SMALL=5,
       FITSET_BAD_STATE=6 };
/* Constructors null output handles on failure. Array inputs are copied.
 * Mutations require a builder; models are immutable and independently owned.
 * Callbacks/context outlive all objects. Free each object through this library. */
uint32_t fitset_builder_create(const fitset_allocator *, fitset_builder **);
void fitset_builder_destroy(fitset_builder *);
uint32_t fitset_add_universe(fitset_builder *, uint32_t values, const uint32_t *weights, uint32_t *id);
/* full=1: all values, len must be zero. full=0: listed values (empty is valid). */
uint32_t fitset_add_variable(fitset_builder *, uint32_t universe, const uint32_t *values, uint64_t len, uint32_t full, uint32_t *id);
uint32_t fitset_add_relation(fitset_builder *, uint32_t x_universe, uint32_t y_universe, const uint32_t (*pairs)[2], uint64_t len, uint32_t *id);
uint32_t fitset_add_binary(fitset_builder *, uint32_t x, uint32_t y, uint32_t relation);
uint32_t fitset_compile(fitset_builder *, fitset_model **);
void fitset_model_destroy(fitset_model *);
uint32_t fitset_model_variables(const fitset_model *);
uint32_t fitset_abi_version(void);
uint32_t fitset_capabilities(void);
#ifdef __cplusplus
}
#endif
#endif
