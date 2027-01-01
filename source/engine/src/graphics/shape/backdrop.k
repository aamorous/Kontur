// Screen-space texture clipped by a transformed rounded rectangle. Sampling
// position comes from the final vertex location, so dragging the pane reveals
// the part of the scene that is currently underneath it.
package shape

import "std:math"
import "engine:internal/render"
import "viewport"

fun mapped_pixel(pos, scale: &vec2, offset: f32, rgba: u32) -> render.Vertex {
    return {pos: pos, uv: {pos.x * scale.x, offset + pos.y * scale.y}, rgba: rgba}
}

pub fun backdrop(c: *Canvas, target: &render.Target, screen: &vec2, area: &viewport.Rect,
    radius: f32 = 0, opacity: f32 = 1) {
    if !(area.w > 0 && area.h > 0 && screen.x > 0 && screen.y > 0 && opacity > 0) ||
    !visible_rect(c, area) || target.texture == (render.Texture{}) {
        return
    }
    ratio := vec2{1 / screen.x, (target.flip_y ? f32(-1) : f32(1)) / screen.y}
    y0 := target.flip_y ? f32(1) : f32(0)
    r := math.clamp(radius, f32(0), math.min(area.w, area.h) * 0.5)
    ink := render.rgba8({1, 1, 1, math.min(opacity, f32(1))})
    if !(r > 0) {
        emit_quad(*c, mapped_pixel(point(c, {area.x, area.y}), ratio, y0, ink),
            mapped_pixel(point(c, {area.x + area.w, area.y}), ratio, y0, ink),
            mapped_pixel(point(c, {area.x + area.w, area.y + area.h}), ratio, y0, ink),
            mapped_pixel(point(c, {area.x, area.y + area.h}), ratio, y0, ink), target.texture)
        return
    }
    boundary := rounded_boundary(c, area, r, math.clamp(curve_steps(c, r, 90), 2, 32))
    if boundary.count < 3 {
        return
    }
    center := point(c, {area.x + area.w / 2, area.y + area.h / 2})
    base := batch(*c, target.texture, 1 + boundary.count * 2, boundary.count * 9)
    c.vertices.push(mapped_pixel(center, ratio, y0, ink))
    for i in 0..boundary.count {
        c.vertices.push(mapped_pixel(boundary.inner[i], ratio, y0, ink))
        c.vertices.push(mapped_pixel(boundary.outer[i], ratio, y0, ink & 0xffffff))
        a := base + 1 + 2 * i
        b := base + 1 + 2 * ((i + 1) % boundary.count)
        c.indices.push(u16(base))
        c.indices.push(u16(a))
        c.indices.push(u16(b))
        c.indices.push(u16(a))
        c.indices.push(u16(a + 1))
        c.indices.push(u16(b + 1))
        c.indices.push(u16(a))
        c.indices.push(u16(b + 1))
        c.indices.push(u16(b))
    }
}
