#ifndef KENGINE_GPU_TIME_H
#define KENGINE_GPU_TIME_H
#include <stdint.h>

/* double(INT64_MAX) rounds upward to 2^63. Use a strict upper bound before
 * conversion, including when a driver returns NaN/infinity or bogus ticks. */
static inline int64_t kg_gpu_ns_checked(double ns) {
    return ns >= 0 && ns < 9223372036854775808.0 ? (int64_t)ns : -1;
}

static inline int64_t kg_gpu_ticks_ns(uint64_t delta, double period) {
    return period > 0 ? kg_gpu_ns_checked((double)delta * period) : -1;
}

static inline int64_t kg_gpu_seconds_ns(double start, double end) {
    return start >= 0 && end >= start ? kg_gpu_ns_checked((end - start) * 1e9) : -1;
}
#endif
