package shape

import "std:math"

@test fun round_caps_keep_the_pen_width_and_a_one_pixel_fringe() {
    c := empty_canvas()
    begin_frame(*c, 128, 128, 2)
    translate(*c, {70, 40})
    scale(*c, {-1, 1})
    round_line_aa(*c, {0, 0}, {24, 0}, 4, {1, 1, 1, 0.5})
    assert(c.batches.len == 1 && c.indices.len > 0)
    left, right, solid, clear := false, false, false, false
    for v in &c.vertices {
        alpha := v.rgba >> 24
        if v.pos.y == 40 && v.pos.x >= 46 && v.pos.x <= 70 {
            continue
        }
        radius := math.length(v.pos - vec2{math.clamp(v.pos.x, f32(46), f32(70)), 40})
        assert(math.abs(radius - (alpha > 0 ? f32(1.75) : f32(2.25))) < 0.001)
        assert(alpha == 0 || alpha == 127 || alpha == 128)
        left = left || v.pos.x < 44
        right = right || v.pos.x > 72
        solid = solid || alpha > 0
        clear = clear || alpha == 0
    }
    assert(left && right && solid && clear)
}

@test fun a_rounded_join_stays_inside_the_pen_and_closes_without_caps() {
    c := empty_canvas()
    begin_frame(*c, 128, 128)
    ink := vec4{1, 1, 1, 1}
    round_polyline_aa(*c, {{24, 30}, {64, 30}, {64, 30}, {64, 72}, {24, 72}, {24, 30}}, 6, ink)
    assert(c.batches.len == 1 && c.vertices.len > 0)
    for v in &c.vertices {
        nearest := vec2{math.clamp(v.pos.x, f32(24), f32(64)), math.clamp(v.pos.y, f32(30), f32(72))}
        assert(math.length(v.pos - nearest) <= 3.501)
    }
    count := c.vertices.len
    begin_frame(*c, 128, 128)
    round_polyline_aa(*c, {{24, 30}, {24, 72}, {64, 72}, {64, 30}, {24, 30}}, 6, ink)
    assert(c.vertices.len == count)
    begin_frame(*c, 128, 128)
    round_line_aa(*c, {10, 20}, {10, 20}, 2, ink)
    round_polyline_aa(*c, {{10, 20}, {25, 10}}, 0, ink)
    round_line_aa(*c, {-20, 0}, {-10, 0}, 2, ink)
    assert(c.indices.len == 0)
    round_polyline_aa(*c, {{10, 20}, {25, 10}, {40, 30}}, 0.5, ink)
    assert(c.indices.len > 0)
    for v in &c.vertices {
        assert(v.rgba >> 24 <= 128)
    }
}

@test fun rounded_strokes_handle_backtracking_and_singular_transforms() {
    c := empty_canvas()
    ink := vec4{1, 1, 1, 0.5}
    begin_frame(*c, 100, 80)
    round_line_aa(*c, {10, 20}, {70, 20}, 6, ink)
    count := c.indices.len
    begin_frame(*c, 100, 80)
    round_polyline_aa(*c, {{10, 20}, {10, 20}, {70, 20}, {70, 20}, {10, 20}, {10, 20}}, 6, ink)
    assert(count > 0 && c.indices.len == count)
    begin_frame(*c, 100, 80)
    round_polyline_aa(*c, {{10, 20}, {70, 20}, {43, 20}, {43, 61}}, 6, ink)
    cap := false
    for v in &c.vertices {
        assert(v.pos.x >= 6.5 && v.pos.x <= 73.5 && v.pos.y >= 16.5 && v.pos.y <= 64.5)
        cap = cap || v.pos.x > 73
    }
    assert(cap)
    begin_frame(*c, 100, 80)
    scale(*c, {0, 1})
    round_line_aa(*c, {30, 10}, {30, 34}, 3, ink)
    assert(c.indices.len == 0)
}
