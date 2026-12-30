// std:math — константы, корни, степени, тригонометрия, округление, min/max,
// плавные переходы, целые (gcd, степени двойки), векторы, матрицы и кватернионы.
// У каждой процедуры два вида: для f64 и для f32 (выбирается по аргументу).
//   d := math.sqrt(dx * dx + dy * dy)
//   a := math.clamp(angle, -math.PI, math.PI)
//   mvp := math.perspective(math.radians(f32(60)), w / h, 0.1, 100) * math.look_at(eye, {0, 0, 0}, {0, 1, 0})
package math

pub const PI = 3.141592653589793
pub const TAU = 6.283185307179586   // полный оборот: 2 * PI
pub const E = 2.718281828459045

// --- корни, степени, логарифмы ---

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

pub fun log(x: f64) -> f64 { // натуральный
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

pub fun hypot(x: f64, y: f64) -> f64 { // sqrt(x*x + y*y) без переполнения
    return c_hypot(x, y)
}

pub fun hypot(x: f32, y: f32) -> f32 {
    return hypotf(x, y)
}

pub fun cbrt(x: f64) -> f64 { // кубический корень (и у отрицательных)
    return c_cbrt(x)
}

pub fun cbrt(x: f32) -> f32 {
    return cbrtf(x)
}

pub fun exp2(x: f64) -> f64 { // 2 в степени x
    return c_exp2(x)
}

pub fun exp2(x: f32) -> f32 {
    return exp2f(x)
}

// --- тригонометрия (углы — в радианах) ---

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

pub fun atan2(y: f64, x: f64) -> f64 { // угол точки (x, y)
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

// --- округление ---

pub fun floor(x: f64) -> f64 { // вниз: floor(-1.5) = -2
    return c_floor(x)
}

pub fun floor(x: f32) -> f32 {
    return floorf(x)
}

pub fun ceil(x: f64) -> f64 { // вверх
    return c_ceil(x)
}

pub fun ceil(x: f32) -> f32 {
    return ceilf(x)
}

pub fun round(x: f64) -> f64 { // к ближайшему, половина — от нуля
    return c_round(x)
}

pub fun round(x: f32) -> f32 {
    return roundf(x)
}

pub fun trunc(x: f64) -> f64 { // отбросить дробь
    return c_trunc(x)
}

pub fun trunc(x: f32) -> f32 {
    return truncf(x)
}

pub fun fract(x: f64) -> f64 { // дробная часть: fract(2.75) = 0.75
    return x - c_floor(x)
}

pub fun fract(x: f32) -> f32 {
    return x - floorf(x)
}

pub fun mod(x: f64, y: f64) -> f64 { // остаток дробного деления
    return c_fmod(x, y)
}

pub fun mod(x: f32, y: f32) -> f32 {
    return fmodf(x, y)
}

// --- для любых чисел ---

pub fun min[T](a: &T, b: &T) -> T {
    return a < b ? a : b
}

pub fun max[T](a: &T, b: &T) -> T {
    return a > b ? a : b
}

pub fun abs[T](x: &T) -> T {
    // Унарный минус расширяет f16 до f32.
    return x < 0 ? T(-x) : x
}

pub fun sign[T](x: &T) -> T {
    // Отрицательная ветка недостижима для беззнаковых T.
    return x > 0 ? 1 : x < 0 ? T(-int(1)) : 0
}

pub fun clamp[T](x: &T, lo: &T, hi: &T) -> T {
    return x < lo ? lo : x > hi ? hi : x
}

// От a к b: t = 0 — a, t = 1 — b, 0.5 — посередине.
pub fun lerp[T](a: &T, b: &T, t: &T) -> T = interpolate(a, b, t)

// Отдельная диспетчеризация сохраняет и явные вызовы lerp[T].
fun interpolate[T](a, b, t: &T) -> T {
    if t == 0 {
        return a
    }
    if t == 1 {
        return b
    }
    // При разных знаках b - a может выйти за диапазон даже для середины.
    if t > 0 && t < 1 && (a < 0) != (b < 0) {
        return a * (1 - t) + b * t
    }
    return a + (b - a) * t
}

// У SIMD сравнение даёт маску. У матриц вес участвует в матричном умножении.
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

fun interpolate(a, b, t: simd i32[4]) -> simd i32[4] = a + (b - a) * t

fun interpolate(a, b, t: simd u32[4]) -> simd u32[4] = a + (b - a) * t

fun interpolate(a, b, t: simd u64[2]) -> simd u64[2] = a + (b - a) * t

fun interpolate(a, b, t: &mat2) -> mat2 = a + (b - a) * t

fun interpolate(a, b, t: &mat3) -> mat3 = a + (b - a) * t

fun interpolate(a, b, t: &mat4) -> mat4 = a + (b - a) * t

fun interpolate(a, b, t: &quat) -> quat = a + (b - a) * t

fun interpolate(a, b, t: &ivec2) -> ivec2 = a + (b - a) * t

fun interpolate(a, b, t: &ivec3) -> ivec3 = a + (b - a) * t

fun interpolate(a, b, t: &ivec4) -> ivec4 = a + (b - a) * t

fun interpolate(a, b, t: &vec2) -> vec2 = a * (vec2{1, 1} - t) + b * t

fun interpolate(a, b, t: &vec3) -> vec3 = a * (vec3{1, 1, 1} - t) + b * t

fun interpolate(a, b, t: &vec4) -> vec4 = a * (vec4{1, 1, 1, 1} - t) + b * t

// --- плавные переходы и углы ---

// Обратно к lerp: где v между a и b (a — 0, b — 1).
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

// v из [a1, b1] в то же место [a2, b2]: remap(5, 0, 10, 100, 200) = 150.
pub fun remap(v: f64, a1: f64, b1: f64, a2: f64, b2: f64) -> f64 {
    return lerp(a2, b2, inverse_lerp(a1, b1, v))
}

pub fun remap(v: f32, a1: f32, b1: f32, a2: f32, b2: f32) -> f32 {
    return lerp(a2, b2, inverse_lerp(a1, b1, v))
}

// В 0..1.
pub fun saturate(x: f64) -> f64 {
    return clamp(x, 0, 1)
}

pub fun saturate(x: f32) -> f32 {
    return clamp(x, 0, 1)
}

// 0 до края, 1 от него (как в шейдерах).
pub fun step(edge: f64, x: f64) -> f64 {
    return x < edge ? 0 : 1
}

pub fun step(edge: f32, x: f32) -> f32 {
    return x < edge ? 0 : 1
}

// Плавно от 0 (x <= e0) до 1 (x >= e1); smootherstep — ещё плавнее у краёв.
pub fun smoothstep(e0: f64, e1: f64, x: f64) -> f64 {
    t := saturate(inverse_lerp(e0, e1, x))
    return t * t * (3 - 2 * t)
}

pub fun smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    t := saturate(inverse_lerp(e0, e1, x))
    return t * t * (3 - 2 * t)
}

// Вычисляем полином в ближайшей к нулю половине. На втором участке
// P(t) = 1 - P(1 - t), без вычитания почти равных больших членов.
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

// К цели, но не дальше чем на step за раз (скорость без перелёта).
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

// В [lo, hi), по кругу: wrap(370, 0, 360) = 10, wrap(-1, 0, 360) = 359.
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
        // Такой интервал шире любого конечного |x|. Достаточно одного переноса.
        value := x < lo ? hi - (lo - x) : lo + (x - hi)
        return value >= hi || value < lo ? lo : value
    }
    // Обычно выходим за границу всего на один период.
    once := x < lo ? x + period : x - period
    if once >= lo && once < hi {
        return once
    }
    // Сначала берём остатки. У x - lo могут потеряться младшие разряды
    // или переполниться разность, даже когда сам период конечен.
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
    // Округление может дать ровно hi. Эта граница принадлежит следующему периоду.
    return value >= hi || value < lo ? lo : value
}

