// std:math provides constants, roots, powers, trigonometry, rounding, min/max,
// interpolation, integer utilities, vectors, matrices and quaternions.
// The argument type selects the f64 or f32 overload where available.
//   d := math.sqrt(dx * dx + dy * dy)
//   a := math.clamp(&angle, -math.PI, math.PI)
//   mvp := math.perspective(math.radians(f32(60)), w / h, 0.1, 100) * math.look_at(&eye, {0, 0, 0}, {0, 1, 0})
package math

pub const PI = 3.141592653589793
pub const TAU = 6.283185307179586   // one full turn, 2 * PI
pub const E = 2.718281828459045

// Roots, powers and logarithms

pub fun sqrt(x: f64) -> f64 {
    return c_sqrt(x)
}

pub fun sqrt(x: f32) -> f32 {
    return c_sqrtf(x)
}

pub fun pow(x: f64, y: f64) -> f64 {
    return c_pow(x, y)
}

pub fun pow(x: f32, y: f32) -> f32 {
    return powf(x, y)
}

pub fun exp(x: f64) -> f64 {
    return c_exp(x)
}

pub fun exp(x: f32) -> f32 {
    return expf(x)
}

pub fun log(x: f64) -> f64 { // natural logarithm
    return c_log(x)
}

pub fun log(x: f32) -> f32 {
    return logf(x)
}

pub fun log2(x: f64) -> f64 {
    return c_log2(x)
}

pub fun log2(x: f32) -> f32 {
    return log2f(x)
}

pub fun log10(x: f64) -> f64 {
    return c_log10(x)
}

pub fun log10(x: f32) -> f32 {
    return log10f(x)
}

pub fun hypot(x: f64, y: f64) -> f64 { // sqrt(x*x + y*y) without intermediate overflow
    return c_hypot(x, y)
}

pub fun hypot(x: f32, y: f32) -> f32 {
    return hypotf(x, y)
}

pub fun cbrt(x: f64) -> f64 { // cube root, including for negative inputs
    return c_cbrt(x)
}

pub fun cbrt(x: f32) -> f32 {
    return cbrtf(x)
}

pub fun exp2(x: f64) -> f64 { // 2 raised to the power x
    return c_exp2(x)
}

pub fun exp2(x: f32) -> f32 {
    return exp2f(x)
}

// Trigonometry in radians

pub fun sin(x: f64) -> f64 {
    return c_sin(x)
}

pub fun sin(x: f32) -> f32 {
    return sinf(x)
}

pub fun cos(x: f64) -> f64 {
    return c_cos(x)
}

pub fun cos(x: f32) -> f32 {
    return cosf(x)
}

pub fun tan(x: f64) -> f64 {
    return c_tan(x)
}

pub fun tan(x: f32) -> f32 {
    return tanf(x)
}

pub fun asin(x: f64) -> f64 {
    return c_asin(x)
}

pub fun asin(x: f32) -> f32 {
    return asinf(x)
}

pub fun acos(x: f64) -> f64 {
    return c_acos(x)
}

pub fun acos(x: f32) -> f32 {
    return acosf(x)
}

pub fun atan(x: f64) -> f64 {
    return c_atan(x)
}

pub fun atan(x: f32) -> f32 {
    return atanf(x)
}

pub fun atan2(y: f64, x: f64) -> f64 { // angle of the point (x, y)
    return c_atan2(y, x)
}

pub fun atan2(y: f32, x: f32) -> f32 {
    return atan2f(y, x)
}

pub fun sinh(x: f64) -> f64 {
    return c_sinh(x)
}

pub fun sinh(x: f32) -> f32 {
    return sinhf(x)
}

pub fun cosh(x: f64) -> f64 {
    return c_cosh(x)
}

pub fun cosh(x: f32) -> f32 {
    return coshf(x)
}

pub fun tanh(x: f64) -> f64 {
    return c_tanh(x)
}

pub fun tanh(x: f32) -> f32 {
    return tanhf(x)
}

pub fun radians(degrees: f64) -> f64 {
    return degrees * (PI / 180)
}

pub fun radians(degrees: f32) -> f32 {
    return degrees * f32(PI / 180)
}

pub fun degrees(radians: f64) -> f64 {
    return radians * (180 / PI)
}

pub fun degrees(radians: f32) -> f32 {
    return radians * f32(180 / PI)
}

// Rounding

pub fun floor(x: f64) -> f64 { // round down, e.g. floor(-1.5) = -2
    return c_floor(x)
}

pub fun floor(x: f32) -> f32 {
    return floorf(x)
}

pub fun ceil(x: f64) -> f64 { // round up
    return c_ceil(x)
}

pub fun ceil(x: f32) -> f32 {
    return ceilf(x)
}

pub fun round(x: f64) -> f64 { // round to nearest, ties away from zero
    return c_round(x)
}

pub fun round(x: f32) -> f32 {
    return roundf(x)
}

pub fun trunc(x: f64) -> f64 { // discard the fractional part
    return c_trunc(x)
}

pub fun trunc(x: f32) -> f32 {
    return truncf(x)
}

pub fun fract(x: f64) -> f64 { // fractional part, e.g. fract(2.75) = 0.75
    return x - c_floor(x)
}

pub fun fract(x: f32) -> f32 {
    return x - floorf(x)
}

when build.os == "web" {
    // XCC's x - trunc(x / y) * y loses the remainder for large quotients.
    // Subtract powers of two times |y| so every subtraction is exact.
    fun web_mod(x, y: f64) -> f64 {
        if y == 0 || is_inf(x) || is_nan(x) || is_nan(y) {
            return from_bits(u64(0x7ff8000000000000))
        }
        rest := abs(x)
        unit := abs(y)
        if rest < unit {
            return x
        }
        step := unit
        for step <= rest - step {
            step += step
        }
        for {
            if rest >= step {
                rest -= step
            }
            if step == unit || rest == 0 {
                break
            }
            step *= 0.5
        }
        return x < 0 ? -rest : rest
    }
}

pub fun mod(x: f64, y: f64) -> f64 { // floating-point remainder
    when build.os == "web" {
        return web_mod(x, y)
    } else {
        return c_fmod(x, y)
    }
}

pub fun mod(x: f32, y: f32) -> f32 {
    when build.os == "web" {
        return f32(web_mod(f64(x), f64(y)))
    } else {
        return fmodf(x, y)
    }
}

// Numeric operations

pub fun min[T](a: &T, b: &T) -> T {
    return a < b ? a : b
}

pub fun max[T](a: &T, b: &T) -> T {
    return a > b ? a : b
}

pub fun abs[T](x: &T) -> T {
    // Unary negation widens f16 to f32.
    return x < 0 ? T(-x) : x
}

pub fun sign[T](x: &T) -> T {
    // Unsigned types never take the negative branch.
    return x > 0 ? 1 : x < 0 ? T(-int(1)) : 0
}

pub fun clamp[T](x: &T, lo: &T, hi: &T) -> T {
    return x < lo ? lo : x > hi ? hi : x
}

// Interpolate from a at t = 0 to b at t = 1. The midpoint is at t = 0.5.
pub fun lerp[T](a: &T, b: &T, t: &T) -> T = interpolate(a, b, t)

// Separate dispatch keeps explicit lerp[T] calls working.
fun interpolate[T](a, b, t: &T) -> T {
    if t == 0 {
        return a
    }
    if t == 1 {
        return b
    }
    // With opposite signs, b - a may overflow even at the midpoint.
    if t > 0 && t < 1 && (a < 0) != (b < 0) {
        return a * (1 - t) + b * t
    }
    return a + (b - a) * t
}

