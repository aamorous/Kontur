package shape

import "std:math"
import "engine:internal/render"

struct RoundPen {
    half, aa, scale: f32
    ink: u32
}

struct StrokeRim {
    core, fringe: render.Vertex
}

// Offset the pen in local coordinates, but measure coverage on the display.
fun pen_normal(c: &Canvas, n: vec2) -> vec2 {
    tangent := c.state.transform.y * n.x - c.state.transform.x * n.y
    normal := vec2{tangent.y, -tangent.x}
    if path_cross(c.state.transform.x, c.state.transform.y) < 0 {
        normal = -normal
    }
    return math.normalize(normal)
}

fun pen_rim(c: &Canvas, pen: RoundPen, at, n, screen: vec2) -> StrokeRim {
    p := point(c, at + n * pen.half)
    return {{pos: p - screen * pen.aa, rgba: pen.ink}, {pos: p + screen * pen.aa, rgba: pen.ink & 0xffffff}}
}

fun pen_band(c: *Canvas, a, b: &StrokeRim) {
    quad(*c, a.core, b.core, b.fringe, a.fringe, {})
}

// Fan from the inside corner, sharing both ends with the adjacent strips.
// Painting discs on top of the stroke would darken translucent joins.
fun pen_arc(c: *Canvas, pen: RoundPen, at, pivot, n: vec2, angle: f32, start, end: &StrokeRim) {
    radius := pen.half * pen.scale + 0.5
    steps := radius * (1 - math.cos(angle / 2)) < 0.1 ? 1 : arc_count(radius, angle, 0.1)
    if steps == 1 {
        path_triangle(*c, pivot, start.core.pos, end.core.pos, pen.ink)
        pen_band(*c, start, end)
        return
    }
    // A cap is a fan plus a fringe. Reuse both rims between sectors, but
    // retain the same triangle order and diagonal as the straight strips.
    center := point(c, at)
    r := radius / pixel_scale(c)
    if !visible(c, {math.min(center.x - r, pivot.x), math.min(center.y - r, pivot.y)},
        {
            math.max(center.x + r, pivot.x), math.max(center.y + r, pivot.y)
    }) {
        return
    }
    base := batch(*c, {}, 3 + 2 * steps, 9 * steps, effect_bounds(c, {}))
    c.vertices.push({pos: pivot, rgba: pen.ink})
    c.vertices.push(start.core)
    c.vertices.push(start.fringe)
    for i in 1..=steps {
        next := end
        if i < steps {
            t := angle * f32(i) / f32(steps)
            dir := n * math.cos(t) + vec2{-n.y, n.x} * math.sin(t)
            next = pen_rim(c, pen, at, dir, pen_normal(c, dir))
        }
        c.vertices.push(next.core)
        c.vertices.push(next.fringe)
        a := base + 2 * i - 1
        c.indices.push(u16(base))
        c.indices.push(u16(a))
        c.indices.push(u16(a + 2))
        c.indices.push(u16(a))
        c.indices.push(u16(a + 2))
        c.indices.push(u16(a + 3))
        c.indices.push(u16(a))
        c.indices.push(u16(a + 3))
        c.indices.push(u16(a + 1))
    }
}

fun pen_direction(a, b: vec2) -> vec2 {
    d := b - a
    return math.normalize(vec2{-d.y, d.x})
}

fun pen_strip(c: *Canvas, a, b, l, r: &StrokeRim) {
    quad(*c, a.core, b.core, r.core, l.core, {})
    pen_band(*c, a, l)
    pen_band(*c, b, r)
}

// Repeating the first point closes the path with a join instead of two caps.
pub fun round_polyline_aa(c: *Canvas, points: &list[vec2], width: f32, color: &vec4) {
    if points.len < 2 || !(width > 0 && color.a > 0) || !primitive_color(color) || !primitive_points(c, points, width) {
        return
    }
    scale := screen_scale(c)
    if !(scale > 0) || !primitive_finite(width * scale) || path_cross(c.state.transform.x, c.state.transform.y) == 0 {
        return
    }
    ink := color
    ink.w *= math.min(width * scale, f32(1))
    pen := RoundPen{math.max(width, 1 / scale) / 2, 0.5 / pixel_scale(c), scale, render.rgba8(ink)}
    last := points.len - 1
    closed := points[last] == points[0]
    for last > 0 && points[last - 1] == points[last] {
        last -= 1
    }
    if last == 0 {
        return
    }
    // A two-point loop is one stroke, even with repeated samples.
    if closed {
        end := last - 1
        for end > 0 && points[end] == points[last - 1] {
            end -= 1
        }
        for end > 0 && points[end] == points[0] {
            end -= 1
        }
        if end == 0 {
            last -= 1
            closed = false
        }
    }
    left, right, first_left, first_right: StrokeRim
    started := false
    before := closed ? pen_direction(points[last - 1], points[0]) : vec2{}
    for i in 0..=last {
        at := points[i]
        if i < last && at == points[i + 1] {
            continue
        }
        if i == last && closed {
            pen_strip(*c, left, right, first_left, first_right)
            break
        }
        n := i == last ? before : pen_direction(at, points[i + 1])
        normal := pen_normal(c, n)
        l := pen_rim(c, pen, at, n, normal)
        r := pen_rim(c, pen, at, -n, -normal)
        incoming_l, incoming_r := l, r
        if before == vec2 {} || i == last {
            pen_arc(*c, pen, at, point(c, at), n, i == last ? f32(-math.PI) : f32(math.PI), l, r)
        } else if math.dot(before, n) <= -0.99999 {
            // No inside intersection exists at a U-turn.
            incoming_l, incoming_r = r, l
            pen_arc(*c, pen, at, point(c, at), n, f32(math.PI), l, r)
        } else if before != n {
            prev := pen_normal(c, before)
            turn := math.atan2(path_cross(before, n), math.dot(before, n))
            sign := turn > 0 ? f32(1) : f32(-1)
            inside := pen_rim(c, pen, at, path_aa_join(before, n) * sign, path_aa_join(prev, normal) * sign)
            outside := pen_rim(c, pen, at, before * -sign, prev * -sign)
            if turn > 0 {
                incoming_l, incoming_r, l = inside, outside, inside
            } else {
                incoming_l, incoming_r, r = outside, inside, inside
            }
            pen_arc(*c, pen, at, inside.core.pos, before * -sign, turn, outside, turn > 0 ? r : l)
        }
        if !started {
            first_left, first_right = incoming_l, incoming_r
            started = true
        } else {
            pen_strip(*c, left, right, incoming_l, incoming_r)
        }
        left, right, before = l, r, n
    }
}

pub fun round_line_aa(c: *Canvas, a, b: &vec2, width: f32, color: &vec4) {
    ends: vec2[2] = {a, b}
    round_polyline_aa(*c, ends[0..2], width, color)
}
