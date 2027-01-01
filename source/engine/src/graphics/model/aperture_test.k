package model

import "engine:internal/gfx"

@test fun a_facade_opens_around_a_person_but_keeps_the_lintel_and_sides() {
    assert(facade_window({}, 0) == 0)
    assert(facade_window({0, 0.9}, 2.15) > 1.2)
    assert(facade_window({0.46, 0.55}, 2.15) > 1.2)
    assert(facade_window({1.55, 0}, 2.15) < 0.17)
    assert(facade_window({0, 1.55}, 2.15) > 0.6)
    assert(facade_window({0, -2.25}, 2.15) < 0.17)
}

@test fun a_local_window_keeps_the_rest_of_the_object_visible() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 4 * (256 + 3))?
    defer close(*r)
    r.active = true
    r.camera = camera_iso({})
    m := mesh(*r, {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}, {0, 1, 2})?
    begin(*r, 360, 640)
    sight_lines(*r, {centre: {3, 0, -7}, radius: 2}, {centre: {8, 1, 0}, radius: 1})
    assert(r.primary_sight == vec4{3, 0, -7, 0.25} && r.secondary_sight == vec4{8, 1, 0, 1})
    r.ink = {1, 0.5}
    for ink in &Paint {
        start := r.queue.len
        draw(*r, m, identity(), paint: ink, dissolve: 1, cast_shadow: false, aperture: Aperture.Primary)?
        draw(*r, m, identity(), paint: ink, dissolve: 0.625, aperture: Aperture.Secondary)?
        draw(*r, m, identity(), paint: ink, dissolve: 1, cast_shadow: false, aperture: Aperture.Facade)?
        draw(*r, m, identity(), paint: ink, dissolve: 1, cast_shadow: false)?
        assert(r.queue.len == start + 3)
        base := 1 + 2 * f32(int(ink))
        assert(r.queue[start].visible && r.queue[start].instance.n0.w == base + 9)
        assert(r.queue[start + 1].visible && r.queue[start + 1].instance.n0.w == base + 16.625)
        assert(r.queue[start + 2].visible && r.queue[start + 2].instance.n0.w == base + 33)
        for i in 0..256 {
            prior := f32(i) / 255
            alpha := 1 - prior
            draw(*r, m, identity(), paint: ink, aperture: Aperture.Pair, dissolve: alpha, secondary_dissolve: prior)?
            item := &r.queue[r.queue.len - 1]
            assert(item.visible && item.veil == (ink == Paint.Plain))
            code := item.instance.n0.w
            if i == 0 {
                assert(code == base + 9)
            } else if i == 255 {
                assert(code == base + 17)
            } else {
                block := int((code - 0.5) * 0.125)
                weight := code - 8 * f32(block) - base
                assert(block == 5 + i && weight > alpha - 0.00013 && weight < alpha + 0.00013)
            }
        }
    }
    switch draw(*r, m, identity(), aperture: Aperture.Primary, dissolve: 1, secondary_dissolve: 0.2) {
    case ok:
        assert(false)
    case fail:
    }
    begin(*r, 640, 360)
    assert(r.primary_sight == vec4{} && r.secondary_sight == vec4{})
    sight_lines(*r, {centre: {1, 2, 3}, radius: -1})
    assert(r.primary_sight == vec4{})
    return ok
}

@test fun veil_batches_form_one_range_after_receivers_and_before_blended_layers() {
    r := empty_renderer()
    for i in 0..24 {
        r.queue.push({mesh_key: 50 - i, transparent: i % 3 == 1, veil: i % 3 == 0, depth: f32(i)})
    }
    order(*r)
    for i, id in &r.order {
        q := r.queue[id]
        assert(q.veil == (i >= 8 && i < 16))
        assert(q.transparent == (i >= 16))
        if i % 8 != 0 {
            assert(id < r.order[i - 1])
        }
    }
}
