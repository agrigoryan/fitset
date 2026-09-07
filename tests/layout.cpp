#include "fitset_wfc.h"
#include <cstddef>

static_assert(sizeof(fitset_options) == 64);
static_assert(offsetof(fitset_options, seed) == 16);
static_assert(offsetof(fitset_options, trail_capacity) == 40);
static_assert(sizeof(fitset_metrics_record) == 56);
static_assert(sizeof(fitset_variant) == 36);
static_assert(sizeof(fitset_grid) == 20);
static_assert(sizeof(fitset_restriction) == 12);

int main() {
    return fitset_abi_version() != 1;
}
