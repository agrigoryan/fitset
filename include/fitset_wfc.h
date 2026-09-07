#ifndef FITSET_WFC_H
#define FITSET_WFC_H
#include "fitset.h"
#ifdef __cplusplus
extern "C" {
#endif
typedef struct fitset_variant { uint32_t tile, rotation, weight, sockets[6]; } fitset_variant;
typedef struct fitset_grid { uint32_t width, height, depth, dimensions, periodic; } fitset_grid;
typedef struct fitset_adjacency { uint32_t axis, from, to; } fitset_adjacency;
/* Explicit variants preserve input order and positive per-variant weights.
 * Axis 0/1/2 = X/Y/Z; sockets ordered +X,-X,+Y,-Y,+Z,-Z.
 * sockets=0: from/to are variant IDs. sockets=1: from/to are socket labels.
 * Missing rules forbid adjacency. Missing nonperiodic neighbors impose no rule.
 * Result is an ordinary owned model, destroyed with fitset_model_destroy.
 * Cell IDs: x + width*(y + height*z). Solver values index the variant mapping. */
FITSET_API uint32_t FITSET_CALL fitset_wfc_compile(const fitset_allocator *, const fitset_variant *, uint64_t count,
    const fitset_grid *, const fitset_adjacency *, uint64_t rule_count, uint32_t sockets, fitset_model **);
/* Quotas count cells whose chosen variant belongs to members. Map a base tile
 * to all its intended variants explicitly; do not count only one rotation. */
typedef struct fitset_quota {
    const uint32_t *scope; uint64_t scope_len;
    const uint32_t *members; uint64_t member_len;
    uint32_t lo, hi;
} fitset_quota;
FITSET_API uint32_t FITSET_CALL fitset_wfc_compile_quotas(const fitset_allocator *, const fitset_variant *, uint64_t count,
    const fitset_grid *, const fitset_adjacency *, uint64_t rule_count, uint32_t sockets,
    const fitset_quota *, uint64_t quota_count, fitset_model **);
FITSET_API uint32_t FITSET_CALL fitset_wfc_variants(const fitset_model *, fitset_variant *, uint64_t capacity, uint64_t *required);
#ifdef __cplusplus
}
#endif
#endif
