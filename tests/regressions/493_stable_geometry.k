import "std:math"

@test fun cross_and_singular_matrices() {
    for s in & {f32(4097), math.exp2(f32(64))} {
        pair := vec2{s, s}
        v := vec3{s, s, s}
        assert(math.cross(pair, pair) == 0)
        assert(math.cross(v, v) == vec3{})
        m := mat3{vec3{0, 0, 1}, v, v}
        assert(math.determinant(m) == 0)
        if _ := math.inverse(m) {
            assert(false)
        }
    }
    for s in & {f32(10001), f32(20003), f32(1000001)} {
        a := vec4{s, 1, s, 0}
        b := vec4{1, s, 0, s}
        for m in & {mat4{a, b, a, b}, mat4{a, b, a + b, a - b}} {
            assert(math.determinant(m) == 0)
            if _ := math.inverse(m) {
                assert(false)
            }
        }
    }
    // A very small relative determinant can still be exactly one.
    m := mat4{{1000000, 1000001, 0, 0}, {999999, 1000000, 0, 0}, {0, 0, 1, 0}, {0, 0, 0, 1}}
    assert(math.determinant(m) == 1)
    assert((math.inverse(m) or mat4{}).x.x == 1000000)
}

@test fun inverse_and_determinant_at_scale() {
    for s in & {math.exp2(f32(-80)), math.exp2(f32(50)), math.exp2(f32(80))} {
        m := math.identity3() * s
        assert(m * (math.inverse(m) or mat3{}) == math.identity3())
        d := math.identity4()
        d.x.x = s
        d.y.y = s
        d.z.z = 1 / s
        d.w.w = 1 / s
        assert(math.determinant(d) == 1)
        assert(d * (math.inverse(d) or mat4{}) == math.identity4())
    }
}

@test fun projection_motion_and_view() {
    h := math.exp2(f32(56))
    v := vec3{1, 1, 1}
    assert(math.project(vec3{h, 3, -h}, v) == v)
    assert(math.project(vec3{h, -h, 3}, v) == v)
    s := math.exp2(f32(127))
    y := math.exp2(f32(-24))
    assert(math.move_toward(vec2{-s, 0}, vec2{s, y}, s) == vec2{0, y / 2})
    assert(math.move_toward(vec3{-s, 0, 0}, vec3{s, y, 0}, s) == vec3{0, y / 2, 0})
    eye := vec3{0, 0, s}
    up := vec3{0, 1, 0}
    cam := math.look_at(eye, -eye, up)
    assert(cam == math.look_at(eye, vec3{}, up))
    assert(math.transform_point(cam, eye) == vec3{})
    p := math.perspective(1, 1, s / 2, s)
    assert(math.transform_point(p, vec3{0, 0, -s / 2}).z == 0)
    assert(math.transform_point(p, vec3{0, 0, -s}).z == 1)
    assert(math.transform_point(mat4{}, eye) == vec3{})
}