// SIMD comparisons produce masks. Matrix weights use matrix multiplication.
fun interpolate(a, b, t: simd f32[4]) -> simd f32[4] {
    weight := splat(f32(1))
    value := a * (weight - t) + b * t
    return k_simd_f32x4_select(t == splat(f32(0)), a, k_simd_f32x4_select(t == weight, b, value))
}

fun interpolate(a, b, t: simd f64[2]) -> simd f64[2] {
    weight := splat(f64(1))
    value := a * (weight - t) + b * t
    return k_simd_f64x2_select(t == splat(f64(0)), a, k_simd_f64x2_select(t == weight, b, value))
}

// Select endpoints before subtracting, including mixed lanes. Even an
// unused difference such as INT_MIN - INT_MAX traps in checked builds.
fun interpolate(a, b, t: simd i32[4]) -> simd i32[4] {
    start := k_simd_i32x4_select(t == splat(i32(1)), b, a)
    end := k_simd_i32x4_select(t == splat(i32(0)), a, b)
    return start + (end - start) * t
}

fun interpolate(a, b, t: simd u32[4]) -> simd u32[4] {
    start := k_simd_u32x4_select(t == splat(u32(1)), b, a)
    end := k_simd_u32x4_select(t == splat(u32(0)), a, b)
    return start + (end - start) * t
}

fun interpolate(a, b, t: simd u64[2]) -> simd u64[2] {
    start := k_simd_u64x2_select(t == splat(u64(1)), b, a)
    end := k_simd_u64x2_select(t == splat(u64(0)), a, b)
    return start + (end - start) * t
}

// Matrix and quaternion weights multiply on the right. Their endpoint
// weights are the zero and identity elements, not a scalar per component.
fun interpolate(a, b, t: &mat2) -> mat2 {
    if t == mat2{} {
        return a
    }
    if t == mat2{{1, 0}, {0, 1}} {
        return b
    }
    return a + (b - a) * t
}

fun interpolate(a, b, t: &mat3) -> mat3 {
    if t == mat3{} {
        return a
    }
    if t == identity3() {
        return b
    }
    return a + (b - a) * t
}

fun interpolate(a, b, t: &mat4) -> mat4 {
    if t == mat4{} {
        return a
    }
    if t == identity4() {
        return b
    }
    return a + (b - a) * t
}

fun interpolate(a, b, t: &quat) -> quat {
    if t == quat{} {
        return a
    }
    if t == identity_quat() {
        return b
    }
    return a + (b - a) * t
}

fun interpolate(a, b, t: &ivec2) -> ivec2 {
    return ivec2{interpolate(a.x, b.x, t.x), interpolate(a.y, b.y, t.y)}
}

fun interpolate(a, b, t: &ivec3) -> ivec3 {
    return ivec3{interpolate(a.x, b.x, t.x), interpolate(a.y, b.y, t.y), interpolate(a.z, b.z, t.z)}
}

fun interpolate(a, b, t: &ivec4) -> ivec4 {
    return ivec4{interpolate(a.x, b.x, t.x), interpolate(a.y, b.y, t.y), interpolate(a.z, b.z, t.z), interpolate(a.w, b.w, t.w)}
}

fun interpolate(a, b, t: &vec2) -> vec2 {
    return vec2{interpolate(a.x, b.x, t.x), interpolate(a.y, b.y, t.y)}
}

fun interpolate(a, b, t: &vec3) -> vec3 {
    return vec3{interpolate(a.x, b.x, t.x), interpolate(a.y, b.y, t.y), interpolate(a.z, b.z, t.z)}
}

fun interpolate(a, b, t: &vec4) -> vec4 {
    return vec4{interpolate(a.x, b.x, t.x), interpolate(a.y, b.y, t.y), interpolate(a.z, b.z, t.z), interpolate(a.w, b.w, t.w)}
}

// Interpolation and angles

// Inverse of lerp. Return the position of v between a (0) and b (1).
pub fun inverse_lerp(a: f64, b: f64, v: f64) -> f64 {
    if a == b {
        return 0
    }
    width := b - a
    offset := v - a
    if is_inf(width) || is_inf(offset) {
        return (v * 0.5 - a * 0.5) / (b * 0.5 - a * 0.5)
    }
    return offset / width
}

pub fun inverse_lerp(a: f32, b: f32, v: f32) -> f32 {
    return a == b ? 0 : f32((f64(v) - f64(a)) / (f64(b) - f64(a)))
}

// Map [a1, b1] to [a2, b2]. For example, remap(5, 0, 10, 100, 200) = 150.
pub fun remap(v: f64, a1: f64, b1: f64, a2: f64, b2: f64) -> f64 {
    return lerp(a2, b2, inverse_lerp(a1, b1, v))
}

pub fun remap(v: f32, a1: f32, b1: f32, a2: f32, b2: f32) -> f32 {
    return lerp(a2, b2, inverse_lerp(a1, b1, v))
}

// Clamp to [0, 1].
pub fun saturate(x: f64) -> f64 {
    return clamp(x, 0, 1)
}

pub fun saturate(x: f32) -> f32 {
    return clamp(x, 0, 1)
}

// Return 0 below the edge and 1 at or above it, as in shaders.
pub fun step(edge: f64, x: f64) -> f64 {
    return x < edge ? 0 : 1
}

pub fun step(edge: f32, x: f32) -> f32 {
    return x < edge ? 0 : 1
}

// Blend from 0 at x <= e0 to 1 at x >= e1. smootherstep is flatter near the edges.
pub fun smoothstep(e0: f64, e1: f64, x: f64) -> f64 {
    t := saturate(inverse_lerp(e0, e1, x))
    return t * t * (3 - 2 * t)
}

pub fun smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    t := saturate(inverse_lerp(e0, e1, x))
    return t * t * (3 - 2 * t)
}

// Evaluate the polynomial on the half closest to zero. For the other half,
// use P(t) = 1 - P(1 - t) to avoid subtracting large, nearly equal terms.
fun smoother_weight(t: f64) -> f64 {
    u := t > 0.5 ? 1 - t : t
    value := u * u * u * (u * (u * 6 - 15) + 10)
    return t > 0.5 ? 1 - value : value
}

pub fun smootherstep(e0: f64, e1: f64, x: f64) -> f64 {
    return smoother_weight(saturate(inverse_lerp(e0, e1, x)))
}

pub fun smootherstep(e0: f32, e1: f32, x: f32) -> f32 {
    return f32(smoother_weight(f64(saturate(inverse_lerp(e0, e1, x)))))
}

// Move at most step toward the target without overshooting.
pub fun move_toward(from: f64, to: f64, step: f64) -> f64 {
    if abs(to - from) <= step {
        return to
    }
    return from + sign(to - from) * step
}

pub fun move_toward(from: f32, to: f32, step: f32) -> f32 {
    if abs(to - from) <= step {
        return to
    }
    return from + sign(to - from) * step
}

// Wrap into [lo, hi). For example, wrap(370, 0, 360) = 10 and wrap(-1, 0, 360) = 359.
pub fun wrap(x: f64, lo: f64, hi: f64) -> f64 {
    return lo > hi ? -wrap_forward(-x, -lo, -hi) : wrap_forward(x, lo, hi)
}

pub fun wrap(x: f32, lo: f32, hi: f32) -> f32 {
    return lo > hi ? -wrap_forward(-x, -lo, -hi) : wrap_forward(x, lo, hi)
}

