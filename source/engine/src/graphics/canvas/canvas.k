package canvas

import "system"
import "engine:internal/render"
import "shape"
import "viewport"

pub fun create(width, height: int, linear: bool = false, depth: bool = false) -> render.Target or string {
    return system.target(width, height, linear, depth)
}

pub fun free(target: &render.Target) -> void or string {
    return system.texture_free(target.texture)
}

pub fun begin(c: *shape.Canvas, target: &render.Target, clear: bool = true, color: &vec4 = {}) -> void or string {
    return shape.begin_target(*c, target, clear ? render.Load.Clear : render.Load.Load, color)
}

pub fun end(c: *shape.Canvas) -> void or string {
    return shape.end_target(*c)
}

pub fun size(target: &render.Target) -> vec2 {
    return {
        f32(target.width), f32(target.height)
    }
}

pub fun draw(c: *shape.Canvas, target: &render.Target, area: &viewport.Rect, tint: &vec4 = {1, 1, 1, 1}, uv: &viewport.Rect = {0, 0, 1, 1}, filter: &render.Filter = render.Filter.Default) {
    source := uv
    if target.flip_y {
        source.y = 1 - source.y
        source.h = -source.h
    }
    if filter != render.Filter.Default {
        shape.save(*c)
        shape.filter(*c, filter)
        shape.image(*c, target.texture, area, source, tint)
        _ = shape.restore(*c)
    }
    else {
        shape.image(*c, target.texture, area, source, tint)
    }
}
