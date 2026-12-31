import "std:math"

@test fun vectors_at_extreme_scales() {
    for s in & {math.exp2(f32(-80)), f32(1), math.exp2(f32(64)), math.exp2(f32(127))} {
        assert(math.project(vec2{3, 4}, vec2{s, 0}) == vec2{3, 0})
        assert(math.project(vec3{3, 4, 5}, vec3{s, 0, 0}) == vec3{3, 0, 0})
        assert(math.angle_between(vec2{s, 0}, vec2{0, s}) == f32(math.PI / 2))
        assert(math.angle_between(vec3{s, 0, 0}, vec3{0, s, 0}) == f32(math.PI / 2))
        assert(math.reflect(vec2{s, 1}, vec2{1, 0}) == vec2{-s, 1})
        assert(math.reflect(vec3{s, 1, 2}, vec3{1, 0, 0}) == vec3{-s, 1, 2})
        assert(math.move_toward(vec2{-s, 0}, vec2{s, 0}, s) == vec2{})
        assert(math.move_toward(vec3{-s, 0, 0}, vec3{s, 0, 0}, s) == vec3{})
        q := quat{0, 0, 0, s}
        assert(q * math.inverse(q) == math.identity_quat())
    }
    assert(math.project(vec2{1, 2}, vec2{}) == vec2{})
    assert(math.angle_between(vec3{}, vec3{1, 0, 0}) == 0)
    assert(math.inverse(quat{}) == math.identity_quat())
}

@test fun invert_and_project() {
    i := math.identity4()
    for s in & {math.exp2(f32(-80)), f32(1), math.exp2(f32(64))} {
        m := i * s
        inv := math.inverse(m) or mat4{}
        assert(m * inv == i)
        p := math.perspective(1, 1, s, 2 * s)
        assert(math.transform_point(p, vec3{0, 0, -s}).z == 0)
        assert(math.transform_point(p, vec3{0, 0, -2 * s}).z == 1)
    }
    if _ := math.inverse(mat4{}) {
        assert(false)
    }
    s := math.exp2(f32(126))
    m := math.ortho(2 * s, 3 * s, -3 * s, -2 * s, 1, 2)
    assert(math.transform_point(m, vec3{2 * s, -3 * s, -1}) == vec3{-1, -1, 0})
    assert(math.transform_point(m, vec3{3 * s, -2 * s, -2}) == vec3{1, 1, 1})
}