fun wrap_forward[T](x, lo, hi: T) -> T {
    if lo == hi || x == hi {
        return lo
    }
    if x >= lo && x < hi {
        return x
    }
    period := hi - lo
    if is_inf(f64(period)) {
        // The interval is wider than any finite |x|. One adjustment suffices.
        value := x < lo ? hi - (lo - x) : lo + (x - hi)
        return value >= hi || value < lo ? lo : value
    }
    // Most inputs are at most one period outside the interval.
    once := x < lo ? x + period : x - period
    // Rounding onto lo can hide a value just below the boundary.
    if once > lo && once < hi {
        return once
    }
    // Take remainders first. Subtracting lo from x can lose low bits
    // or overflow even when the period itself is finite.
    rest := mod(x, period)
    if rest >= lo && rest < hi {
        return rest
    }
    origin := mod(lo, period)
    if rest < 0 && origin > 0 {
        rest += period
    } else if rest > 0 && origin < 0 {
        rest -= period
    }
    shift := rest - origin
    value := shift < 0 ? hi + shift : lo + shift
    // Rounding can produce hi exactly. That boundary belongs to the next period.
    return value >= hi || value < lo ? lo : value
}

// Shortest signed turn from a to b in radians, in [-PI, PI]. For example, angle_diff(0.1, 6.2) < 0.
pub fun angle_diff(a: f64, b: f64) -> f64 {
    turn := b - a
    if is_inf(f64(turn)) {
        turn = mod(b, TAU) - mod(a, TAU)
    }
    return wrap(turn, -PI, PI)
}

pub fun angle_diff(a: f32, b: f32) -> f32 {
    turn := b - a
    if is_inf(f64(turn)) {
        turn = mod(b, f32(TAU)) - mod(a, f32(TAU))
    }
    return wrap(turn, -f32(PI), f32(PI))
}

// Interpolate from angle a to b along the shortest arc for t in [0, 1].
pub fun lerp_angle(a: f64, b: f64, t: f64) -> f64 {
    return t == 0 ? a : a + angle_diff(a, b) * t
}

pub fun lerp_angle(a: f32, b: f32, t: f32) -> f32 {
    return t == 0 ? a : a + angle_diff(a, b) * t
}

// Approximately equal if |a - b| <= eps.
pub fun approx(a: f64, b: f64, eps: f64) -> bool {
    return abs(a - b) <= eps
}

pub fun approx(a: f32, b: f32, eps: f32) -> bool {
    return abs(a - b) <= eps
}

// Integers

// Greatest common divisor and least common multiple. Both return 0 for (0, 0).
pub fun gcd(a: int, b: int) -> int {
    // The magnitude of the smallest int may overflow even when the GCD fits.
    x := a
    y := b
    for y != 0 {
        if y == -1 || y == 1 {
            return 1
        }
        t := x % y
        x = y
        y = t
    }
    return abs(x)
}

pub fun lcm(a: int, b: int) -> int {
    return a == 0 || b == 0 ? 0 : abs(a / gcd(a, b) * b)
}

// Floor division and remainder with the divisor's sign. floor_div(-7, 2) = -4, floor_mod(-7, 2) = 1.
// Use floor_mod(i - 1, n) for circular indexing.
pub fun floor_div(a: int, b: int) -> int {
    q := a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
}

pub fun floor_mod(a: int, b: int) -> int {
    r := a % b
    return (r != 0 && (r < 0) != (b < 0)) ? r + b : r
}

// Integer exponentiation for n >= 0, e.g. ipow(3, 4) = 81. As with integer multiplication,
// overflow panics in debug builds and retains the low 64 bits in release builds.
pub fun ipow(x: int, n: int) -> int {
    r := 1
    b := x
    e := n
    for e > 0 {
        if e % 2 == 1 {
            r *= b
        }
        e /= 2
        if e > 0 {
            b *= b
        }
    }
    return r
}

// Floor of the square root, e.g. isqrt(17) = 4.
pub fun isqrt(n: int) -> int {
    if n < 2 {
        return n < 0 ? 0 : n
    }
    x := int(c_sqrt(f64(n)))
    // Compare using division because squaring the next candidate may overflow.
    for x > n / x {
        x -= 1
    }
    for x + 1 <= n / (x + 1) {
        x += 1
    }
    return x
}

// Power-of-two test and ceiling. next_pow2(100) = 128, and both 0 and 1 map to 1.
pub fun is_pow2(x: int) -> bool {
    return x > 0 && (x & (x - 1)) == 0
}

// For x > 2^62 the positive result exceeds the range of int in every build mode.
pub fun next_pow2(x: int) -> int {
    if x > 4611686018427387904 {
        panic("math.next_pow2: результат не помещается в int")
    }
    p := 1
    for p < x {
        p *= 2
    }
    return p
}

// Vectors (vec2, vec3, vec4)

pub fun dot(a: &vec2, b: &vec2) -> f32 {
    return a.x * b.x + a.y * b.y
}

pub fun dot(a: &vec3, b: &vec3) -> f32 {
    return a.x * b.x + a.y * b.y + a.z * b.z
}

pub fun dot(a: &vec4, b: &vec4) -> f32 {
    return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
}

fun largest_axis(v: &vec2) -> f32 = max(abs(v.x), abs(v.y))

fun largest_axis(v: &vec3) -> f32 = max(max(abs(v.x), abs(v.y)), abs(v.z))

fun largest_axis(v: &vec4) -> f32 = max(max(abs(v.x), abs(v.y)), max(abs(v.z), abs(v.w)))

fun largest_axis(v: &quat) -> f32 = max(max(abs(v.x), abs(v.y)), max(abs(v.z), abs(v.w)))

// Outside the normal f32 range, rescale the largest component to unit magnitude.
fun rescale_square(square: f32) -> bool = square < 1.17549435e-38 || square > 3.4028234663852886e38

fun vector_length[T](v: &T) -> f32 {
    square := dot(v, v)
    if !rescale_square(square) {
        return sqrtf(square)
    }
    size := largest_axis(v)
    if size == 0 || is_inf(f64(size)) {
        return size
    }
    u := v / size
    return size * sqrtf(dot(u, u))
}

// Use length_squared for distance comparisons to skip the square root.
pub fun length(v: &vec2) -> f32 = vector_length(v)

pub fun length(v: &vec3) -> f32 = vector_length(v)

pub fun length(v: &vec4) -> f32 = vector_length(v)

pub fun length_squared(v: &vec2) -> f32 {
    return dot(v, v)
}

pub fun length_squared(v: &vec3) -> f32 {
    return dot(v, v)
}

pub fun length_squared(v: &vec4) -> f32 {
    return dot(v, v)
}

pub fun distance(a: &vec2, b: &vec2) -> f32 {
    return length(a - b)
}

pub fun distance(a: &vec3, b: &vec3) -> f32 {
    return length(a - b)
}

pub fun distance_squared(a: &vec2, b: &vec2) -> f32 {
    return length_squared(a - b)
}

pub fun distance_squared(a: &vec3, b: &vec3) -> f32 {
    return length_squared(a - b)
}

fun unit_vector[T](v, zero: &T) -> T {
    square := dot(v, v)
    if !rescale_square(square) {
        return v / sqrtf(square)
    }
    size := largest_axis(v)
    if size == 0 {
        return zero
    }
    // The length at the original scale may exceed the range of f32.
    u := v / size
    return u / sqrtf(dot(u, u))
}

// Return a unit vector in the same direction. The zero vector stays zero.
pub fun normalize(v: &vec2) -> vec2 = unit_vector(v, v)

pub fun normalize(v: &vec3) -> vec3 = unit_vector(v, v)

pub fun normalize(v: &vec4) -> vec4 = unit_vector(v, v)

// Right-handed cross product. For vec2 the scalar result is positive when b lies to the left of a.
pub fun cross(a: &vec3, b: &vec3) -> vec3 {
    return vec3{
        a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x
    }
}

