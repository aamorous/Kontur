package shape

import "std:math"
import "engine:internal/render"
import "viewport"

@test fun corner_colors_follow_the_textured_quad_through_transform_and_clip() {
    c := empty_canvas()
    begin_frame(*c, 100, 160)
    clip(*c, {4, 8, 64, 64})
    translate(*c, {4, 8})
    texture := render.Texture{index: 2, generation: 1}
    uv := viewport.Rect{0.25, 0.5, 0.25, 0.375}
    colors: vec4[4] = {{1, 1, 1, 0}, {1, 1, 1, 0.25}, {1, 1, 1, 0.5}, {1, 1, 1, 1}}
    image_colors(*c, texture, {0, 0, 20, 32}, uv, colors)
    image_colors(*c, texture, {71, 0, 8, 8}, uv, colors)
    assert(c.vertices.len == 4 && c.indices.len == 6 && c.batches.len == 1)
    assert(c.vertices[0].pos == vec2{4, 8} && c.vertices[2].pos == vec2{24, 40})
    assert(c.vertices[1].uv == vec2{0.5, 0.5} && c.vertices[3].uv == vec2{0.25, 0.875})
    translate(*c, {40, 0})
    rotate(*c, 1.5707963268)
    image_colors(*c, texture, {0, 0, 20, 32}, uv, colors)
    assert(c.vertices.len == 8 && c.indices.len == 12 && c.batches.len == 1)
    assert(math.length(c.vertices[6].pos - vec2{12, 28}) < 0.0001)
    for i in 0..4 {
        assert(c.vertices[i + 4].uv == c.vertices[i].uv)
        assert(c.vertices[i + 4].rgba == c.vertices[i].rgba)
        assert(c.vertices[i].rgba == render.rgba8(colors[i]))
    }
}
