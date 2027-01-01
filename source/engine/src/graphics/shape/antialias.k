// One physical pixel of coverage, rather than blurring the primitive or scaling
// a raster icon. Core and fringe use the same Canvas clip/transform/batches.
package shape

import "std:math"
import "engine:internal/render"

pub fun line_aa(c: *Canvas, a, b: &vec2, width: f32, color: &vec4) {
    if !(width > 0) {
        return
    }
    d := b - a
    length := math.length(d)
    if !(length > 0) {
        return
    }
    normal := vec2{-d.y, d.x} * (width / (2 * length))
    pa, pb := point(c, a), point(c, b)
    delta := pb - pa
    screen_length := math.length(delta)
    if !(screen_length > 0) {
        return
    }
    n := vec2{-delta.y, delta.x} / screen_length
    half := math.abs(math.dot(point(c, a + normal) - pa, n))
    aa := 0.5 / pixel_scale(c)
    inside, outside := math.max(half - aa, f32(0)), half + aa
    rgba := render.rgba8(color)
    clear := rgba & 0xffffff
    if half < aa {
        rgba = (rgba & 0xffffff) | (u32(f32(rgba >> 24) * half / aa) << 24)
    }
    quad(*c, {pos: pa + n * inside, rgba: rgba}, {pos: pa - n * inside, rgba: rgba}, {pos: pb - n * inside, rgba: rgba}, {pos: pb + n * inside, rgba: rgba}, {})
    quad(*c, {pos: pa + n * inside, rgba: rgba}, {pos: pb + n * inside, rgba: rgba}, {pos: pb + n * outside, rgba: clear}, {pos: pa + n * outside, rgba: clear}, {})
    quad(*c, {pos: pa - n * inside, rgba: rgba}, {pos: pa - n * outside, rgba: clear}, {pos: pb - n * outside, rgba: clear}, {pos: pb - n * inside, rgba: rgba}, {})
}

fun stroke_join(before, at, after: &vec2) -> vec2 {
    a, b := at - before, after - at
    la, lb := math.length(a), math.length(b)
    if la <= 0 && lb <= 0 {
        return {}
    }
    if la <= 0 {
        return vec2{-b.y, b.x} / lb
    }
    if lb <= 0 {
        return vec2{-a.y, a.x} / la
    }
    return path_aa_join(vec2{-a.y, a.x} / la, vec2{-b.y, b.x} / lb)
}

// Adjacent segments calculate the same four vertices at their shared joint.
// A separate bevel triangle would put a T-junction into the opaque core;
// subpixel raster rounding can open a one-pixel crack through a thick stroke.
pub fun connected_line_aa(c: *Canvas, before, a, b, after: &vec2, width: f32, color: &vec4) {
    if !(width > 0) || a == b {
        return
    }
    if width * screen_scale(c) < 1 {
        line_aa(*c, a, b, width, color)
        return
    }
    pa, pb := point(c, a), point(c, b)
    start, end := stroke_join(before, a, b), stroke_join(a, b, after)
    screen_start := stroke_join(point(c, before), pa, pb)
    screen_end := stroke_join(pa, pb, point(c, after))
    aa := 0.5 / pixel_scale(c)
    ai, ao := point(c, a + start * (width / 2)) - screen_start * aa, point(c, a + start * (width / 2)) + screen_start * aa
    bi, bo := point(c, b + end * (width / 2)) - screen_end * aa, point(c, b + end * (width / 2)) + screen_end * aa
    ci, co := point(c, a - start * (width / 2)) + screen_start * aa, point(c, a - start * (width / 2)) - screen_start * aa
    di, do := point(c, b - end * (width / 2)) + screen_end * aa, point(c, b - end * (width / 2)) - screen_end * aa
    rgba := render.rgba8(color)
    clear := rgba & 0xffffff
    quad(*c, {pos: ai, rgba: rgba}, {pos: ci, rgba: rgba}, {pos: di, rgba: rgba}, {pos: bi, rgba: rgba}, {})
    quad(*c, {pos: ai, rgba: rgba}, {pos: bi, rgba: rgba}, {pos: bo, rgba: clear}, {pos: ao, rgba: clear}, {})
    quad(*c, {pos: ci, rgba: rgba}, {pos: co, rgba: clear}, {pos: do, rgba: clear}, {pos: di, rgba: rgba}, {})
}

// Draw shared joins, including the last-to-first join of a closed contour.
pub fun polyline_aa(c: *Canvas, points: &list[vec2], closed: bool, width: f32, color: &vec4) {
    if points.len < 2 || !(width > 0) {
        return
    }
    scale := screen_scale(c)
    if !(scale > 0) {
        return
    }
    // A subpixel stroke covers a fraction of a pixel. Keep its continuous
    // centreline and attenuate the coverage of the one-pixel footprint.
    ink := color
    ink.w *= math.min(width * scale, f32(1))
    pen := math.max(width, 1 / scale)
    count := closed ? points.len : points.len - 1
    for i in 0..count {
        previous := i == 0 ? (closed ? points.len - 1 : 0) : i - 1
        end := (i + 1) % points.len
        next := closed ? (i + 2) % points.len : math.min(i + 2, points.len - 1)
        connected_line_aa(*c, points[previous], points[i], points[end], points[next], pen, ink)
    }
}

pub fun ellipse_aa(c: *Canvas, center, radii: &vec2, color: &vec4) {
    if !(radii.x > 0 && radii.y > 0 && color.a > 0) || !primitive_color(color) {
        return
    }
    if !visible_rect(c, {center.x - radii.x, center.y - radii.y, radii.x * 2, radii.y * 2}) {
        return
    }
    corners: vec2[2] = {center - radii, center + radii}
    if !primitive_points(c, corners[0..2]) || path_cross(c.state.transform.x, c.state.transform.y) == 0 {
        return
    }
    steps := curve_steps(c, math.max(radii.x, radii.y))
    origin := point(c, center)
    rgba := render.rgba8(color)
    clear := rgba & 0xffffff
    aa := 0.5 / pixel_scale(c)
    // One centre and one inner/outer pair per sample. The closing sector
    // references the first pair, so even a 4096-step ellipse fits one batch.
    base := batch(*c, {}, 1 + steps * 2, steps * 9, effect_bounds(c, {}))
    c.vertices.push({pos: origin, rgba: rgba})
    for i in 0..steps {
        angle := f32(i) * f32(math.TAU) / f32(steps)
        x, y := math.cos(angle), math.sin(angle)
        p := point(c, center + vec2{radii.x * x, radii.y * y})
        tangent := c.state.transform.x * (-radii.x * y) + c.state.transform.y * (radii.y * x)
        n := vec2{tangent.y, -tangent.x}
        length := math.length(n)
        if length > 0 {
            n /= length
        } else {
            n = {}
        }
        if math.dot(n, p - origin) < 0 {
            n = -n
        }
        c.vertices.push({pos: p - n * aa, rgba: rgba})
        c.vertices.push({pos: p + n * aa, rgba: clear})
        rounded_sector(*c, base, i, steps)
    }
}