pub fun cross(a: &vec2, b: &vec2) -> f32 {
    return a.x * b.y - a.y * b.x
}

// Perpendicular in the plane, rotated 90 degrees counterclockwise.
pub fun perp(v: &vec2) -> vec2 {
    return vec2{
        -v.y, v.x
    }
}

// Products of finite f32 components and squared lengths fit in f64.
// Keep the scale factor wide until it has been applied to each component.
fun wide_dot(a, b: &vec2) -> f64 = f64(a.x) * f64(b.x) + f64(a.y) * f64(b.y)

fun wide_dot(a, b: &vec3) -> f64 = f64(a.x) * f64(b.x) + f64(a.y) * f64(b.y) + f64(a.z) * f64(b.z)

// Reflect off a surface with unit normal n, like a ball bouncing off a wall.
pub fun reflect(v: &vec2, n: &vec2) -> vec2 {
    k := 2 * wide_dot(v, n)
    return vec2{f32(f64(v.x) - f64(n.x) * k), f32(f64(v.y) - f64(n.y) * k)}
}

pub fun reflect(v: &vec3, n: &vec3) -> vec3 {
    k := 2 * wide_dot(v, n)
    return vec3{f32(f64(v.x) - f64(n.x) * k), f32(f64(v.y) - f64(n.y) * k), f32(f64(v.z) - f64(n.z) * k)}
}

// Component of a along b.
pub fun project(a: &vec2, b: &vec2) -> vec2 {
    d := wide_dot(b, b)
    if d == 0 {
        return vec2{}
    }
    k := wide_dot(a, b) / d
    return vec2{f32(f64(b.x) * k), f32(f64(b.y) * k)}
}

pub fun project(a: &vec3, b: &vec3) -> vec3 {
    d := wide_dot(b, b)
    if d == 0 {
        return vec3{}
    }
    k := wide_dot(a, b) / d
    return vec3{f32(f64(b.x) * k), f32(f64(b.y) * k), f32(f64(b.z) * k)}
}

// Angle between the vectors in radians, in [0, PI].
fun vector_angle[T](a, b: &T) -> f32 {
    d := sqrt(wide_dot(a, a) * wide_dot(b, b))
    return d == 0 ? 0 : f32(acos(clamp(wide_dot(a, b) / d, -1, 1)))
}

pub fun angle_between(a: &vec2, b: &vec2) -> f32 = vector_angle(a, b)

pub fun angle_between(a: &vec3, b: &vec3) -> f32 = vector_angle(a, b)

// Move at most step toward the target. When even the distance overflows,
// a quarter-scale difference fits for both two and three dimensions.
fun vector_step[T](from, to: &T, step: f32) -> T {
    d := to - from
    n := length(d)
    if is_inf(f64(n)) {
        d = to * f32(0.25) - from * f32(0.25)
        n = length(d)
    } else if n <= step || n == 0 {
        return to
    }
    return from + d / n * step
}

pub fun move_toward(from: &vec2, to: &vec2, step: f32) -> vec2 = vector_step(from, to, step)

pub fun move_toward(from: &vec3, to: &vec3, step: f32) -> vec3 = vector_step(from, to, step)

// Component-wise minimum, maximum, absolute value, floor, ceiling and clamp.
pub fun min(a: &vec2, b: &vec2) -> vec2 {
    return vec2{
        min(a.x, b.x), min(a.y, b.y)
    }
}

pub fun min(a: &vec3, b: &vec3) -> vec3 {
    return vec3{
        min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)
    }
}

pub fun min(a: &vec4, b: &vec4) -> vec4 {
    return vec4{
        min(a.x, b.x), min(a.y, b.y), min(a.z, b.z), min(a.w, b.w)
    }
}

pub fun max(a: &vec2, b: &vec2) -> vec2 {
    return vec2{
        max(a.x, b.x), max(a.y, b.y)
    }
}

pub fun max(a: &vec3, b: &vec3) -> vec3 {
    return vec3{
        max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)
    }
}

pub fun max(a: &vec4, b: &vec4) -> vec4 {
    return vec4{
        max(a.x, b.x), max(a.y, b.y), max(a.z, b.z), max(a.w, b.w)
    }
}

pub fun abs(v: &vec2) -> vec2 {
    return vec2{
        abs(v.x), abs(v.y)
    }
}

pub fun abs(v: &vec3) -> vec3 {
    return vec3{
        abs(v.x), abs(v.y), abs(v.z)
    }
}

pub fun abs(v: &vec4) -> vec4 {
    return vec4{
        abs(v.x), abs(v.y), abs(v.z), abs(v.w)
    }
}

pub fun floor(v: &vec2) -> vec2 {
    return vec2{
        floorf(v.x), floorf(v.y)
    }
}

pub fun floor(v: &vec3) -> vec3 {
    return vec3{
        floorf(v.x), floorf(v.y), floorf(v.z)
    }
}

pub fun ceil(v: &vec2) -> vec2 {
    return vec2{
        ceilf(v.x), ceilf(v.y)
    }
}

pub fun ceil(v: &vec3) -> vec3 {
    return vec3{
        ceilf(v.x), ceilf(v.y), ceilf(v.z)
    }
}

pub fun round(v: &vec2) -> vec2 {
    return vec2{
        roundf(v.x), roundf(v.y)
    }
}

pub fun round(v: &vec3) -> vec3 {
    return vec3{
        roundf(v.x), roundf(v.y), roundf(v.z)
    }
}

pub fun clamp(v: &vec2, lo: &vec2, hi: &vec2) -> vec2 {
    return vec2{
        clamp(v.x, lo.x, hi.x), clamp(v.y, lo.y, hi.y)
    }
}

pub fun clamp(v: &vec3, lo: &vec3, hi: &vec3) -> vec3 {
    return vec3{
        clamp(v.x, lo.x, hi.x), clamp(v.y, lo.y, hi.y), clamp(v.z, lo.z, hi.z)
    }
}

pub fun clamp(v: &vec4, lo: &vec4, hi: &vec4) -> vec4 {
    return vec4{
        clamp(v.x, lo.x, hi.x), clamp(v.y, lo.y, hi.y), clamp(v.z, lo.z, hi.z), clamp(v.w, lo.w, hi.w)
    }
}

// Interpolate from a at t = 0 to b at t = 1.
pub fun lerp(a: &vec2, b: &vec2, t: f32) -> vec2 {
    return vec2{interpolate(a.x, b.x, t), interpolate(a.y, b.y, t)}
}

pub fun lerp(a: &vec3, b: &vec3, t: f32) -> vec3 {
    return vec3{interpolate(a.x, b.x, t), interpolate(a.y, b.y, t), interpolate(a.z, b.z, t)}
}

pub fun lerp(a: &vec4, b: &vec4, t: f32) -> vec4 {
    return vec4{interpolate(a.x, b.x, t), interpolate(a.y, b.y, t), interpolate(a.z, b.z, t), interpolate(a.w, b.w, t)}
}

// Vector angle from the x-axis in radians and a unit vector at that angle.
pub fun angle(v: &vec2) -> f32 {
    return atan2f(v.y, v.x)
}

pub fun from_angle(a: f32) -> vec2 {
    return vec2{
        cosf(a), sinf(a)
    }
}

// Rotate counterclockwise by the given angle in radians.
pub fun rotate(v: &vec2, a: f32) -> vec2 {
    c := cosf(a)
    s := sinf(a)
    return vec2{
        v.x * c - v.y * s, v.x * s + v.y * c
    }
}

