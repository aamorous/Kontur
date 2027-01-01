// Game primitives use local coordinates and the ordinary Canvas state. Angular
// helpers take degrees; rotate() continues to take radians.
package shape

import "std:math"
import "engine:internal/render"
import "viewport"

const PRIMITIVE_STEPS = 4096
const PRIMITIVE_POINTS = 16384
const PRIMITIVE_FLOAT_MAX: f64 = 3.4028234663852886e38

struct PrimitiveXY {
    x, y: f64
}

fun primitive_finite(n: f64) -> bool {
    return n == n && n - n == 0
}

fun primitive_color(color: &vec4) -> bool {
    return primitive_finite(color.x) && primitive_finite(color.y) && primitive_finite(color.z) && primitive_finite(color.w)
}

file fun primitive_xy(p: &vec2) -> PrimitiveXY {
    return {
        f64(p.x), f64(p.y)
    }
}

file fun primitive_project(c: &Canvas, p: &PrimitiveXY) -> vec2? {
    t := c.state.transform
    x := f64(t.offset.x) + f64(t.x.x) * p.x + f64(t.y.x) * p.y
    y := f64(t.offset.y) + f64(t.x.y) * p.x + f64(t.y.y) * p.y
    if !(x >= -PRIMITIVE_FLOAT_MAX && x <= PRIMITIVE_FLOAT_MAX && y >= -PRIMITIVE_FLOAT_MAX && y <= PRIMITIVE_FLOAT_MAX) {
        return none
    }
    return vec2{f32(x), f32(y)}
}

file fun primitive_bounds(c: &Canvas, lo, hi: &PrimitiveXY) -> bool {
    if !(primitive_finite(lo.x) && primitive_finite(lo.y) && primitive_finite(hi.x) && primitive_finite(hi.y)) {
        return false
    }
    _ = primitive_project(c, lo) or return false
    _ = primitive_project(c, hi) or return false
    _ = primitive_project(c, {lo.x, hi.y}) or return false
    _ = primitive_project(c, {hi.x, lo.y}) or return false
    return true
}

fun primitive_points(c: &Canvas, points: &list[vec2], width: f32 = 0) -> bool {
    if points.len == 0 || points.len > PRIMITIVE_POINTS || !primitive_finite(width) {
        return false
    }
    lo, hi := primitive_xy(points[0]), primitive_xy(points[0])
    for p in &points {
        if !primitive_finite(p.x) || !primitive_finite(p.y) {
            return false
        }
        lo = {math.min(lo.x, f64(p.x)), math.min(lo.y, f64(p.y))}
        hi = {math.max(hi.x, f64(p.x)), math.max(hi.y, f64(p.y))}
    }
    half := f64(width) / 2
    return primitive_bounds(c, {lo.x - half, lo.y - half}, {hi.x + half, hi.y + half})
}

file fun primitive_triangle(c: *Canvas, a, b, d: &vec2, ca, cb, cd: u32) {
    cross := (f64(b.x) - f64(a.x)) * (f64(d.y) - f64(a.y)) - (f64(b.y) - f64(a.y)) * (f64(d.x) - f64(a.x))
    if cross == 0 {
        return
    }
    lo := vec2{math.min(a.x, math.min(b.x, d.x)), math.min(a.y, math.min(b.y, d.y))}
    hi := vec2{math.max(a.x, math.max(b.x, d.x)), math.max(a.y, math.max(b.y, d.y))}
    if !visible(c, lo, hi) {
        return
    }
    base := batch(*c, {}, 3, 3, effect_bounds(c, {}))
    c.vertices.push({pos: a, rgba: ca})
    c.vertices.push({pos: b, rgba: cb})
    c.vertices.push({pos: d, rgba: cd})
    c.indices.push(u16(base))
    c.indices.push(u16(base + 1))
    c.indices.push(u16(base + 2))
}

