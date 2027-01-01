package model

import "std:math"

@test fun miters_keep_post_edges_vertical_and_each_end_on_its_plane() {
    j := Miter{length: 3, start: -0.2, end: 0.6, rise: 0.96}
    for x in &{
        f32(-0.81), 0, 0.576, 1.542
    } {
        for height in &{
            f32(-0.49), 2.36, 5.51
        } {
            a := miter_point({x, height, -1.5}, j)
            b := miter_point({x, height, 1.5}, j)
            assert(a.x == x && math.abs(a.z + 1.5 - x * j.start) < 0.00001)
            assert(b.x == x && math.abs(b.z - 1.5 - x * j.end) < 0.00001)
            assert(math.abs(b.y - a.y - j.rise) < 0.00001)
        }
    }
    assert(miter_point({7, 5, -3}, {}) == vec3{7, 5, -3})
}

@test fun palette_joint_uses_the_original_position_and_normal_frames() -> void or string {
    j := Miter{3, -0.32, 0.514, -0.89}
    for rot in &{
        vec3{0, 72, 0}, vec3{-14, 154, 27}
    } {
        t := Transform{position: {-11.42, 3.328, 1.441}, rotation: rot, scale: {1.8, 1.316, 0.641}}
        basis := instance(t, {1, 1, 1, 1}, {1, 0, 1, 20})
        i := basis
        i.n2.w = 329
        pad := set_miter(*i, j, {-0.834, -0.418, -1.53}, {1.582, 5.813, 1.55})?
        assert(i.n2.w == 2377 && i.uv_rect.x == 1 && i.uv_rect.w == 20)
        along := vec3{i.m0.z, i.m1.z, i.m2.z}
        up := vec3{i.m0.y, i.m1.y, i.m2.y}
        rise := math.dot(along, vec3{i.n0.y, i.n1.y, i.n2.y})
        assert(math.abs(pad.y - math.abs(rise)) < 0.00001)
        for x in &{
            f32(-0.834), 0.19, 1.582
        } {
            for z in &{
                f32(-1.53), 0.346, 1.55
            } {
                p := vec3{x, 4.537, z}
                skew := i.uv_rect.y + i.uv_rect.z * z
                world := transformed(p, i) + (along - up * rise) * (x * skew)
                assert(math.abs(x * skew) <= pad.x + 0.0001)
                assert(math.length(world - transformed(miter_point(p, j), basis)) < 0.00001)
                nx, ny, nz := f32(0.4), f32(0.33), f32(-0.71)
                nz2 := (nz - rise * ny) / (1 + i.uv_rect.z * x)
                nx2 := nx - skew * nz2
                assert(math.abs(nx2 + nz2 * skew - nx) < 0.00001)
                assert(math.abs(ny * rise + nz2 * (1 + i.uv_rect.z * x) - nz) < 0.00001)
            }
        }
    }
    return ok
}

@test fun crossing_joint_planes_are_rejected_before_submission() {
    i := instance(identity(), {1, 1, 1, 1}, {1, 0, 1, 20})
    for j in &{
        Miter{0, 1, 1, 0}, Miter{1, 1, -1, 0}, Miter{2, -1, 1, 0}
    } {
        switch set_miter(*i, j, {-1, 0, -1}, {1, 2, 1}) {
        case ok:
            assert(false)
        case fail:
            assert(i.n2.w == 0)
        }
    }
}