// Explicit 128-bit vectors with lane-wise arithmetic and u32[4] or u64[2] masks.

// min, max, abs and clamp follow scalar rules for NaN and signed zero.

pub fun splat(x: f32) -> simd f32[4] {
    return k_simd_f32x4_splat(x)
}

pub fun min(a: simd f32[4], b: simd f32[4]) -> simd f32[4] {
    return k_simd_f32x4_min(a, b)
}

pub fun max(a: simd f32[4], b: simd f32[4]) -> simd f32[4] {
    return k_simd_f32x4_max(a, b)
}

pub fun abs(x: simd f32[4]) -> simd f32[4] {
    return k_simd_f32x4_abs(x)
}

pub fun clamp(x: simd f32[4], lo: simd f32[4], hi: simd f32[4]) -> simd f32[4] {
    return k_simd_f32x4_clamp(x, lo, hi)
}

pub fun select(a: simd f32[4], b: simd f32[4], mask: simd u32[4]) -> simd f32[4] {
    return k_simd_f32x4_select(mask, a, b)
}

pub fun shuffle(x: simd f32[4], indices: simd u32[4]) -> simd f32[4] {
    return k_simd_f32x4_shuffle(x, indices)
}

pub fun sqrt(x: simd f32[4]) -> simd f32[4] {
    return k_simd_f32x4_sqrt(x)
}

pub fun splat(x: f64) -> simd f64[2] {
    return k_simd_f64x2_splat(x)
}

pub fun min(a: simd f64[2], b: simd f64[2]) -> simd f64[2] {
    return k_simd_f64x2_min(a, b)
}

pub fun max(a: simd f64[2], b: simd f64[2]) -> simd f64[2] {
    return k_simd_f64x2_max(a, b)
}

pub fun abs(x: simd f64[2]) -> simd f64[2] {
    return k_simd_f64x2_abs(x)
}

pub fun clamp(x: simd f64[2], lo: simd f64[2], hi: simd f64[2]) -> simd f64[2] {
    return k_simd_f64x2_clamp(x, lo, hi)
}

pub fun select(a: simd f64[2], b: simd f64[2], mask: simd u64[2]) -> simd f64[2] {
    return k_simd_f64x2_select(mask, a, b)
}

pub fun shuffle(x: simd f64[2], indices: simd u64[2]) -> simd f64[2] {
    return k_simd_f64x2_shuffle(x, indices)
}

pub fun sqrt(x: simd f64[2]) -> simd f64[2] {
    return k_simd_f64x2_sqrt(x)
}

pub fun splat(x: i32) -> simd i32[4] {
    return k_simd_i32x4_splat(x)
}

pub fun min(a: simd i32[4], b: simd i32[4]) -> simd i32[4] {
    return k_simd_i32x4_min(a, b)
}

pub fun max(a: simd i32[4], b: simd i32[4]) -> simd i32[4] {
    return k_simd_i32x4_max(a, b)
}

pub fun abs(x: simd i32[4]) -> simd i32[4] {
    return k_simd_i32x4_abs(x)
}

pub fun clamp(x: simd i32[4], lo: simd i32[4], hi: simd i32[4]) -> simd i32[4] {
    return k_simd_i32x4_clamp(x, lo, hi)
}

pub fun select(a: simd i32[4], b: simd i32[4], mask: simd u32[4]) -> simd i32[4] {
    return k_simd_i32x4_select(mask, a, b)
}

pub fun shuffle(x: simd i32[4], indices: simd u32[4]) -> simd i32[4] {
    return k_simd_i32x4_shuffle(x, indices)
}

pub fun splat(x: u32) -> simd u32[4] {
    return k_simd_u32x4_splat(x)
}

pub fun min(a: simd u32[4], b: simd u32[4]) -> simd u32[4] {
    return k_simd_u32x4_min(a, b)
}

pub fun max(a: simd u32[4], b: simd u32[4]) -> simd u32[4] {
    return k_simd_u32x4_max(a, b)
}

pub fun abs(x: simd u32[4]) -> simd u32[4] {
    return k_simd_u32x4_abs(x)
}

pub fun clamp(x: simd u32[4], lo: simd u32[4], hi: simd u32[4]) -> simd u32[4] {
    return k_simd_u32x4_clamp(x, lo, hi)
}

pub fun select(a: simd u32[4], b: simd u32[4], mask: simd u32[4]) -> simd u32[4] {
    return k_simd_u32x4_select(mask, a, b)
}

pub fun shuffle(x: simd u32[4], indices: simd u32[4]) -> simd u32[4] {
    return k_simd_u32x4_shuffle(x, indices)
}

pub fun splat(x: u64) -> simd u64[2] {
    return k_simd_u64x2_splat(x)
}

pub fun min(a: simd u64[2], b: simd u64[2]) -> simd u64[2] {
    return k_simd_u64x2_min(a, b)
}

pub fun max(a: simd u64[2], b: simd u64[2]) -> simd u64[2] {
    return k_simd_u64x2_max(a, b)
}

pub fun abs(x: simd u64[2]) -> simd u64[2] {
    return k_simd_u64x2_abs(x)
}

pub fun clamp(x: simd u64[2], lo: simd u64[2], hi: simd u64[2]) -> simd u64[2] {
    return k_simd_u64x2_clamp(x, lo, hi)
}

pub fun select(a: simd u64[2], b: simd u64[2], mask: simd u64[2]) -> simd u64[2] {
    return k_simd_u64x2_select(mask, a, b)
}

pub fun shuffle(x: simd u64[2], indices: simd u64[2]) -> simd u64[2] {
    return k_simd_u64x2_shuffle(x, indices)
}

pub fun all(mask: simd u32[4]) -> bool {
    return k_simd_u32x4_all(mask)
}

pub fun any(mask: simd u32[4]) -> bool {
    return k_simd_u32x4_any(mask)
}

pub fun all(mask: simd u64[2]) -> bool {
    return k_simd_u64x2_all(mask)
}

pub fun any(mask: simd u64[2]) -> bool {
    return k_simd_u64x2_any(mask)
}

// Matrices (mat3, mat4) and quaternions (quat)
// Column-major storage matches GL, bgfx, GLM and Odin matrices. m.x is the first column,
// m[i] is column i, and m[i][j] is row j in that column. Pass matrices directly to shaders.
// m * v transforms v. The product a * b applies b first, then a. A right-handed camera
// looks along -z. Depth ranges from 0 to 1 on Vulkan, Metal, D3D and GL with clip control.

pub fun identity3() -> mat3 {
    return mat3{
        {
            1, 0, 0
        }, {0, 1, 0}, {0, 0, 1}
    }
}

pub fun identity4() -> mat4 {
    return mat4{
        {
            1, 0, 0, 0
        }, {0, 1, 0, 0}, {0, 0, 1, 0}, {0, 0, 0, 1}
    }
}

// Identity rotation.
pub fun identity_quat() -> quat {
    return quat{
        0, 0, 0, 1
    }
}

pub fun transpose(m: &mat3) -> mat3 {
    return mat3{
        {
            m.x.x, m.y.x, m.z.x
        }, {m.x.y, m.y.y, m.z.y}, {m.x.z, m.y.z, m.z.z}
    }
}

pub fun transpose(m: &mat4) -> mat4 {
    return mat4{
        {
            m.x.x, m.y.x, m.z.x, m.w.x
        }, {m.x.y, m.y.y, m.z.y, m.w.y}, {m.x.z, m.y.z, m.z.z, m.w.z}, {m.x.w, m.y.w, m.z.w, m.w.w}
    }
}

pub fun determinant(m: &mat3) -> f32 {
    return dot(m.x, cross(m.y, m.z))
}