file fun primitive_segment(c: *Canvas, a, b: &PrimitiveXY, width: f32, rgba: u32) {
    dx, dy := b.x - a.x, b.y - a.y
    length := math.hypot(dx, dy)
    if !(length > 0) {
        return
    }
    half := f64(width) / 2
    nx, ny := -dy / length * half, dx / length * half
    p := primitive_project(c, {a.x + nx, a.y + ny})?
    q := primitive_project(c, {b.x + nx, b.y + ny})?
    r := primitive_project(c, {b.x - nx, b.y - ny})?
    s := primitive_project(c, {a.x - nx, a.y - ny})?
    quad(*c, {pos: p, rgba: rgba}, {pos: q, rgba: rgba}, {pos: r, rgba: rgba}, {pos: s, rgba: rgba}, {})
}

// Open, butt-ended segments. As in Odin, corners do not add miter/round joins.
pub fun polyline(c: *Canvas, points: &list[vec2], width: f32 = 1, color: &vec4 = {1, 1, 1, 1}) {
    if points.len < 2 || !(width > 0) || !primitive_color(color) || !primitive_points(c, points, width) {
        return
    }
    rgba := render.rgba8(color)
    for i in 1..points.len {
        primitive_segment(*c, primitive_xy(points[i - 1]), primitive_xy(points[i]), width, rgba)
    }
}

pub fun triangle_lines(c: *Canvas, a, b, d: &vec2, width: f32 = 1, color: &vec4 = {1, 1, 1, 1}) {
    points: vec2[4] = {a, b, d, a}
    polyline(*c, points[0..4], width, color)
}

// Input points describe a convex boundary in either winding order.
pub fun convex(c: *Canvas, points: &list[vec2], color: &vec4 = {1, 1, 1, 1}) {
    if points.len < 3 || !primitive_color(color) || !primitive_points(c, points) {
        return
    }
    rgba := render.rgba8(color)
    a := primitive_project(c, primitive_xy(points[0]))?
    b := primitive_project(c, primitive_xy(points[1]))?
    for i in 2..points.len {
        d := primitive_project(c, primitive_xy(points[i]))?
        primitive_triangle(*c, a, b, d, rgba, rgba, rgba)
        b = d
    }
}

file fun primitive_pixel_scale(c: &Canvas) -> f64 {
    if c.pass.width > 0 && c.pass.view.x > 0 && c.pass.view.y > 0 {
        return math.max(f64(c.pass.width) / f64(c.pass.view.x), f64(c.pass.height) / f64(c.pass.view.y))
    }
    return c.pixel_ratio > 0 && primitive_finite(c.pixel_ratio) ? f64(c.pixel_ratio) : 1.0
}

// A conservative affine scale, computed wide so a large finite transform cannot
// overflow before the tessellation limit is applied.
file fun primitive_scale(c: &Canvas) -> f64 {
    t := c.state.transform
    return (math.hypot(f64(t.x.x), f64(t.x.y)) + math.hypot(f64(t.y.x), f64(t.y.y))) * primitive_pixel_scale(c)
}

file fun primitive_steps(c: &Canvas, radius, span: f64, requested: int) -> int {
    minimum := math.abs(span) >= 360 ? 3 : 1
    if requested != 0 {
        return math.clamp(requested, minimum, PRIMITIVE_STEPS)
    }
    physical := radius * primitive_scale(c)
    if physical <= 0.5 {
        return math.max(minimum, 1)
    }
    angle := 2 * math.acos(math.clamp(1 - 0.5 / physical, -1.0, 1.0))
    if !(angle > 0) {
        return PRIMITIVE_STEPS
    }
    count := math.ceil(math.abs(span) * (math.PI / 180) / angle)
    // Bound the float before converting it to int, including enormous radii.
    return int(math.clamp(count, f64(minimum), f64(PRIMITIVE_STEPS)))
}

file fun primitive_radial(center: &vec2, radius, degrees: f64) -> PrimitiveXY {
    angle := degrees * (math.PI / 180)
    return {
        f64(center.x) + radius * math.cos(angle), f64(center.y) + radius * math.sin(angle)
    }
}