// Кратчайший поворот от угла a к b (радианы, -PI..PI): angle_diff(0.1, 6.2) < 0.
pub fun angle_diff(a: f64, b: f64) -> f64 {
    return wrap(b - a, -PI, PI)
}

pub fun angle_diff(a: f32, b: f32) -> f32 {
    return wrap(b - a, -f32(PI), f32(PI))
}

// От угла a к b кратчайшим путём (t: 0..1).
pub fun lerp_angle(a: f64, b: f64, t: f64) -> f64 {
    return a + angle_diff(a, b) * t
}

pub fun lerp_angle(a: f32, b: f32, t: f32) -> f32 {
    return a + angle_diff(a, b) * t
}

// Почти равны: |a - b| <= eps.
pub fun approx(a: f64, b: f64, eps: f64) -> bool {
    return abs(a - b) <= eps
}

pub fun approx(a: f32, b: f32, eps: f32) -> bool {
    return abs(a - b) <= eps
}

// --- целые ---

// Наибольший общий делитель и наименьшее общее кратное (у нулей — 0).
pub fun gcd(a: int, b: int) -> int {
    // Модуль минимального int может не поместиться, хотя сам НОД представим.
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

// Деление вниз и остаток со знаком делителя: floor_div(-7, 2) = -4, floor_mod(-7, 2) = 1
// (индекс по кругу: floor_mod(i - 1, n)).
pub fun floor_div(a: int, b: int) -> int {
    q := a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
}

pub fun floor_mod(a: int, b: int) -> int {
    r := a % b
    return (r != 0 && (r < 0) != (b < 0)) ? r + b : r
}

// Целая степень: ipow(3, 4) = 81 (n >= 0). Как у целочисленного *,
// при переполнении в debug возникает паника, в release остаются младшие 64 бита.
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

// Целый корень вниз: isqrt(17) = 4.
pub fun isqrt(n: int) -> int {
    if n < 2 {
        return n < 0 ? 0 : n
    }
    x := int(c_sqrt(f64(n)))
    // Проверяем через деление: квадрат следующего числа может не поместиться.
    for x > n / x {
        x -= 1
    }
    for x + 1 <= n / (x + 1) {
        x += 1
    }
    return x
}

// Степень двойки ли; ближайшая не меньше (next_pow2(100) = 128, у 0 и 1 — 1).
pub fun is_pow2(x: int) -> bool {
    return x > 0 && (x & (x - 1)) == 0
}

// Для x > 2^62 положительный результат не помещается в int в любом режиме.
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

// --- векторы (vec2 vec3 vec4) ---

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

// Вне диапазона нормальных f32 приводим наибольшую компоненту к 1.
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

// Длина; length_squared — без корня (сравнивать расстояния — быстрее).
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
    // Саму длину в исходном масштабе можно не представлять в f32.
    u := v / size
    return u / sqrtf(dot(u, u))
}