pub fun determinant(m: &mat4) -> f32 {
    a := m.x
    b := m.y
    c := m.z
    d := m.w
    s0 := a.x * b.y - b.x * a.y
    s1 := a.x * b.z - b.x * a.z
    s2 := a.x * b.w - b.x * a.w
    s3 := a.y * b.z - b.y * a.z
    s4 := a.y * b.w - b.y * a.w
    s5 := a.z * b.w - b.z * a.w
    c5 := c.z * d.w - d.z * c.w
    c4 := c.y * d.w - d.y * c.w
    c3 := c.y * d.z - d.y * c.z
    c2 := c.x * d.w - d.x * c.w
    c1 := c.x * d.z - d.x * c.z
    c0 := c.x * d.y - d.x * c.y
    return s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0
}

// m * inverse(m) is the identity. A singular matrix has determinant zero and returns none.
//   inv := math.inverse(&m) or math.identity4()
pub fun inverse(m: &mat3) -> mat3? {
    d := determinant(m)
    if d == 0 {
        return none
    }
    return transpose(mat3{cross(m.y, m.z) / d, cross(m.z, m.x) / d, cross(m.x, m.y) / d})
}

pub fun inverse(m: &mat4) -> mat4? {
    // Cofactors and the determinant can exceed f32 in either direction
    // while every entry of both the matrix and its inverse still fits.
    a := m.x
    b := m.y
    c := m.z
    d := m.w
    s0 := f64(a.x) * f64(b.y) - f64(b.x) * f64(a.y)
    s1 := f64(a.x) * f64(b.z) - f64(b.x) * f64(a.z)
    s2 := f64(a.x) * f64(b.w) - f64(b.x) * f64(a.w)
    s3 := f64(a.y) * f64(b.z) - f64(b.y) * f64(a.z)
    s4 := f64(a.y) * f64(b.w) - f64(b.y) * f64(a.w)
    s5 := f64(a.z) * f64(b.w) - f64(b.z) * f64(a.w)
    c5 := f64(c.z) * f64(d.w) - f64(d.z) * f64(c.w)
    c4 := f64(c.y) * f64(d.w) - f64(d.y) * f64(c.w)
    c3 := f64(c.y) * f64(d.z) - f64(d.y) * f64(c.z)
    c2 := f64(c.x) * f64(d.w) - f64(d.x) * f64(c.w)
    c1 := f64(c.x) * f64(d.z) - f64(d.x) * f64(c.z)
    c0 := f64(c.x) * f64(d.y) - f64(d.x) * f64(c.y)
    det := s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0
    if det == 0 {
        return none
    }
    k := 1 / det
    return mat4{
        {
            f32((f64(b.y) * c5 - f64(b.z) * c4 + f64(b.w) * c3) * k), f32((-f64(a.y) * c5 + f64(a.z) * c4 - f64(a.w) * c3) * k), f32((f64(d.y) * s5 - f64(d.z) * s4 + f64(d.w) * s3) * k), f32((-f64(c.y) * s5 + f64(c.z) * s4 - f64(c.w) * s3) * k)
        },
        {
            f32((-f64(b.x) * c5 + f64(b.z) * c2 - f64(b.w) * c1) * k), f32((f64(a.x) * c5 - f64(a.z) * c2 + f64(a.w) * c1) * k), f32((-f64(d.x) * s5 + f64(d.z) * s2 - f64(d.w) * s1) * k), f32((f64(c.x) * s5 - f64(c.z) * s2 + f64(c.w) * s1) * k)
        },
        {
            f32((f64(b.x) * c4 - f64(b.y) * c2 + f64(b.w) * c0) * k), f32((-f64(a.x) * c4 + f64(a.y) * c2 - f64(a.w) * c0) * k), f32((f64(d.x) * s4 - f64(d.y) * s2 + f64(d.w) * s0) * k), f32((-f64(c.x) * s4 + f64(c.y) * s2 - f64(c.w) * s0) * k)
        },
        {
            f32((-f64(b.x) * c3 + f64(b.y) * c1 - f64(b.z) * c0) * k), f32((f64(a.x) * c3 - f64(a.y) * c1 + f64(a.z) * c0) * k), f32((-f64(d.x) * s3 + f64(d.y) * s1 - f64(d.z) * s0) * k), f32((f64(c.x) * s3 - f64(c.y) * s1 + f64(c.z) * s0) * k)
        }
    }
}

// Translate, scale and rotate in radians, counterclockwise as seen from the tip of the axis.
pub fun translate(t: &vec3) -> mat4 {
    return mat4{
        {
            1, 0, 0, 0
        }, {0, 1, 0, 0}, {0, 0, 1, 0}, {t.x, t.y, t.z, 1}
    }
}

pub fun scale(s: &vec3) -> mat4 {
    return mat4{
        {
            s.x, 0, 0, 0
        }, {0, s.y, 0, 0}, {0, 0, s.z, 0}, {0, 0, 0, 1}
    }
}

pub fun rotation_x(a: f32) -> mat4 {
    c := cosf(a)
    s := sinf(a)
    return mat4{
        {
            1, 0, 0, 0
        }, {0, c, s, 0}, {0, -s, c, 0}, {0, 0, 0, 1}
    }
}

pub fun rotation_y(a: f32) -> mat4 {
    c := cosf(a)
    s := sinf(a)
    return mat4{
        {
            c, 0, -s, 0
        }, {0, 1, 0, 0}, {s, 0, c, 0}, {0, 0, 0, 1}
    }
}

pub fun rotation_z(a: f32) -> mat4 {
    c := cosf(a)
    s := sinf(a)
    return mat4{
        {
            c, s, 0, 0
        }, {-s, c, 0, 0}, {0, 0, 1, 0}, {0, 0, 0, 1}
    }
}

// Rotate about an axis of any length or use the rotation stored in a quaternion.
pub fun rotation(axis: &vec3, angle: f32) -> mat4 {
    return rotation(axis_angle(axis, angle))
}

pub fun rotation(q: &quat) -> mat4 {
    xx := q.x * q.x
    yy := q.y * q.y
    zz := q.z * q.z
    xy := q.x * q.y
    xz := q.x * q.z
    yz := q.y * q.z
    wx := q.w * q.x
    wy := q.w * q.y
    wz := q.w * q.z
    return mat4{
        {
            1 - 2 * (yy + zz), 2 * (xy + wz), 2 * (xz - wy), 0
        },
        {
            2 * (xy - wz), 1 - 2 * (xx + zz), 2 * (yz + wx), 0
        },
        {
            2 * (xz + wy), 2 * (yz - wx), 1 - 2 * (xx + yy), 0
        },
        {
            0, 0, 0, 1
        }
    }
}

// Combine a scene node's transforms as in glTF. Apply translate(t) * rotation(r) * scale(s).
pub fun trs(t: &vec3, r: &quat, s: &vec3) -> mat4 {
    m := rotation(r)
    return mat4{
        m.x * s.x, m.y * s.y, m.z * s.z, {t.x, t.y, t.z, 1}
    }
}

// Place the camera at eye facing target. The up vector is usually {0, 1, 0}.
pub fun look_at(eye: &vec3, target: &vec3, up: &vec3) -> mat4 {
    f := normalize(target - eye)
    s := normalize(cross(f, up))
    u := cross(s, f)
    return mat4{
        {
            s.x, u.x, -f.x, 0
        }, {s.y, u.y, -f.y, 0}, {s.z, u.z, -f.z, 0}, {-dot(s, eye), -dot(u, eye), dot(f, eye), 1}
    }
}

