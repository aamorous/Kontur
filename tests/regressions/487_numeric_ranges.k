import "std:math"

@test fun lerp_scalars_and_lanes() {
    assert(math.lerp(-1e308, 1e308, 0.5) == 0)
    assert(math.lerp[f32](-3e38, 3e38, 0.5) == 0)
    assert(math.lerp(f32(1e8), f32(1), f32(1)) == 1)
    assert(math.lerp(9223372036854775807, -9223372036854775808, 1) == -9223372036854775808)
    a := math.splat(f32(1))
    b := math.splat(f32(5))
    x := math.lerp(a, b, math.splat(f32(0.5)))
    for i in 0..4 {
        assert(x[i] == 3)
    }
    start: simd f32[4] = {-3e38, 1e8, 4, 0}
    end: simd f32[4] = {3e38, 1, 2, 2}
    t: simd f32[4] = {0.5, 1, 0, 0.25}
    y := math.lerp(start, end, t)
    assert(y[0] == 0 && y[1] == 1 && y[2] == 4 && y[3] == 0.5)
    double := math.lerp(math.splat(-1e308), math.splat(1e308), math.splat(0.5))
    assert(double[0] == 0 && double[1] == 0)
    ints := math.lerp(math.splat(i32(1)), math.splat(i32(3)), math.splat(i32(1)))
    assert(ints[0] == 3)
    v := vec3{-3e38, 3e38, -2e38}
    assert(math.lerp(v, vec3{3e38, -3e38, 2e38}, 0.5) == vec3{})
    small: mat2 = {{1, 0}, {0, 1}}
    assert(math.lerp(small, small * 5, small * 0.5) == small * 3)
    m := math.identity3()
    n := math.identity4()
    assert(math.lerp(m, m * 5, m * 0.5) == m * 3)
    assert(math.lerp(n, n * 5, n * 0.5) == n * 3)
}

@test fun periodic_remainders() {
    assert(math.wrap(f32(100000000), f32(0), f32(3)) == 1)
    assert(math.wrap(1e16, 0.0, 3.0) == 1)
    assert(math.wrap(-1e16, 0.0, 3.0) == 2)
    assert(math.wrap(1e16, 1.0, 4.0) == 1)
    assert(math.wrap(-1e16, -4.0, -1.0) == -4)
    assert(math.wrap(0.01, -0.1, 0.1) == 0.01)
    assert(math.wrap(-5.25, -5.0, 5.0) == 4.75)
    assert(math.wrap(1.0, -1.0, 1.0) == -1)
    assert(math.wrap(f32(-1e-8), f32(0), f32(1)) == 0)
    small := math.wrap(f32(-3e38), f32(-2e38), f32(2e38))
    assert(math.approx(small / 1e38, 1, 1e-6))
    assert(math.approx(math.wrap(-1.6e308, -1e308, 1e308) / 1e307, 4, 1e-12))
    assert(math.approx(math.wrap(1.6e308, -1e308, 1e308) / 1e307, -4, 1e-12))
    assert(math.wrap(-1.5e308, 1e308, 1.5e308) == 1e308)
}

@test fun angle_conversions_and_smooth_steps() {
    assert(math.approx(math.radians(f32(2e38)) / 1e36, 3.4906585, 1e-5))
    assert(math.approx(math.radians(1e308) / 1e306, 1.7453292519943295, 1e-12))
    assert(math.approx(math.degrees(f32(2e36)) / 1e38, 1.1459156, 1e-5))
    assert(math.approx(math.degrees(2e306) / 1e308, 1.1459155902616465, 1e-12))
    a, b := f32(-3e38), f32(3e38)
    assert(math.smoothstep(a, b, b) == 1 && math.smootherstep(a, b, b) == 1)
    assert(math.smoothstep(a, b, 0) == 0.5 && math.smootherstep(a, b, 0) == 0.5)
    assert(math.smoothstep(-1e308, 1e308, 1e308) == 1)
    assert(math.smootherstep(-1e308, 1e308, 0.0) == 0.5)
    assert(math.inverse_lerp(1e308, -1e308, 0.0) == 0.5)
    assert(math.inverse_lerp(1.0, 1.0, 1.0) == 0)
    assert(math.remap(0.0, -1e308, 1e308, -1e308, 1e308) == 0)
    last := f32(0)
    for i in 0..10001 {
        weight := math.smootherstep(f32(0), f32(1), f32(i) / 10000)
        assert(last <= weight && weight <= 1)
        last = weight
    }
    assert(last == 1)
}

@test fun vector_scales() {
    for scale in & {f32(1e20), f32(1e-24), f32(1e-40)} {
        v := vec2{scale, 0}
        assert(math.length(v) == scale && math.normalize(v) == vec2{1, 0})
        q := math.axis_angle(vec3{0, 0, scale}, f32(math.PI))
        assert(math.approx((q * vec3{1, 0, 0}).x, -1, 1e-6))
    }
    assert(math.normalize(vec3{}) == vec3{})
    assert(math.normalize(quat{}) == math.identity_quat())
    large := math.normalize(vec4{3e38, 3e38, 3e38, 3e38})
    assert(large == vec4{0.5, 0.5, 0.5, 0.5})
    assert(math.next_pow2(4611686018427387904) == 4611686018427387904)
    assert(math.next_pow2(0) == 1 && math.next_pow2(100) == 128)
}
