/* Single passes stream full vectors and finish the tail element by element.
 * Keep four independent vectors in registers throughout a recurrence.
 * memcpy accepts unaligned starts (the pool can split at any element). A
 * partial tile only touches the live bytes and never observes padding. */
#if !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && (defined(__GNUC__) || defined(__clang__)) && (defined(__ARM_NEON) || defined(__SSE2__))
#define K_LANE_IMPL(FN, BYTES, STEPS, BODY)                                      \
    static void FN(u32 *data, k_int n) {                                         \
        typedef u32 Vec __attribute__((vector_size(BYTES)));                     \
        if (STEPS == 1) {                                                        \
            enum { lanes = (BYTES) / sizeof(u32) };                              \
            for (; n >= lanes; n -= lanes, data += lanes) {                      \
                Vec x;                                                           \
                memcpy(&x, data, sizeof x);                                      \
                BODY                                                             \
                memcpy(data, &x, sizeof x);                                      \
            }                                                                    \
            for (; n > 0; n--, data++) {                                         \
                u32 x = *data;                                                   \
                BODY                                                             \
                *data = x;                                                       \
            }                                                                    \
            return;                                                              \
        }                                                                        \
        while (n > 0) {                                                          \
            Vec block[4];                                                        \
            enum { width = 4 * (BYTES) / sizeof(u32) };                          \
            k_int count = n < width ? n : width;                                 \
            size_t size = (size_t)count * sizeof(u32);                           \
            if (count < width) memset(block, 0, sizeof block);                     \
            memcpy(block, data, size);                                           \
            for (int step = 0; step < STEPS; step++) {                           \
                for (int lane = 0; lane < 4; lane++) {                           \
                    Vec x = block[lane];                                         \
                    BODY                                                         \
                    block[lane] = x;                                             \
                }                                                                \
            }                                                                    \
            memcpy(data, block, size);                                           \
            data += count;                                                       \
            n -= count;                                                          \
        }                                                                        \
    }
#if defined(K_X86_VECTORS)
#define K_U32_MAP(FN, STEPS, BODY)                                               \
    K_LANE_IMPL(FN##_base, 16, STEPS, BODY)                                      \
    __attribute__((target("avx2"))) K_LANE_IMPL(FN##_ymm, 32, STEPS, BODY)       \
    __attribute__((target("avx512f"))) K_LANE_IMPL(FN##_zmm, 64, STEPS, BODY)    \
    static void FN(void *ctx, int part, k_int from, k_int to) {                   \
        (void)part;                                                              \
        u32 *data = (u32 *)ctx + from;                                           \
        if (STEPS == 1 && to - from < 64) { FN##_base(data, to - from); return; } \
        int width = k_cpu_vector_bytes();                                        \
        if (width >= 64 && to - from >= 64) FN##_zmm(data, to - from);           \
        else if (width >= 32 && to - from >= 32) FN##_ymm(data, to - from);      \
        else FN##_base(data, to - from);                                         \
    }
#else
#define K_U32_MAP(FN, STEPS, BODY)                                               \
    K_LANE_IMPL(FN##_base, 16, STEPS, BODY)                                      \
    static void FN(void *ctx, int part, k_int from, k_int to) {                   \
        (void)part;                                                              \
        FN##_base((u32 *)ctx + from, to - from);                                 \
    }
#endif
#else
#define K_U32_MAP(FN, STEPS, BODY)                                               \
    static void FN(void *ctx, int part, k_int from, k_int to) {                   \
        (void)part;                                                              \
        for (k_int i = from; i < to; i++) {                                      \
            u32 x = ((u32 *)ctx)[i];                                             \
            for (int step = 0; step < STEPS; step++) { BODY }                    \
            ((u32 *)ctx)[i] = x;                                                 \
        }                                                                        \
    }
#endif