// Perspective projection uses a vertical field of view in radians and aspect = width / height.
// The near and far planes bound the visible range and map to depths 0 and 1.
pub fun perspective(fovy: f32, aspect: f32, near: f32, far: f32) -> mat4 {
    t := 1 / tanf(fovy / 2)
    depth := f64(far) / (f64(near) - f64(far))
    return mat4{
        {
            t / aspect, 0, 0, 0
        }, {0, t, 0, 0}, {0, 0, f32(depth), -1}, {0, 0, f32(f64(near) * depth), 0}
    }
}

// Orthographic projection shows the box left..right, bottom..top, near..far with depth in [0, 1].
pub fun ortho(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) -> mat4 {
    width := f64(right) - f64(left)
    height := f64(top) - f64(bottom)
    depth := f64(near) - f64(far)
    return mat4{
        {f32(2 / width), 0, 0, 0},
        {0, f32(2 / height), 0, 0},
        {0, 0, f32(1 / depth), 0},
        {f32(-(f64(right) + f64(left)) / width), f32(-(f64(top) + f64(bottom)) / height), f32(f64(near) / depth), 1}
    }
}

// Transform a point and divide by w after projection. Transform directions without translation.
pub fun transform_point(m: &mat4, p: &vec3) -> vec3 {
    r := m * vec4{p.x, p.y, p.z, 1}
    return r.w == 0 || r.w == 1 ? r.xyz : r.xyz / r.w
}

pub fun transform_dir(m: &mat4, d: &vec3) -> vec3 {
    return (m * vec4{d.x, d.y, d.z, 0}).xyz
}

// Extract the upper-left 3×3 block for rotation and scale, or compute the normal matrix.
pub fun mat3_of(m: &mat4) -> mat3 {
    return mat3{
        m.x.xyz, m.y.xyz, m.z.xyz
    }
}

pub fun normal_matrix(m: &mat4) -> mat3 {
    return transpose(inverse(mat3_of(m)) or identity3())
}

// Use mat3 for 2D translation, scaling, rotation and points with homogeneous coordinate 1.
pub fun translate(t: &vec2) -> mat3 {
    return mat3{
        {
            1, 0, 0
        }, {0, 1, 0}, {t.x, t.y, 1}
    }
}

pub fun scale(s: &vec2) -> mat3 {
    return mat3{
        {
            s.x, 0, 0
        }, {0, s.y, 0}, {0, 0, 1}
    }
}

pub fun rotation(a: f32) -> mat3 {
    c := cosf(a)
    s := sinf(a)
    return mat3{
        {
            c, s, 0
        }, {-s, c, 0}, {0, 0, 1}
    }
}

pub fun transform_point(m: &mat3, p: &vec2) -> vec2 {
    return (m * vec3{p.x, p.y, 1}).xy
}

pub fun transform_dir(m: &mat3, d: &vec2) -> vec2 {
    return (m * vec3{d.x, d.y, 0}).xy
}

// A quaternion represents a rotation. q * v rotates v, and a * b applies b before a.
// Rotate about an axis of any length by an angle in radians.
pub fun axis_angle(axis: &vec3, angle: f32) -> quat {
    n := normalize(axis)
    s := sinf(angle / 2)
    return quat{
        n.x * s, n.y * s, n.z * s, cosf(angle / 2)
    }
}

// Euler angles in radians use x for pitch, y for yaw and z for roll.
// Apply z first, then x, then y, as for a camera or character.
pub fun from_euler(angles: &vec3) -> quat {
    return axis_angle({0, 1, 0}, angles.y) * axis_angle({1, 0, 0}, angles.x) * axis_angle({0, 0, 1}, angles.z)
}

// Shortest rotation from direction a to direction b.
pub fun from_to(a: &vec3, b: &vec3) -> quat {
    u := normalize(a)
    v := normalize(b)
    d := dot(u, v)
    if d >= 0.999999 {
        return identity_quat()
    }
    if d <= -0.999999 {
        // For opposite vectors, turn halfway around any perpendicular axis.
        side := abs(u.x) < 0.9 ? cross(u, {1, 0, 0}) : cross(u, {0, 1, 0})
        return axis_angle(side, f32(PI))
    }
    c := cross(u, v)
    return normalize(quat{c.x, c.y, c.z, 1 + d})
}

pub fun dot(a: &quat, b: &quat) -> f32 {
    return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
}

pub fun length(q: &quat) -> f32 = vector_length(q)

pub fun normalize(q: &quat) -> quat = unit_vector(q, identity_quat())

// Undo a rotation. For unit quaternions this is cheaper than inverse and gives the same result.
pub fun conjugate(q: &quat) -> quat {
    return quat{
        -q.x, -q.y, -q.z, q.w
    }
}

pub fun inverse(q: &quat) -> quat {
    d := dot(q, q)
    if rescale_square(d) {
        size := largest_axis(q)
        if size == 0 {
            return identity_quat()
        }
        u := q / size
        return conjugate(u) / dot(u, u) / size
    }
    return conjugate(q) / d
}

// Interpolate rotations for t in [0, 1]. nlerp is fast and slerp has constant angular speed.
pub fun nlerp(a: &quat, b: &quat, t: f32) -> quat {
    e := dot(a, b) < 0 ? -b : b
    return normalize(a + (e - a) * t)
}

pub fun slerp(a: &quat, b: &quat, t: f32) -> quat {
    d := dot(a, b)
    e := b
    if d < 0 {
        d = -d
        e = -b
    }
    if d > 0.9995 {
        return nlerp(a, e, t)
    }
    th := acosf(d)
    s := sinf(th)
    return a * (sinf((1 - t) * th) / s) + e * (sinf(t * th) / s)
}

// Reinterpret IEEE 754 bits for hashing, packing or bitwise comparison.
// bits(f32(1)) = 0x3f800000 and from_bits(u32(0x3f800000)) = 1.
pub fun bits(x: f32) -> u32 {
    return u32(c_f32_bits(x))
}

pub fun bits(x: f64) -> u64 {
    return c_f64_bits(x)
}

pub fun from_bits(u: u32) -> f32 {
    return c_f32_from_bits(u)
}

pub fun from_bits(u: u64) -> f64 {
    return c_f64_from_bits(u)
}

// NaN (0.0 / 0.0) and infinity.
pub fun is_nan(x: f64) -> bool {
    return x != x
}

pub fun is_inf(x: f64) -> bool {
    return x == x && x - x != x - x
}

@safe extern fun c_sqrt(x: f64) -> f64

@safe extern fun c_sqrtf(x: f32) -> f32

@safe extern fun sqrtf(x: f32) -> f32

@safe extern fun c_pow(x: f64, y: f64) -> f64

@safe extern fun powf(x: f32, y: f32) -> f32

@safe extern fun c_exp(x: f64) -> f64

@safe extern fun expf(x: f32) -> f32

@safe extern fun c_log(x: f64) -> f64

@safe extern fun logf(x: f32) -> f32

@safe extern fun c_log2(x: f64) -> f64

@safe extern fun log2f(x: f32) -> f32

@safe extern fun c_log10(x: f64) -> f64

@safe extern fun log10f(x: f32) -> f32

@safe extern fun c_hypot(x: f64, y: f64) -> f64

@safe extern fun hypotf(x: f32, y: f32) -> f32

@safe extern fun c_cbrt(x: f64) -> f64

@safe extern fun c_f32_bits(x: f32) -> u32

@safe extern fun c_f64_bits(x: f64) -> u64

@safe extern fun c_f32_from_bits(u: u32) -> f32

@safe extern fun c_f64_from_bits(u: u64) -> f64

@safe extern fun cbrtf(x: f32) -> f32

@safe extern fun c_exp2(x: f64) -> f64