file fun primitive_round(c: &Canvas, center: &vec2, radius: f32) -> bool {
    if !(radius > 0) || !primitive_finite(radius) {
        return false
    }
    return primitive_bounds(c, {f64(center.x) - f64(radius), f64(center.y) - f64(radius)}, {f64(center.x) + f64(radius), f64(center.y) + f64(radius)})
}

file fun primitive_fan(c: *Canvas, center: &vec2, radius, start, span: f64, inner, outer: u32, steps: int) {
    origin := primitive_project(c, primitive_xy(center))?
    previous := primitive_project(c, primitive_radial(center, radius, start))?
    for i in 1..=steps {
        angle := i == steps && math.abs(span) == 360 ? start : start + span * f64(i) / f64(steps)
        next := primitive_project(c, primitive_radial(center, radius, angle))?
        primitive_triangle(*c, origin, previous, next, inner, outer, outer)
        previous = next
    }
}

file fun primitive_band(c: *Canvas, center: &vec2, inner, outer, start, span: f64, rgba: u32, steps: int) {
    if inner == 0 {
        primitive_fan(*c, center, outer, start, span, rgba, rgba, steps)
        return
    }
    a := primitive_project(c, primitive_radial(center, outer, start))?
    d := primitive_project(c, primitive_radial(center, inner, start))?
    for i in 1..=steps {
        angle := i == steps && math.abs(span) == 360 ? start : start + span * f64(i) / f64(steps)
        b := primitive_project(c, primitive_radial(center, outer, angle))?
        e := primitive_project(c, primitive_radial(center, inner, angle))?
        quad(*c, {pos: a, rgba: rgba}, {pos: b, rgba: rgba}, {pos: e, rgba: rgba}, {pos: d, rgba: rgba}, {})
        a = b
        d = e
    }
}

pub fun circle(c: *Canvas, center: &vec2, radius: f32, color: &vec4 = {1, 1, 1, 1}, segments: int = 0) {
    circle_gradient(*c, center, radius, color, color, segments)
}

pub fun circle_gradient(c: *Canvas, center: &vec2, radius: f32, inner, outer: &vec4, segments: int = 0) {
    if !primitive_color(inner) || !primitive_color(outer) || !primitive_round(c, center, radius) {
        return
    }
    primitive_fan(*c, center, f64(radius), 0, 360, render.rgba8(inner), render.rgba8(outer), primitive_steps(c, f64(radius), 360, segments))
}

pub fun circle_lines(c: *Canvas, center: &vec2, radius: f32, width: f32 = 1, color: &vec4 = {1, 1, 1, 1}, segments: int = 0) {
    if !(width > 0) || !primitive_finite(width) || !primitive_color(color) || !primitive_round(c, center, radius) {
        return
    }
    primitive_band(*c, center, math.max(f64(radius) - f64(width), 0.0), f64(radius), 0, 360, render.rgba8(color), primitive_steps(c, f64(radius), 360, segments))
}

// Like circle_lines, keep the radius at the outer edge of the pen. Stream
// one closed contour without a per-ring allocation. A shared join on either
// side of the seam also keeps translucent, subpixel outlines even.
pub fun circle_lines_aa(c: *Canvas, center: &vec2, radius: f32, width: f32 = 1, color: &vec4 = {1, 1, 1, 1}) {
    if !(width > 0) || !primitive_finite(width) || !primitive_color(color) || !primitive_round(c, center, radius) {
        return
    }
    scale := screen_scale(c)
    if !(scale > 0) || !primitive_finite(scale) {
        return
    }
    ink := color
    ink.w *= math.min(f32(1), width * scale)
    pen := math.max(width, 1 / scale)
    if pen >= radius {
        ellipse_aa(*c, center, {radius, radius}, ink)
        return
    }
    middle := radius - pen * 0.5
    count := curve_steps(c, radius)
    step := f32(math.TAU) / f32(count)
    start := center + vec2{middle, 0}
    previous := center + vec2{math.cos(step * f32(count - 1)), math.sin(step * f32(count - 1))} * middle
    a := start
    b := center + vec2{math.cos(step), math.sin(step)} * middle
    for i in 0..count {
        angle := step * f32((i + 2) % count)
        next := center + vec2{math.cos(angle), math.sin(angle)} * middle
        connected_line_aa(*c, previous, a, b, next, pen, ink)
        previous, a, b = a, b, next
    }
}

