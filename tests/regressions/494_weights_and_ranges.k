import "std:math"
import "std:rand"

@test fun interpolation() {
    a: simd f32[4] = {16777215, 2, 7, 8}
    b: simd f32[4] = {16777215, 6, 5, 9}
    t: simd f32[4] = {0.375, 0.5, 0, 1}
    x := math.lerp(a, b, t)
    assert(x[0] == a[0] && x[1] == 4 && x[2] == 7 && x[3] == 9)
    d := math.splat(f64(9007199254740991))
    assert(math.lerp(d, d, math.splat(f64(0.375)))[0] == d[0])
    h := math.exp2(f32(127))
    i := mat2{{1, 0}, {0, 1}}
    j := math.identity3()
    k := math.identity4()
    assert(math.lerp(i * h, i * (-h), i * 0.5) == mat2{})
    assert(math.lerp(j * h, j * (-h), j * 0.5) == mat3{})
    assert(math.lerp(k * h, k * (-h), k * 0.5) == mat4{})
    w := mat2{{0, 1}, {0.5, 0}}
    m := mat2{{1, 2}, {3, 4}}
    assert(math.lerp(mat2{}, m, w) == m * w)
}

@test fun wrap_exact_width() {
    a := f32(16777216)
    b := f64(9007199254740992)
    assert(math.wrap(2 * a, f32(-1), a) == a - 1)
    assert(math.wrap(2 * b, -1.0, b) == b - 1)
    assert(math.wrap(3 * b, -1.0, b) == b - 2)
    assert(math.wrap(-2 * b, -1.0, b) == 2)
    assert(math.wrap(-3 * b, 1.0, -b) == 2 - b)
    assert(math.wrap(b * b, -1.0, b) == 1)
    nan := math.from_bits(u64(0x7ff8000000000000))
    assert(math.is_nan(math.wrap(1.0, nan, 2.0)))
    assert(math.is_nan(math.wrap(1.0, 0.0, nan)))
}

@test fun full_range() {
    r := rand.make(42)
    high := 9223372036854775807
    for i in 0..64 {
        a := rand.range(*r, -1, high)
        b := rand.range(*r, -high - 1, high)
        assert(a >= -1 && a < high && b < high)
        x := rand.float_range(*r, -1e308, 1e308)
        assert(x >= -1e308 && x <= 1e308)
    }
    assert(rand.range(*r, 7, 7) == 7)
}