@safe extern fun exp2f(x: f32) -> f32

@safe extern fun c_sinh(x: f64) -> f64

@safe extern fun sinhf(x: f32) -> f32

@safe extern fun c_cosh(x: f64) -> f64

@safe extern fun coshf(x: f32) -> f32

@safe extern fun c_tanh(x: f64) -> f64

@safe extern fun tanhf(x: f32) -> f32

@safe extern fun c_sin(x: f64) -> f64

@safe extern fun sinf(x: f32) -> f32

@safe extern fun c_cos(x: f64) -> f64

@safe extern fun cosf(x: f32) -> f32

@safe extern fun c_tan(x: f64) -> f64

@safe extern fun tanf(x: f32) -> f32

@safe extern fun c_asin(x: f64) -> f64

@safe extern fun asinf(x: f32) -> f32

@safe extern fun c_acos(x: f64) -> f64

@safe extern fun acosf(x: f32) -> f32

@safe extern fun c_atan(x: f64) -> f64

@safe extern fun atanf(x: f32) -> f32

@safe extern fun c_atan2(y: f64, x: f64) -> f64

@safe extern fun atan2f(y: f32, x: f32) -> f32

@safe extern fun c_floor(x: f64) -> f64

@safe extern fun floorf(x: f32) -> f32

@safe extern fun c_ceil(x: f64) -> f64

@safe extern fun ceilf(x: f32) -> f32

@safe extern fun c_round(x: f64) -> f64

@safe extern fun roundf(x: f32) -> f32

@safe extern fun c_trunc(x: f64) -> f64

@safe extern fun truncf(x: f32) -> f32

@safe extern fun c_fmod(x: f64, y: f64) -> f64

@safe extern fun fmodf(x: f32, y: f32) -> f32

@safe extern fun k_simd_f32x4_splat(x: f32) -> simd f32[4]

@safe extern fun k_simd_f32x4_min(a: simd f32[4], b: simd f32[4]) -> simd f32[4]

@safe extern fun k_simd_f32x4_max(a: simd f32[4], b: simd f32[4]) -> simd f32[4]

@safe extern fun k_simd_f32x4_abs(x: simd f32[4]) -> simd f32[4]

@safe extern fun k_simd_f32x4_clamp(x: simd f32[4], lo: simd f32[4], hi: simd f32[4]) -> simd f32[4]

@safe extern fun k_simd_f32x4_select(mask: simd u32[4], a: simd f32[4], b: simd f32[4]) -> simd f32[4]

@safe extern fun k_simd_f32x4_shuffle(x: simd f32[4], indices: simd u32[4]) -> simd f32[4]

@safe extern fun k_simd_f32x4_sqrt(x: simd f32[4]) -> simd f32[4]

@safe extern fun k_simd_f64x2_splat(x: f64) -> simd f64[2]

@safe extern fun k_simd_f64x2_min(a: simd f64[2], b: simd f64[2]) -> simd f64[2]

@safe extern fun k_simd_f64x2_max(a: simd f64[2], b: simd f64[2]) -> simd f64[2]

@safe extern fun k_simd_f64x2_abs(x: simd f64[2]) -> simd f64[2]

@safe extern fun k_simd_f64x2_clamp(x: simd f64[2], lo: simd f64[2], hi: simd f64[2]) -> simd f64[2]

@safe extern fun k_simd_f64x2_select(mask: simd u64[2], a: simd f64[2], b: simd f64[2]) -> simd f64[2]

@safe extern fun k_simd_f64x2_shuffle(x: simd f64[2], indices: simd u64[2]) -> simd f64[2]

@safe extern fun k_simd_f64x2_sqrt(x: simd f64[2]) -> simd f64[2]

@safe extern fun k_simd_i32x4_splat(x: i32) -> simd i32[4]

@safe extern fun k_simd_i32x4_min(a: simd i32[4], b: simd i32[4]) -> simd i32[4]

@safe extern fun k_simd_i32x4_max(a: simd i32[4], b: simd i32[4]) -> simd i32[4]

@safe extern fun k_simd_i32x4_abs(x: simd i32[4]) -> simd i32[4]

@safe extern fun k_simd_i32x4_clamp(x: simd i32[4], lo: simd i32[4], hi: simd i32[4]) -> simd i32[4]

@safe extern fun k_simd_i32x4_select(mask: simd u32[4], a: simd i32[4], b: simd i32[4]) -> simd i32[4]

@safe extern fun k_simd_i32x4_shuffle(x: simd i32[4], indices: simd u32[4]) -> simd i32[4]

@safe extern fun k_simd_u32x4_splat(x: u32) -> simd u32[4]

@safe extern fun k_simd_u32x4_min(a: simd u32[4], b: simd u32[4]) -> simd u32[4]

@safe extern fun k_simd_u32x4_max(a: simd u32[4], b: simd u32[4]) -> simd u32[4]

@safe extern fun k_simd_u32x4_abs(x: simd u32[4]) -> simd u32[4]

@safe extern fun k_simd_u32x4_clamp(x: simd u32[4], lo: simd u32[4], hi: simd u32[4]) -> simd u32[4]

@safe extern fun k_simd_u32x4_select(mask: simd u32[4], a: simd u32[4], b: simd u32[4]) -> simd u32[4]

@safe extern fun k_simd_u32x4_shuffle(x: simd u32[4], indices: simd u32[4]) -> simd u32[4]

@safe extern fun k_simd_u64x2_splat(x: u64) -> simd u64[2]

@safe extern fun k_simd_u64x2_min(a: simd u64[2], b: simd u64[2]) -> simd u64[2]

@safe extern fun k_simd_u64x2_max(a: simd u64[2], b: simd u64[2]) -> simd u64[2]

@safe extern fun k_simd_u64x2_abs(x: simd u64[2]) -> simd u64[2]

@safe extern fun k_simd_u64x2_clamp(x: simd u64[2], lo: simd u64[2], hi: simd u64[2]) -> simd u64[2]

@safe extern fun k_simd_u64x2_select(mask: simd u64[2], a: simd u64[2], b: simd u64[2]) -> simd u64[2]

@safe extern fun k_simd_u64x2_shuffle(x: simd u64[2], indices: simd u64[2]) -> simd u64[2]

@safe extern fun k_simd_u32x4_all(mask: simd u32[4]) -> bool

@safe extern fun k_simd_u32x4_any(mask: simd u32[4]) -> bool

@safe extern fun k_simd_u64x2_all(mask: simd u64[2]) -> bool

@safe extern fun k_simd_u64x2_any(mask: simd u64[2]) -> bool

// Transpose a rectangular row-major matrix into an equally sized output.
// Bound both strides to a cache-sized tile, including partial edge tiles.
pub fun transpose_into[T](source: &list[T], destination: *list[T], rows, columns: int) -> void or string {
    if rows < 0 || columns < 0 || source.len != destination.len {
        return fail "transpose_into: invalid dimensions or output length"
    }
    if rows == 0 || columns == 0 {
        if source.len != 0 {
            return fail "transpose_into: input length does not match dimensions"
        }
        return ok
    }
    if source.len / rows != columns || source.len % rows != 0 {
        return fail "transpose_into: input length does not match dimensions"
    }
    row := 0
    for row < rows {
        row_end := row + (rows - row < 32 ? rows - row : 32)
        col := 0
        for col < columns {
            col_end := col + (columns - col < 32 ? columns - col : 32)
            for r in row..row_end {
                for c in col..col_end {
                    destination[c * rows + r] = source[r * columns + c].clone()
                }
            }
            col = col_end
        }
        row = row_end
    }
    return ok
}
