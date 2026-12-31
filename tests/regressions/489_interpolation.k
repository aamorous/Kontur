import "std:math"

@test fun endpoints_and_constant_coordinates() {
    a := vec2{16777215, 0}
    b := vec2{16777215, 8}
    assert(math.lerp(a, b, f32(0.375)) == vec2{16777215, 3})
    assert(math.lerp[vec2](a, b, vec2{0.375, 0.5}) == vec2{16777215, 4})
    small: mat2 = {{1, 0}, {0, 1}}
    assert(math.lerp(small * 1e8, small, small) == small)
    i := math.identity3()
    j := math.identity4()
    assert(math.lerp(i * 1e8, i, i) == i)
    assert(math.lerp(j * 1e8, j, j) == j)
    assert(math.lerp(j * 2, j, mat4{}) == j * 2)
    assert(math.lerp(j * 2, j, j * 0.5) == j * 1.5)
}

@test fun independent_integer_lanes() {
    a: simd i32[4] = {2147483647, -2147483648, 1, 8}
    b: simd i32[4] = {-2147483648, 2147483647, 3, 4}
    t: simd i32[4] = {0, 1, 2, 1}
    x := math.lerp(a, b, t)
    assert(x[0] == 2147483647 && x[1] == 2147483647 && x[2] == 5 && x[3] == 4)
    y := math.lerp(a, b, math.splat(i32(1)))
    assert(y[0] == -2147483648)
    z := math.lerp(math.splat(u32(8)), math.splat(u32(2)), math.splat(u32(1)))
    assert(z[0] == 2)
    w := math.lerp(math.splat(u64(8)), math.splat(u64(2)), math.splat(u64(0)))
    assert(w[0] == 8)
}

@test fun wrap_around_rounded_boundary() {
    assert(math.wrap(f32(-16777220), f32(-16777216), f32(-16777213)) == -16777214)
    assert(math.wrap(-9007199254740996.0, -9007199254740992.0, -9007199254740989.0) == -9007199254740990.0)
    assert(math.wrap(f32(16777220), f32(16777216), f32(16777213)) == 16777214)
    a := math.exp2(f32(127))
    b := math.exp2(f64(1023))
    assert(math.abs(math.angle_diff(-a, a)) <= f32(math.PI))
    assert(math.abs(math.angle_diff(-b, b)) <= math.PI)
    assert(math.lerp_angle(-a, a, f32(0)) == -a)
    assert(math.lerp_angle(-b, b, 0.0) == -b)
}

@test fun large_floating_remainders() {
    a := math.exp2(f32(127))
    b := math.exp2(f64(1023))
    assert(math.mod(a, f32(3)) == 2)
    assert(math.mod(-a, f32(-3)) == -2)
    assert(math.mod(b, 3.0) == 2)
    assert(math.mod(-b, -3.0) == -2)
    assert(math.mod(4.5, -1.75) == 1.0)
    assert(math.is_nan(math.mod(b, 0.0)))
    inf := math.from_bits(u64(0x7ff0000000000000))
    assert(math.is_nan(math.mod(inf, 3.0)))
    assert(math.mod(b, inf) == b)
    assert(math.bits(math.mod(-b, 2.0)) == math.bits(-0.0))
    tiny := math.from_bits(u64(1))
    assert(math.mod(7.0 * tiny, 3.0 * tiny) == tiny)
}
