/* Explicit 128-bit SIMD packets. The public C ABI is a scalar-aligned struct
 * of lanes (16 bytes); native vector types stay inside helpers. This permits
 * unaligned array/slice loads and packets in ordinary lists and packed fields.
 * Define K_SIMD_PORTABLE to exercise the scalar reference backend. */
#ifndef KONTUR_SIMD_H
#define KONTUR_SIMD_H
#include <math.h>
#if !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && defined(__wasm_simd128__)
#include <wasm_simd128.h>
#define K_SIMD_WASM 1
#elif !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && (defined(__ARM_NEON) || defined(__ARM_NEON__))
#include <arm_neon.h>
#define K_SIMD_NEON 1
#elif !defined(K_SIMD_PORTABLE) && !defined(__TINYC__) && !defined(__XCC) && defined(__SSE2__)
#include <emmintrin.h>
#define K_SIMD_SSE2 1
#endif

typedef struct {
    f32 a[4];
} k_simd_f32x4;

typedef struct {
    f64 a[2];
} k_simd_f64x2;

typedef struct {
    i32 a[4];
} k_simd_i32x4;

typedef struct {
    u32 a[4];
} k_simd_u32x4;

typedef struct {
    u64 a[2];
} k_simd_u64x2;

/* Every fallback evaluates lanes in index order. Integer operations use
 * unsigned arithmetic for wrapping and preserve the scalar debug checks. */