// Того же направления, длины 1 (нулевой — нулевой).
pub fun normalize(v: &vec2) -> vec2 = unit_vector(v, v)

pub fun normalize(v: &vec3) -> vec3 = unit_vector(v, v)

pub fun normalize(v: &vec4) -> vec4 = unit_vector(v, v)

// Перпендикуляр к обоим (правило правой руки). У vec2 — число: > 0, если b левее a.
pub fun cross(a: &vec3, b: &vec3) -> vec3 {
    return vec3{
        a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x
    }
}

pub fun cross(a: &vec2, b: &vec2) -> f32 {
    return a.x * b.y - a.y * b.x
}

// Перпендикуляр на плоскости: повёрнут на 90° против часовой.
pub fun perp(v: &vec2) -> vec2 {
    return vec2{
        -v.y, v.x
    }
}

// Отражение от поверхности с нормалью n (длины 1): мяч от стены.
pub fun reflect(v: &vec2, n: &vec2) -> vec2 {
    return v - n * (2 * dot(v, n))
}

pub fun reflect(v: &vec3, n: &vec3) -> vec3 {
    return v - n * (2 * dot(v, n))
}

// Часть a вдоль b (тень a на b).
pub fun project(a: &vec2, b: &vec2) -> vec2 {
    d := dot(b, b)
    return d == 0 ? vec2{} : b * (dot(a, b) / d)
}

pub fun project(a: &vec3, b: &vec3) -> vec3 {
    d := dot(b, b)
    return d == 0 ? vec3{} : b * (dot(a, b) / d)
}

// Угол между векторами (радианы, 0..PI).
pub fun angle_between(a: &vec2, b: &vec2) -> f32 {
    d := length(a) * length(b)
    return d == 0 ? 0 : acosf(clamp(dot(a, b) / d, -1, 1))
}

pub fun angle_between(a: &vec3, b: &vec3) -> f32 {
    d := length(a) * length(b)
    return d == 0 ? 0 : acosf(clamp(dot(a, b) / d, -1, 1))
}

// К цели, не дальше чем на step.
pub fun move_toward(from: &vec2, to: &vec2, step: f32) -> vec2 {
    d := to - from
    n := length(d)
    return n <= step || n == 0 ? to : from + d / n * step
}

