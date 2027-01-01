package shape

import "std:math"

@test fun one_continuous_fringe_around_a_subpixel_ring() {
    c := empty_canvas()
    begin_frame(*c, 128, 128)
    p := vec2{64, 57}
    circle_lines_aa(*c, p, 15, 0.5)
    assert(c.batches.len == 1 && c.indices.len > 0)
    fringe, core := false, false
    for v in &c.vertices {
        opacity := v.rgba >> 24
        assert(opacity == 0 || opacity == 127 || opacity == 128)
        fringe = fringe || opacity == 0
        core = core || opacity > 0
        r := math.length(v.pos - p)
        assert(r > 13 && r < 15.6)
    }
    assert(fringe && core)
    // Points of the first cap must also be emitted by the closing segment.
    for j in &{
        0, 1, 7, 9
    } {
        shared := false
        for i in c.vertices.len - 12..c.vertices.len {
            shared = shared || c.vertices[j].pos == c.vertices[i].pos
        }
        assert(shared)
    }
    begin_frame(*c, 128, 128)
    circle_lines_aa(*c, p, 0)
    circle_lines_aa(*c, p, 4, 0)
    circle_lines_aa(*c, {-40, 30}, 2, 1)
    assert(c.indices.len == 0)
    circle_lines_aa(*c, p, 4, 6)
    assert(c.indices.len > 0)
}