// The signed to-from span is preserved, including crossing zero. Additional
// revolutions are clamped to one turn; identical angles draw nothing.
pub fun sector(c: *Canvas, center: &vec2, radius, from, to: f32, color: &vec4 = {1, 1, 1, 1}, segments: int = 0) {
    if !primitive_finite(from) || !primitive_finite(to) || !primitive_color(color) || !primitive_round(c, center, radius) {
        return
    }
    span := math.clamp(f64(to) - f64(from), -360.0, 360.0)
    if span == 0 {
        return
    }
    primitive_fan(*c, center, f64(radius), math.mod(f64(from), 360.0), span, render.rgba8(color), render.rgba8(color), primitive_steps(c, f64(radius), span, segments))
}

pub fun ring(c: *Canvas, center: &vec2, inner, outer: f32, from: f32 = 0, to: f32 = 360, color: &vec4 = {1, 1, 1, 1}, segments: int = 0) {
    if !(inner >= 0 && inner < outer) || !primitive_finite(from) || !primitive_finite(to) || !primitive_color(color) || !primitive_round(c, center, outer) {
        return
    }
    span := math.clamp(f64(to) - f64(from), -360.0, 360.0)
    if span == 0 {
        return
    }
    primitive_band(*c, center, f64(inner), f64(outer), math.mod(f64(from), 360.0), span, render.rgba8(color), primitive_steps(c, f64(outer), span, segments))
}

pub fun polygon(c: *Canvas, center: &vec2, sides: int, radius: f32, rotation: f32 = 0, color: &vec4 = {1, 1, 1, 1}) {
    if !primitive_finite(rotation) || !primitive_color(color) || !primitive_round(c, center, radius) {
        return
    }
    n := math.clamp(sides, 3, PRIMITIVE_STEPS)
    rgba := render.rgba8(color)
    primitive_fan(*c, center, f64(radius), math.mod(f64(rotation), 360.0), 360, rgba, rgba, n)
}

// Radius describes the outer corners. Width is the perpendicular distance
// between polygon edges, not the radial distance between corresponding corners.
pub fun polygon_lines(c: *Canvas, center: &vec2, sides: int, radius: f32, width: f32 = 1, color: &vec4 = {1, 1, 1, 1}, rotation: f32 = 0) {
    if !(width > 0) || !primitive_finite(width) || !primitive_finite(rotation) || !primitive_color(color) || !primitive_round(c, center, radius) {
        return
    }
    n := math.clamp(sides, 3, PRIMITIVE_STEPS)
    inner := math.max(f64(radius) - f64(width) / math.cos(math.PI / f64(n)), 0.0)
    primitive_band(*c, center, inner, f64(radius), math.mod(f64(rotation), 360.0), 360, render.rgba8(color), n)
}

file fun primitive_mix(a, b: &PrimitiveXY, t: f64) -> PrimitiveXY {
    return {
        a.x * (1 - t) + b.x * t, a.y * (1 - t) + b.y * t
    }
}

// Open cubic stroke; the last point is never connected back to the first.
pub fun bezier(c: *Canvas, a, control, control2, b: &vec2, width: f32 = 1, color: &vec4 = {1, 1, 1, 1}, segments: int = 0) {
    points: vec2[4] = {a, control, control2, b}
    if !(width > 0) || !primitive_color(color) || !primitive_points(c, points[0..4], width) {
        return
    }
    p0, p1, p2, p3 := primitive_xy(a), primitive_xy(control), primitive_xy(control2), primitive_xy(b)
    steps := math.clamp(segments, 1, PRIMITIVE_STEPS)
    if segments == 0 {
        length := math.hypot(p1.x - p0.x, p1.y - p0.y) + math.hypot(p2.x - p1.x, p2.y - p1.y) + math.hypot(p3.x - p2.x, p3.y - p2.y)
        steps = int(math.clamp(math.ceil(length * primitive_scale(c) / 4), 4.0, 256.0))
    }
    rgba := render.rgba8(color)
    previous := p0
    for i in 1..=steps {
        t := f64(i) / f64(steps)
        left := primitive_mix(primitive_mix(p0, p1, t), primitive_mix(p1, p2, t), t)
        right := primitive_mix(primitive_mix(p1, p2, t), primitive_mix(p2, p3, t), t)
        next := i == steps ? p3 : primitive_mix(left, right, t)
        primitive_segment(*c, previous, next, width, rgba)
        previous = next
    }
}