pub fun move_toward(from: &vec3, to: &vec3, step: f32) -> vec3 {
    d := to - from
    n := length(d)
    return n <= step || n == 0 ? to : from + d / n * step
}

// По осям: меньшее, большее, модуль, вниз, вверх, в пределах.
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

// От a к b: t = 0 — a, t = 1 — b.
fun interpolate_vector[T](a, b: &T, t: f32) -> T {
    if t == 0 {
        return a
    }
    if t == 1 {
        return b
    }
    if t > 0 && t < 1 {
        return a * (1 - t) + b * t
    }
    return a + (b - a) * t
}

pub fun lerp(a: &vec2, b: &vec2, t: f32) -> vec2 = interpolate_vector(a, b, t)

pub fun lerp(a: &vec3, b: &vec3, t: f32) -> vec3 = interpolate_vector(a, b, t)

pub fun lerp(a: &vec4, b: &vec4, t: f32) -> vec4 = interpolate_vector(a, b, t)

// Угол вектора (радианы, от оси x) и вектор длины 1 под углом.
pub fun angle(v: &vec2) -> f32 {
    return atan2f(v.y, v.x)
}

pub fun from_angle(a: f32) -> vec2 {
    return vec2{
        cosf(a), sinf(a)
    }
}

// Повернуть на угол (радианы, против часовой).
pub fun rotate(v: &vec2, a: f32) -> vec2 {
    c := cosf(a)
    s := sinf(a)
    return vec2{
        v.x * c - v.y * s, v.x * s + v.y * c
    }
}

// Явные 128-битные пакеты: арифметика по полосам, маски u32[4]/u64[2].

// min/max/abs/clamp сохраняют скалярные правила NaN и знака нуля.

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

// --- матрицы mat3, mat4 и кватернион quat ---
// Матрицы — по столбцам (m.x — первый столбец, m[i] — i-й, m[i][j] — столбец i, строка j), как
// в GL, bgfx, glm и matrix в Odin: их можно отдавать в шейдер как есть. m * v — v повёрнут,
// сдвинут...; a * b — сначала b, потом a. Камера: правая система (смотрит вдоль -z), глубина
// 0..1 (её берут все бэкенды bgfx: Vulkan, Metal, D3D, GL с clip control).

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

// Без поворота.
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

// Обратная: m * inverse(m) — единичная. У вырожденной (определитель 0) её нет — none:
//   inv := math.inverse(m) or math.identity4()
pub fun inverse(m: &mat3) -> mat3? {
    d := determinant(m)
    if d == 0 {
        return none
    }
    return transpose(mat3{cross(m.y, m.z) / d, cross(m.z, m.x) / d, cross(m.x, m.y) / d})
}

pub fun inverse(m: &mat4) -> mat4? {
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
    det := s0 * c5 - s1 * c4 + s2 * c3 + s3 * c2 - s4 * c1 + s5 * c0
    if det == 0 {
        return none
    }
    k := 1 / det
    return mat4{
        {
            (b.y * c5 - b.z * c4 + b.w * c3) * k, (-a.y * c5 + a.z * c4 - a.w * c3) * k, (d.y * s5 - d.z * s4 + d.w * s3) * k, (-c.y * s5 + c.z * s4 - c.w * s3) * k
        },
        {
            (-b.x * c5 + b.z * c2 - b.w * c1) * k, (a.x * c5 - a.z * c2 + a.w * c1) * k, (-d.x * s5 + d.z * s2 - d.w * s1) * k, (c.x * s5 - c.z * s2 + c.w * s1) * k
        },
        {
            (b.x * c4 - b.y * c2 + b.w * c0) * k, (-a.x * c4 + a.y * c2 - a.w * c0) * k, (d.x * s4 - d.y * s2 + d.w * s0) * k, (-c.x * s4 + c.y * s2 - c.w * s0) * k
        },
        {
            (-b.x * c3 + b.y * c1 - b.z * c0) * k, (a.x * c3 - a.y * c1 + a.z * c0) * k, (-d.x * s3 + d.y * s1 - d.z * s0) * k, (c.x * s3 - c.y * s1 + c.z * s0) * k
        }
    }
}

// Сдвиг, размер, поворот (радианы, против часовой, если смотреть с конца оси).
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

// Поворот вокруг оси (любой длины) на угол; и тот, что в кватернионе.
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

