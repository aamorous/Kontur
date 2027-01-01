package model

import "std:math"

@test fun the_recess_moves_opposite_the_observer_and_ignores_an_orthographic_pan() -> void or string {
    eye := camera_iso({1, 3, 2}, 10, 45, 0, 47)
    a := recess_uv(eye, {}, {2, 0, 0}, {0, 1, 0}, 0.25, {2, 2}) or return fail "no window"
    assert(math.abs(a.x - 0.1875) < 0.0001 && a.y == 0.25 && a.z == 0.5 && a.w == 0.5)
    b := recess_uv(eye, {139, 272, -20}, {2, 0, 0}, {0, 1, 0}, 0.25, {2, 2}) or return fail "pan"
    assert(a == b)
    reverse := camera_iso({}, 10, 180, 0)
    if _ := recess_uv(reverse, {}, {2, 0, 0}, {0, 1, 0}, 0.25, {2, 2}) {
        assert(false)
    }
    return ok
}

@test fun perspective_recess_matches_both_corner_rays_and_oblique_views_stay_on_the_backing() -> void or string {
    eye := camera_look({1, 0.5, 4}, {})
    // Top right maps to (1, .5, -1). Bottom left maps to (-1.5, -.75, -1).
    uv := recess_uv(eye, {}, {2, 0, 0}, {0, 1, 0}, 1, {2, 2}) or return fail "perspective"
    assert(uv == vec4{0.125, 0.125, 0.625, 0.625})
    for i in 0..179 {
        for tilt in 0..9 {
            cam := camera_iso({}, 22, f32(i - 89), f32(tilt * 10))
            one := recess_uv(cam, {}, {1, 0, 0}, {0, 1, 0}, 0.18, {1.7, 1.8}) or return fail "grazing"
            assert(one.x >= -0.0001 && one.y >= -0.0001 && one.x + one.z <= 1.0001 && one.y + one.w <= 1.0001)
        }
    }
    return ok
}
