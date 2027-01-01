package shape

import "std:math"
import "engine:internal/render"
import "viewport"

struct EllipseStroke {
    center, radii: vec2
    half: f32
}

// Offset the ellipse by its unit normal, which keeps the width equal along
// both axes. Neighbouring segments use the exact same pair of vertices.
fun ellipse_stroke_point(c: &Canvas, stroke: &EllipseStroke, angle: f32) -> vec2[2] {
    direction := vec2{math.cos(angle), math.sin(angle)}
    radius := stroke.radii * direction
    normal := vec2{stroke.radii.y, stroke.radii.x} * direction
    normal *= stroke.half / math.length(normal)
    return {
        point(c, stroke.center + radius + normal),
        point(c, stroke.center + radius - normal)
    }
}

// A connected, centred stroke with butt ends. A signed span of one turn
// closes the seam exactly. Angle and span are measured in degrees.
pub fun ellipse_arc(c: *Canvas, center, radii: &vec2, start, span, width: f32, color: &vec4, segments: int = 0) {
    if !(radii.x > 0 && radii.y > 0 && width > 0 && math.abs(span) > 0 && start - start == 0 && span - span == 0) {
        return
    }
    half := width / 2
    extent := radii + vec2{half, half}
    if !(extent.x - extent.x == 0 && extent.y - extent.y == 0 && center.x - center.x == 0 && center.y - center.y == 0) {
        return
    }
    if !visible_rect(c, viewport.Rect{center.x - extent.x, center.y - extent.y, 2 * extent.x, 2 * extent.y}) {
        return
    }
    degrees := math.clamp(span, f32(-360), f32(360))
    count := segments > 0 ? math.clamp(segments, 3, 4096) : curve_steps(c, math.max(extent.x, extent.y), degrees)
    stroke := EllipseStroke{center, radii, half}
    radians := f32(math.PI / 180)
    angle := math.mod(start, f32(360)) * radians
    step := degrees * radians / f32(count)
    closed := math.abs(degrees) == 360
    packed := render.rgba8(color)
    first := ellipse_stroke_point(c, stroke, angle)
    previous := first
    for i in 1..=count {
        next := closed && i == count ? first : ellipse_stroke_point(c, stroke, angle + step * f32(i))
        quad(*c, {pos: previous[0], rgba: packed}, {pos: previous[1], rgba: packed}, {pos: next[1], rgba: packed}, {pos: next[0], rgba: packed}, {})
        previous = next
    }
}