file fun primitive_patch(patch: &NineSlice) -> bool {
    return patch.size.x > 0 && patch.size.y > 0 && primitive_finite(patch.size.x) && primitive_finite(patch.size.y) &&
    primitive_color(patch.borders) && primitive_finite(patch.scale) && primitive_finite(patch.uv.x) && primitive_finite(patch.uv.y) &&
    primitive_finite(patch.uv.w) && primitive_finite(patch.uv.h)
}

file fun primitive_rect(c: *Canvas, area: &viewport.Rect, color: &vec4) {
    x, y := f64(area.x), f64(area.y)
    w, h := f64(area.w), f64(area.h)
    a := primitive_project(c, {x, y})?
    b := primitive_project(c, {x + w, y})?
    d := primitive_project(c, {x + w, y + h})?
    e := primitive_project(c, {x, y + h})?
    rgba := render.rgba8(color)
    quad(*c, {pos: a, rgba: rgba}, {pos: b, rgba: rgba}, {pos: d, rgba: rgba}, {pos: e, rgba: rgba}, {})
}

// A clamped horizontal fill over a track. Typed optional patches use the same
// nine-slice sizing as sprites; an absent patch draws the corresponding color.
pub fun bar(c: *Canvas, area: &viewport.Rect, t: f32, fill: &vec4 = {1, 1, 1, 1}, back: &vec4 = {0, 0, 0, 0.6}, inset: f32 = 0, track: &NineSlice? = none, fill_patch: &NineSlice? = none) {
    if !primitive_finite(t) || !primitive_finite(inset) || !primitive_color(fill) || !primitive_color(back) {
        return
    }
    x := math.min(f64(area.x), f64(area.x) + f64(area.w))
    y := math.min(f64(area.y), f64(area.y) + f64(area.h))
    w, h := math.abs(f64(area.w)), math.abs(f64(area.h))
    if !(w > 0 && h > 0) || !primitive_bounds(c, {x, y}, {x + w, y + h}) {
        return
    }
    if !(x >= -PRIMITIVE_FLOAT_MAX && y >= -PRIMITIVE_FLOAT_MAX && x + w <= PRIMITIVE_FLOAT_MAX && y + h <= PRIMITIVE_FLOAT_MAX) {
        return
    }
    if patch := track {
        if !primitive_patch(patch) {
            return
        }
    }
    if patch := fill_patch {
        if !primitive_patch(patch) {
            return
        }
    }
    bounds: viewport.Rect = {f32(x), f32(y), f32(w), f32(h)}
    previous := c.state
    defer {
        c.state = previous
    }
    if patch := track {
        nine_slice(*c, patch, bounds, {1, 1, 1, 1})
    }
    else if back.a > 0 {
        primitive_rect(*c, bounds, back)
    }
    progress := math.clamp(f64(t), 0.0, 1.0)
    margin := math.clamp(f64(inset), 0.0, math.min(w, h) / 2)
    fw, fh := (w - 2 * margin) * progress, h - 2 * margin
    if !(fw > 0 && fh > 0) {
        return
    }
    filled: viewport.Rect = {f32(x + margin), f32(y + margin), f32(fw), f32(fh)}
    if patch := fill_patch {
        nine_slice(*c, patch, filled, fill)
    }
    else {
        primitive_rect(*c, filled, fill)
    }
}