static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_splat(f32 x) {
    k_simd_f32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = x;
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_load(const f32 *data, k_int len, const char *where) {
    if (len != 4)
        k_panic(where, "simd load: slice length must equal lane count");
    k_simd_f32x4 r;
    memcpy(r.a, data, sizeof r.a);
    return r;
}

static inline K_UNUSED void k_simd_f32x4_store(f32 *data, k_int len, k_simd_f32x4 v, const char *where) {
    if (len != 4)
        k_panic(where, "simd store: slice length must equal lane count");
    memcpy(data, v.a, sizeof v.a);
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_add(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_f32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_add(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float32x4_t z = vaddq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_add_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] + b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_sub(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_f32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_sub(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float32x4_t z = vsubq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_sub_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] - b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_mul(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_f32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_mul(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float32x4_t z = vmulq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_mul_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] * b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_div(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_f32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_div(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float32x4_t z = vdivq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_div_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] / b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_f32x4_eq(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_eq(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vceqq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_cmpeq_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] == b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_f32x4_ne(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_ne(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vmvnq_u32(vceqq_f32(x, y));
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_cmpneq_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] != b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_f32x4_lt(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_lt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcltq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_cmplt_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] < b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_f32x4_le(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_le(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcleq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_cmple_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] <= b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_f32x4_gt(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_gt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcgtq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_cmpgt_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] > b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_f32x4_ge(k_simd_f32x4 a, k_simd_f32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f32x4_ge(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    float32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcgeq_f32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128 z = _mm_cmpge_ps(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] >= b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_neg(k_simd_f32x4 x, const char *where) {
    k_simd_f32x4 r;
    (void)where;
    for (int i = 0; i < 4; i++)
        r.a[i] = -x.a[i];
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_select(k_simd_u32x4 m, k_simd_f32x4 a, k_simd_f32x4 b) {
    k_simd_f32x4 r;
    for (int i = 0; i < 4; i++)
        m.a[i] = m.a[i] ? (u32) ~(u32)0 : 0;
#if defined(K_SIMD_WASM)
    v128_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    v128_t z = wasm_v128_bitselect(x, y, mask);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint8x16_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    uint8x16_t z = vbslq_u8(mask, x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    __m128i z = _mm_or_si128(_mm_and_si128(mask, x), _mm_andnot_si128(mask, y));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = m.a[i] ? a.a[i] : b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_min(k_simd_f32x4 a, k_simd_f32x4 b) {
    return k_simd_f32x4_select(k_simd_f32x4_lt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_max(k_simd_f32x4 a, k_simd_f32x4 b) {
    return k_simd_f32x4_select(k_simd_f32x4_gt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_clamp(k_simd_f32x4 x, k_simd_f32x4 lo, k_simd_f32x4 hi) {
    return k_simd_f32x4_select(k_simd_f32x4_lt(x, lo, "std:math"), lo, k_simd_f32x4_select(k_simd_f32x4_gt(x, hi, "std:math"), hi, x));
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_abs(k_simd_f32x4 x) {
    k_simd_f32x4 r = x;
    for (int i = 0; i < 4; i++)
        if (x.a[i] < 0)
            r.a[i] = -x.a[i];
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_shuffle(k_simd_f32x4 x, k_simd_u32x4 indices) {
    k_simd_f32x4 r;
    for (int i = 0; i < 4; i++) {
        if (indices.a[i] >= 4)
            k_index_panic("std:math.shuffle", (k_int)indices.a[i], 4);
        r.a[i] = x.a[indices.a[i]];
    }
    return r;
}

static inline K_UNUSED k_simd_f32x4 k_simd_f32x4_sqrt(k_simd_f32x4 a) {
    k_simd_f32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x;
    memcpy(&x, a.a, 16);
    v128_t z = wasm_f32x4_sqrt(x);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float32x4_t x;
    memcpy(&x, a.a, 16);
    float32x4_t z = vsqrtq_f32(x);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128 x;
    memcpy(&x, a.a, 16);
    __m128 z = _mm_sqrt_ps(x);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = sqrtf(a.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_splat(f64 x) {
    k_simd_f64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = x;
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_load(const f64 *data, k_int len, const char *where) {
    if (len != 2)
        k_panic(where, "simd load: slice length must equal lane count");
    k_simd_f64x2 r;
    memcpy(r.a, data, sizeof r.a);
    return r;
}

static inline K_UNUSED void k_simd_f64x2_store(f64 *data, k_int len, k_simd_f64x2 v, const char *where) {
    if (len != 2)
        k_panic(where, "simd store: slice length must equal lane count");
    memcpy(data, v.a, sizeof v.a);
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_add(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_f64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_add(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float64x2_t z = vaddq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_add_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] + b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_sub(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_f64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_sub(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float64x2_t z = vsubq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_sub_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] - b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_mul(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_f64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_mul(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float64x2_t z = vmulq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_mul_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] * b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_div(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_f64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_div(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    float64x2_t z = vdivq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_div_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] / b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_f64x2_eq(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_eq(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vceqq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_cmpeq_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] == b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_f64x2_ne(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_ne(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vreinterpretq_u64_u32(vmvnq_u32(vreinterpretq_u32_u64(vceqq_f64(x, y))));
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_cmpneq_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] != b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_f64x2_lt(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_lt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vcltq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_cmplt_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] < b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_f64x2_le(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_le(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vcleq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_cmple_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] <= b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_f64x2_gt(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_gt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vcgtq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_cmpgt_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] > b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_f64x2_ge(k_simd_f64x2 a, k_simd_f64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_f64x2_ge(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vcgeq_f64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128d z = _mm_cmpge_pd(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] >= b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_neg(k_simd_f64x2 x, const char *where) {
    k_simd_f64x2 r;
    (void)where;
    for (int i = 0; i < 2; i++)
        r.a[i] = -x.a[i];
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_select(k_simd_u64x2 m, k_simd_f64x2 a, k_simd_f64x2 b) {
    k_simd_f64x2 r;
    for (int i = 0; i < 2; i++)
        m.a[i] = m.a[i] ? (u64) ~(u64)0 : 0;
#if defined(K_SIMD_WASM)
    v128_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    v128_t z = wasm_v128_bitselect(x, y, mask);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint8x16_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    uint8x16_t z = vbslq_u8(mask, x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    __m128i z = _mm_or_si128(_mm_and_si128(mask, x), _mm_andnot_si128(mask, y));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = m.a[i] ? a.a[i] : b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_min(k_simd_f64x2 a, k_simd_f64x2 b) {
    return k_simd_f64x2_select(k_simd_f64x2_lt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_max(k_simd_f64x2 a, k_simd_f64x2 b) {
    return k_simd_f64x2_select(k_simd_f64x2_gt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_clamp(k_simd_f64x2 x, k_simd_f64x2 lo, k_simd_f64x2 hi) {
    return k_simd_f64x2_select(k_simd_f64x2_lt(x, lo, "std:math"), lo, k_simd_f64x2_select(k_simd_f64x2_gt(x, hi, "std:math"), hi, x));
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_abs(k_simd_f64x2 x) {
    k_simd_f64x2 r = x;
    for (int i = 0; i < 2; i++)
        if (x.a[i] < 0)
            r.a[i] = -x.a[i];
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_shuffle(k_simd_f64x2 x, k_simd_u64x2 indices) {
    k_simd_f64x2 r;
    for (int i = 0; i < 2; i++) {
        if (indices.a[i] >= 2)
            k_index_panic("std:math.shuffle", (k_int)indices.a[i], 2);
        r.a[i] = x.a[indices.a[i]];
    }
    return r;
}

static inline K_UNUSED k_simd_f64x2 k_simd_f64x2_sqrt(k_simd_f64x2 a) {
    k_simd_f64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x;
    memcpy(&x, a.a, 16);
    v128_t z = wasm_f64x2_sqrt(x);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON) && defined(__aarch64__)
    float64x2_t x;
    memcpy(&x, a.a, 16);
    float64x2_t z = vsqrtq_f64(x);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128d x;
    memcpy(&x, a.a, 16);
    __m128d z = _mm_sqrt_pd(x);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = sqrt(a.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_splat(i32 x) {
    k_simd_i32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = x;
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_load(const i32 *data, k_int len, const char *where) {
    if (len != 4)
        k_panic(where, "simd load: slice length must equal lane count");
    k_simd_i32x4 r;
    memcpy(r.a, data, sizeof r.a);
    return r;
}

static inline K_UNUSED void k_simd_i32x4_store(i32 *data, k_int len, k_simd_i32x4 v, const char *where) {
    if (len != 4)
        k_panic(where, "simd store: slice length must equal lane count");
    memcpy(data, v.a, sizeof v.a);
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_add(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
#ifdef K_TRACE
    for (int i = 0; i < 4; i++)
        (void)k_add_i32(a.a[i], b.a[i], where);
#endif
    k_simd_i32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_add(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    int32x4_t z = vaddq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_add_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)a.a[i] + (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_sub(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
#ifdef K_TRACE
    for (int i = 0; i < 4; i++)
        (void)k_sub_i32(a.a[i], b.a[i], where);
#endif
    k_simd_i32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_sub(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    int32x4_t z = vsubq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_sub_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)a.a[i] - (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_mul(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
#ifdef K_TRACE
    for (int i = 0; i < 4; i++)
        (void)k_mul_i32(a.a[i], b.a[i], where);
#endif
    k_simd_i32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_mul(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    int32x4_t z = vmulq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_unpacklo_epi32(_mm_shuffle_epi32(_mm_mul_epu32(x, y), 8), _mm_shuffle_epi32(_mm_mul_epu32(_mm_srli_si128(x, 4), _mm_srli_si128(y, 4)), 8));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)a.a[i] * (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_div(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
#ifdef K_TRACE
    for (int i = 0; i < 4; i++)
        (void)k_sdiv_checked(a.a[i], b.a[i], 32, where);
#endif
    k_simd_i32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)k_sdiv(a.a[i], b.a[i], where);
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_mod(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_i32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)k_smod(a.a[i], b.a[i], where);
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_and(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_i32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_and(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    int32x4_t z = vandq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_and_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)a.a[i] & (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_or(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_i32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_or(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    int32x4_t z = vorrq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_or_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)a.a[i] | (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_xor(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_i32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_xor(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    int32x4_t z = veorq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)a.a[i] ^ (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_i32x4_eq(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_eq(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vceqq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_cmpeq_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] == b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_i32x4_ne(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_ne(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vmvnq_u32(vceqq_s32(x, y));
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(_mm_cmpeq_epi32(x, y), _mm_set1_epi32(-1));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] != b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_i32x4_lt(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_lt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcltq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_cmpgt_epi32(y, x);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] < b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_i32x4_le(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_le(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcleq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(_mm_cmpgt_epi32(x, y), _mm_set1_epi32(-1));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] <= b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_i32x4_gt(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_gt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcgtq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_cmpgt_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] > b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_i32x4_ge(k_simd_i32x4 a, k_simd_i32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_ge(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    int32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcgeq_s32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(_mm_cmpgt_epi32(y, x), _mm_set1_epi32(-1));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] >= b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_not(k_simd_i32x4 x) {
    k_simd_i32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32) ~(u32)x.a[i];
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_neg(k_simd_i32x4 x, const char *where) {
    k_simd_i32x4 r;
    (void)where;
#ifdef K_TRACE
    for (int i = 0; i < 4; i++)
        (void)k_neg_i32(x.a[i], where);
#endif
    for (int i = 0; i < 4; i++)
        r.a[i] = (i32)((u32)0 - (u32)x.a[i]);
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_select(k_simd_u32x4 m, k_simd_i32x4 a, k_simd_i32x4 b) {
    k_simd_i32x4 r;
    for (int i = 0; i < 4; i++)
        m.a[i] = m.a[i] ? (u32) ~(u32)0 : 0;
#if defined(K_SIMD_WASM)
    v128_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    v128_t z = wasm_v128_bitselect(x, y, mask);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint8x16_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    uint8x16_t z = vbslq_u8(mask, x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    __m128i z = _mm_or_si128(_mm_and_si128(mask, x), _mm_andnot_si128(mask, y));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = m.a[i] ? a.a[i] : b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_min(k_simd_i32x4 a, k_simd_i32x4 b) {
    return k_simd_i32x4_select(k_simd_i32x4_lt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_max(k_simd_i32x4 a, k_simd_i32x4 b) {
    return k_simd_i32x4_select(k_simd_i32x4_gt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_clamp(k_simd_i32x4 x, k_simd_i32x4 lo, k_simd_i32x4 hi) {
    return k_simd_i32x4_select(k_simd_i32x4_lt(x, lo, "std:math"), lo, k_simd_i32x4_select(k_simd_i32x4_gt(x, hi, "std:math"), hi, x));
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_abs(k_simd_i32x4 x) {
    k_simd_i32x4 r = x;
#ifdef K_TRACE
    for (int i = 0; i < 4; i++)
        if (x.a[i] == INT32_MIN)
            (void)k_neg_i32(x.a[i], "std:math.abs");
#endif
    for (int i = 0; i < 4; i++)
        if (x.a[i] < 0)
            r.a[i] = (i32)((u32)0 - (u32)x.a[i]);
    return r;
}

static inline K_UNUSED k_simd_i32x4 k_simd_i32x4_shuffle(k_simd_i32x4 x, k_simd_u32x4 indices) {
    k_simd_i32x4 r;
    for (int i = 0; i < 4; i++) {
        if (indices.a[i] >= 4)
            k_index_panic("std:math.shuffle", (k_int)indices.a[i], 4);
        r.a[i] = x.a[indices.a[i]];
    }
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_splat(u32 x) {
    k_simd_u32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = x;
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_load(const u32 *data, k_int len, const char *where) {
    if (len != 4)
        k_panic(where, "simd load: slice length must equal lane count");
    k_simd_u32x4 r;
    memcpy(r.a, data, sizeof r.a);
    return r;
}

static inline K_UNUSED void k_simd_u32x4_store(u32 *data, k_int len, k_simd_u32x4 v, const char *where) {
    if (len != 4)
        k_panic(where, "simd store: slice length must equal lane count");
    memcpy(data, v.a, sizeof v.a);
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_add(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_add(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vaddq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_add_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)a.a[i] + (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_sub(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_sub(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vsubq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_sub_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)a.a[i] - (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_mul(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_mul(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vmulq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_unpacklo_epi32(_mm_shuffle_epi32(_mm_mul_epu32(x, y), 8), _mm_shuffle_epi32(_mm_mul_epu32(_mm_srli_si128(x, 4), _mm_srli_si128(y, 4)), 8));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)a.a[i] * (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_div(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)k_udiv(a.a[i], b.a[i], where);
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_mod(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)k_umod(a.a[i], b.a[i], where);
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_and(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_and(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vandq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_and_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)a.a[i] & (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_or(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_or(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vorrq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_or_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)a.a[i] | (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_xor(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_xor(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = veorq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)a.a[i] ^ (u32)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_eq(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_eq(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vceqq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_cmpeq_epi32(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] == b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_ne(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i32x4_ne(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vmvnq_u32(vceqq_u32(x, y));
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(_mm_cmpeq_epi32(x, y), _mm_set1_epi32(-1));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] != b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_lt(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_u32x4_lt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcltq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_cmpgt_epi32(_mm_xor_si128(y, _mm_set1_epi32(INT32_MIN)), _mm_xor_si128(x, _mm_set1_epi32(INT32_MIN)));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] < b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_le(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_u32x4_le(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcleq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(_mm_cmpgt_epi32(_mm_xor_si128(x, _mm_set1_epi32(INT32_MIN)), _mm_xor_si128(y, _mm_set1_epi32(INT32_MIN))), _mm_set1_epi32(-1));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] <= b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_gt(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_u32x4_gt(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcgtq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_cmpgt_epi32(_mm_xor_si128(x, _mm_set1_epi32(INT32_MIN)), _mm_xor_si128(y, _mm_set1_epi32(INT32_MIN)));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] > b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_ge(k_simd_u32x4 a, k_simd_u32x4 b, const char *where) {
    (void)where;
    k_simd_u32x4 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_u32x4_ge(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint32x4_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint32x4_t z = vcgeq_u32(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(_mm_cmpgt_epi32(_mm_xor_si128(y, _mm_set1_epi32(INT32_MIN)), _mm_xor_si128(x, _mm_set1_epi32(INT32_MIN))), _mm_set1_epi32(-1));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = a.a[i] >= b.a[i] ? (u32) ~(u32)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_not(k_simd_u32x4 x) {
    k_simd_u32x4 r;
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32) ~(u32)x.a[i];
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_neg(k_simd_u32x4 x, const char *where) {
    k_simd_u32x4 r;
    (void)where;
    for (int i = 0; i < 4; i++)
        r.a[i] = (u32)((u32)0 - (u32)x.a[i]);
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_select(k_simd_u32x4 m, k_simd_u32x4 a, k_simd_u32x4 b) {
    k_simd_u32x4 r;
    for (int i = 0; i < 4; i++)
        m.a[i] = m.a[i] ? (u32) ~(u32)0 : 0;
#if defined(K_SIMD_WASM)
    v128_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    v128_t z = wasm_v128_bitselect(x, y, mask);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint8x16_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    uint8x16_t z = vbslq_u8(mask, x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    __m128i z = _mm_or_si128(_mm_and_si128(mask, x), _mm_andnot_si128(mask, y));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 4; i++)
        r.a[i] = m.a[i] ? a.a[i] : b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_min(k_simd_u32x4 a, k_simd_u32x4 b) {
    return k_simd_u32x4_select(k_simd_u32x4_lt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_max(k_simd_u32x4 a, k_simd_u32x4 b) {
    return k_simd_u32x4_select(k_simd_u32x4_gt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_clamp(k_simd_u32x4 x, k_simd_u32x4 lo, k_simd_u32x4 hi) {
    return k_simd_u32x4_select(k_simd_u32x4_lt(x, lo, "std:math"), lo, k_simd_u32x4_select(k_simd_u32x4_gt(x, hi, "std:math"), hi, x));
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_abs(k_simd_u32x4 x) {
    k_simd_u32x4 r = x;
    return r;
}

static inline K_UNUSED k_simd_u32x4 k_simd_u32x4_shuffle(k_simd_u32x4 x, k_simd_u32x4 indices) {
    k_simd_u32x4 r;
    for (int i = 0; i < 4; i++) {
        if (indices.a[i] >= 4)
            k_index_panic("std:math.shuffle", (k_int)indices.a[i], 4);
        r.a[i] = x.a[indices.a[i]];
    }
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_splat(u64 x) {
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = x;
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_load(const u64 *data, k_int len, const char *where) {
    if (len != 2)
        k_panic(where, "simd load: slice length must equal lane count");
    k_simd_u64x2 r;
    memcpy(r.a, data, sizeof r.a);
    return r;
}

static inline K_UNUSED void k_simd_u64x2_store(u64 *data, k_int len, k_simd_u64x2 v, const char *where) {
    if (len != 2)
        k_panic(where, "simd store: slice length must equal lane count");
    memcpy(data, v.a, sizeof v.a);
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_add(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i64x2_add(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vaddq_u64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_add_epi64(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)a.a[i] + (u64)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_sub(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i64x2_sub(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vsubq_u64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_sub_epi64(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)a.a[i] - (u64)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_mul(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)a.a[i] * (u64)b.a[i]);
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_div(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)k_udiv(a.a[i], b.a[i], where);
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_mod(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)k_umod(a.a[i], b.a[i], where);
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_and(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_and(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vandq_u64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_and_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)a.a[i] & (u64)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_or(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_or(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = vorrq_u64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_or_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)a.a[i] | (u64)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_xor(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_v128_xor(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint64x2_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    uint64x2_t z = veorq_u64(x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    __m128i z = _mm_xor_si128(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)a.a[i] ^ (u64)b.a[i]);
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_eq(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i64x2_eq(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] == b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_ne(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
#if defined(K_SIMD_WASM)
    v128_t x, y;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    v128_t z = wasm_i64x2_ne(x, y);
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] != b.a[i] ? (u64) ~(u64)0 : 0;
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_lt(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] < b.a[i] ? (u64) ~(u64)0 : 0;
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_le(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] <= b.a[i] ? (u64) ~(u64)0 : 0;
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_gt(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] > b.a[i] ? (u64) ~(u64)0 : 0;
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_ge(k_simd_u64x2 a, k_simd_u64x2 b, const char *where) {
    (void)where;
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = a.a[i] >= b.a[i] ? (u64) ~(u64)0 : 0;
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_not(k_simd_u64x2 x) {
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64) ~(u64)x.a[i];
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_neg(k_simd_u64x2 x, const char *where) {
    k_simd_u64x2 r;
    (void)where;
    for (int i = 0; i < 2; i++)
        r.a[i] = (u64)((u64)0 - (u64)x.a[i]);
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_select(k_simd_u64x2 m, k_simd_u64x2 a, k_simd_u64x2 b) {
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++)
        m.a[i] = m.a[i] ? (u64) ~(u64)0 : 0;
#if defined(K_SIMD_WASM)
    v128_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    v128_t z = wasm_v128_bitselect(x, y, mask);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_NEON)
    uint8x16_t x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    uint8x16_t z = vbslq_u8(mask, x, y);
    memcpy(r.a, &z, 16);
#elif defined(K_SIMD_SSE2)
    __m128i x, y, mask;
    memcpy(&x, a.a, 16);
    memcpy(&y, b.a, 16);
    memcpy(&mask, m.a, 16);
    __m128i z = _mm_or_si128(_mm_and_si128(mask, x), _mm_andnot_si128(mask, y));
    memcpy(r.a, &z, 16);
#else
    for (int i = 0; i < 2; i++)
        r.a[i] = m.a[i] ? a.a[i] : b.a[i];
#endif
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_min(k_simd_u64x2 a, k_simd_u64x2 b) {
    return k_simd_u64x2_select(k_simd_u64x2_lt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_max(k_simd_u64x2 a, k_simd_u64x2 b) {
    return k_simd_u64x2_select(k_simd_u64x2_gt(a, b, "std:math"), a, b);
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_clamp(k_simd_u64x2 x, k_simd_u64x2 lo, k_simd_u64x2 hi) {
    return k_simd_u64x2_select(k_simd_u64x2_lt(x, lo, "std:math"), lo, k_simd_u64x2_select(k_simd_u64x2_gt(x, hi, "std:math"), hi, x));
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_abs(k_simd_u64x2 x) {
    k_simd_u64x2 r = x;
    return r;
}

static inline K_UNUSED k_simd_u64x2 k_simd_u64x2_shuffle(k_simd_u64x2 x, k_simd_u64x2 indices) {
    k_simd_u64x2 r;
    for (int i = 0; i < 2; i++) {
        if (indices.a[i] >= 2)
            k_index_panic("std:math.shuffle", (k_int)indices.a[i], 2);
        r.a[i] = x.a[indices.a[i]];
    }
    return r;
}

static inline K_UNUSED bool k_simd_u32x4_all(k_simd_u32x4 m) {
    for (int i = 0; i < 4; i++)
        if (!m.a[i])
            return false;
    return true;
}

static inline K_UNUSED bool k_simd_u32x4_any(k_simd_u32x4 m) {
    for (int i = 0; i < 4; i++)
        if (m.a[i])
            return true;
    return false;
}

static inline K_UNUSED bool k_simd_u64x2_all(k_simd_u64x2 m) {
    for (int i = 0; i < 2; i++)
        if (!m.a[i])
            return false;
    return true;
}

static inline K_UNUSED bool k_simd_u64x2_any(k_simd_u64x2 m) {
    for (int i = 0; i < 2; i++)
        if (m.a[i])
            return true;
    return false;
}

#endif /* KONTUR_SIMD_H */
