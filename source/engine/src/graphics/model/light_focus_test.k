package model

@test fun local_lights_keep_their_original_order_until_focus_is_requested() {
    r := empty_renderer()
    for i in 0..9 {
        point_light(*r, {f32(i), 1, 0}, {1, 1, 1}, 2)
    }
    assert(r.point_count == 8 && r.point_pos[0].x == 0 && r.point_pos[7].x == 7)
    clear_lights(*r)
    prioritize_lights(*r, {8, 1, 0})
    for i in 0..9 {
        point_light(*r, {f32(i), 1, 0}, {1, 1, 1}, 2)
    }
    assert(r.point_count == 8 && r.point_pos[0].x == 8 && r.light_focus.cutoff == 7)
    clear_lights(*r)
    assert(!r.light_focus.enabled && !r.light_focus.overflow && r.point_count == 0)
}

@test fun focusing_lights_preserves_capsules_and_repeated_render_passes() {
    r := empty_renderer()
    prioritize_lights(*r, {}, 2)
    capsule_shadow(*r, {0, 0, 0}, {1, 1, 1}, 1)
    point_light(*r, {1, 0, 0}, {1, 0, 0}, 1, 0)
    for i in 0..11 {
        x := 10 - i
        point_light(*r, {f32(x), 0, 0}, {1, 0, 0}, 2)
    }
    assert(r.point_count == 8 && r.point_pos[0].w == -1 && r.light_focus.cutoff == 6)
    colors := light_colors(&r)
    again := light_colors(&r)
    assert(colors[0] == r.point_col[0])
    for i in 1..8 {
        assert(r.point_pos[i].x < 7 && colors[i] == again[i])
        assert(r.point_col[i].w == 1)
        if r.point_pos[i].x == 6 {
            assert(colors[i].w > 0.5 && colors[i].w < 0.6)
        } else {
            assert(colors[i].w == 1)
        }
    }
    point_light(*r, {7, 0, 0}, {1, 1, 1}, 8)
    assert(r.light_focus.cutoff == 5)
}