// Сдвиг, поворот, размер разом (как у узла сцены, glTF): translate(t) * rotation(r) * scale(s).
pub fun trs(t: &vec3, r: &quat, s: &vec3) -> mat4 {
    m := rotation(r)
    return mat4{
        m.x * s.x, m.y * s.y, m.z * s.z, {t.x, t.y, t.z, 1}
    }
}

// Камера в eye смотрит на target; up — где верх (обычно {0, 1, 0}).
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

// Перспектива: fovy — угол обзора по вертикали (радианы), aspect — ширина / высота;
// near, far — ближе и дальше этого не видно (глубина: near — 0, far — 1).
pub fun perspective(fovy: f32, aspect: f32, near: f32, far: f32) -> mat4 {
    t := 1 / tanf(fovy / 2)
    return mat4{
        {
            t / aspect, 0, 0, 0
        }, {0, t, 0, 0}, {0, 0, far / (near - far), -1}, {0, 0, near * far / (near - far), 0}
    }
}

// Без перспективы: видна коробка left..right, bottom..top, near..far (глубина 0..1).
pub fun ortho(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) -> mat4 {
    return mat4{
        {
            2 / (right - left), 0, 0, 0
        },
        {
            0, 2 / (top - bottom), 0, 0
        },
        {
            0, 0, 1 / (near - far), 0
        },
        {
            -(right + left) / (right - left), -(top + bottom) / (top - bottom), near / (near - far), 1
        }
    }
}

// Точка через матрицу (с делением на w — и после перспективы); направление — без сдвига.
pub fun transform_point(m: &mat4, p: &vec3) -> vec3 {
    r := m * vec4{p.x, p.y, p.z, 1}
    return r.w == 0 || r.w == 1 ? r.xyz : r.xyz / r.w
}

pub fun transform_dir(m: &mat4, d: &vec3) -> vec3 {
    return (m * vec4{d.x, d.y, d.z, 0}).xyz
}

// Левая верхняя 3×3 (поворот и размер, без сдвига) и матрица нормалей.
pub fun mat3_of(m: &mat4) -> mat3 {
    return mat3{
        m.x.xyz, m.y.xyz, m.z.xyz
    }
}

pub fun normal_matrix(m: &mat4) -> mat3 {
    return transpose(inverse(mat3_of(m)) or identity3())
}

// На плоскости (2D, mat3 с третьей координатой 1): сдвиг, размер, поворот, точка.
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

// Кватернион — поворот: q * v — v повёрнут, a * b — сначала b, потом a.
// Вокруг оси (любой длины) на угол (радианы).
pub fun axis_angle(axis: &vec3, angle: f32) -> quat {
    n := normalize(axis)
    s := sinf(angle / 2)
    return quat{
        n.x * s, n.y * s, n.z * s, cosf(angle / 2)
    }
}

// Из углов (радианы): x — наклон вверх-вниз, y — поворот влево-вправо, z — крен;
// сначала z, потом x, потом y (как у камеры и персонажа).
pub fun from_euler(angles: &vec3) -> quat {
    return axis_angle({0, 1, 0}, angles.y) * axis_angle({1, 0, 0}, angles.x) * axis_angle({0, 0, 1}, angles.z)
}

// Кратчайший поворот от направления a к b.
pub fun from_to(a: &vec3, b: &vec3) -> quat {
    u := normalize(a)
    v := normalize(b)
    d := dot(u, v)
    if d >= 0.999999 {
        return identity_quat()
    }
    if d <= -0.999999 {
        // (напротив: на пол-оборота вокруг любой оси поперёк)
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

// Обратный поворот (у длины 1 — то же, что inverse, и дешевле).
pub fun conjugate(q: &quat) -> quat {
    return quat{
        -q.x, -q.y, -q.z, q.w
    }
}

pub fun inverse(q: &quat) -> quat {
    d := dot(q, q)
    if d == 0 {
        return identity_quat()
    }
    return conjugate(q) / d
}

// Между поворотами: nlerp — быстро, slerp — с постоянной скоростью (t: 0..1).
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

// Биты дробного числа как целое и обратно (IEEE 754): для хешей, упаковки, сравнения
// по битам. bits(f32(1)) = 0x3f800000, from_bits(u32(0x3f800000)) = 1.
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

// Не число (0.0 / 0.0) и бесконечность.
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
