// Convex rounded surfaces use one contour, including their antialias fringe.
// No overlapping translucent caps and no temporary lists in a paint call.
package shape

import "std:math"
import "engine:internal/render"
import "viewport"

struct RoundedBoundary {
    inner, outer: vec2[132]
    count: int
}

fun rounded_boundary(c: &Canvas, area: &viewport.Rect, radius: f32, steps: int) -> RoundedBoundary {
    result: RoundedBoundary
    origin := point(c, {area.x + area.w / 2, area.y + area.h / 2})
    aa := 0.5 / pixel_scale(c)
    for corner in 0..4 {
        center := vec2{corner == 0 || corner == 3 ? area.x + radius : area.x + area.w - radius,
            corner < 2 ? area.y + radius : area.y + area.h - radius}
        for i in 0..=steps {
            angle := (180 + f32(corner) * 90 + f32(i) * 90 / f32(steps)) * f32(math.PI / 180)
            direction := vec2{math.cos(angle), math.sin(angle)}
            p := point(c, center + direction * radius)
            tangent := c.state.transform.x * -direction.y + c.state.transform.y * direction.x
            normal := vec2{tangent.y, -tangent.x}
            length := math.length(normal)
            if !(length > 0) {
                return {}
            }
            normal /= length
            if math.dot(normal, p - origin) < 0 {
                normal = -normal
            }
            result.inner[result.count] = p - normal * aa
            result.outer[result.count] = p + normal * aa
            result.count += 1
        }
    }
    return result
}

// Each corner sample is shared by both adjacent sectors. Keep the complete
// contour in one batch, including its one-pixel antialias fringe.
@inline fun rounded_strip(c: *Canvas, a, b: int) {
    c.indices.push(u16(a))
    c.indices.push(u16(a + 1))
    c.indices.push(u16(b + 1))
    c.indices.push(u16(a))
    c.indices.push(u16(b + 1))
    c.indices.push(u16(b))
}

@inline fun rounded_sector(c: *Canvas, base, sample, count: int) {
    a := base + 1 + sample * 2
    b := base + 1 + ((sample + 1) % count) * 2
    c.indices.push(u16(base))
    c.indices.push(u16(a))
    c.indices.push(u16(b))
    rounded_strip(*c, a, b)
}

pub fun rounded_rect(c: *Canvas, area: &viewport.Rect, radius: f32, color: &vec4) {
    if !(area.w > 0 && area.h > 0 && color.a > 0) || !visible_rect(c, area) {
        return
    }
    r := math.clamp(radius, f32(0), math.min(area.w, area.h) / 2)
    if !(r > 0) {
        rect(*c, area, color)
        return
    }
    steps := math.clamp(curve_steps(c, r, 90), 2, 32)
    boundary := rounded_boundary(c, area, r, steps)
    if boundary.count == 0 {
        return
    }
    origin := point(c, {area.x + area.w / 2, area.y + area.h / 2})
    rgba := render.rgba8(color)
    clear := rgba & 0xffffff
    base := batch(*c, {}, 1 + boundary.count * 2, boundary.count * 9)
    c.vertices.push({pos: origin, rgba: rgba})
    for i in 0..boundary.count {
        c.vertices.push({pos: boundary.inner[i], rgba: rgba})
        c.vertices.push({pos: boundary.outer[i], rgba: clear})
        rounded_sector(*c, base, i, boundary.count)
    }
}

// Map a texture to the same antialiased contour as rounded_rect. Work in
// canvas space so the one-pixel fringe survives rotations and unequal scales.
pub fun rounded_image(c: *Canvas, texture: &render.Texture, area, uv: &viewport.Rect, radius: f32,
    tint: &vec4 = {1, 1, 1, 1}) {
    if !(area.w > 0 && area.h > 0 && tint.a > 0) || !visible_rect(c, area) {
        return
    }
    r := math.clamp(radius, f32(0), math.min(area.w, area.h) / 2)
    if !(r > 0) {
        image(*c, texture, area, uv, tint)
        return
    }
    dx := c.state.transform.x * area.w
    dy := c.state.transform.y * area.h
    det := dx.x * dy.y - dx.y * dy.x
    if det == 0 {
        return
    }
    boundary := rounded_boundary(c, area, r, math.clamp(curve_steps(c, r, 90), 2, 32))
    if boundary.count == 0 {
        return
    }
    corner := point(c, {area.x, area.y})
    inverse_x := vec2{dy.y, -dy.x} / det
    inverse_y := vec2{-dx.y, dx.x} / det
    rgba := render.rgba8(tint)
    region := effect_bounds(c, {{uv.x, uv.y}, {uv.x + uv.w, uv.y}, {uv.x + uv.w, uv.y + uv.h}, {uv.x, uv.y + uv.h}})
    base := batch(*c, texture, 1 + boundary.count * 2, boundary.count * 9, region)
    c.vertices.push({pos: corner + (dx + dy) * 0.5, uv: {uv.x + uv.w / 2, uv.y + uv.h / 2}, rgba: rgba})
    for i in 0..boundary.count {
        for edge in 0..2 {
            pos := edge == 0 ? boundary.inner[i] : boundary.outer[i]
            local := pos - corner
            u := math.clamp(math.dot(local, inverse_x), f32(0), f32(1))
            v := math.clamp(math.dot(local, inverse_y), f32(0), f32(1))
            c.vertices.push({pos: pos, uv: {uv.x + uv.w * u, uv.y + uv.h * v}, rgba: edge == 0 ? rgba : rgba & 0xffffff})
        }
        rounded_sector(*c, base, i, boundary.count)
    }
}

// The rectangle is the outer border contour; width grows inward. Its centre
// stays transparent, so callers can outline a surface without erasing content.
pub fun rounded_rect_lines(c: *Canvas, area: &viewport.Rect, radius, width: f32, color: &vec4) {
    if !(area.w > 0 && area.h > 0 && width > 0 && color.a > 0) || !visible_rect(c, area) {
        return
    }
    r := math.clamp(radius, f32(0), math.min(area.w, area.h) / 2)
    if width * 2 >= math.min(area.w, area.h) {
        rounded_rect(*c, area, r, color)
        return
    }
    if !(r > 0) {
        rect(*c, {area.x, area.y, area.w, width}, color)
        rect(*c, {area.x, area.y + area.h - width, area.w, width}, color)
        rect(*c, {area.x, area.y + width, width, area.h - width * 2}, color)
        rect(*c, {area.x + area.w - width, area.y + width, width, area.h - width * 2}, color)
        return
    }
    steps := math.clamp(curve_steps(c, r, 90), 2, 32)
    outer := rounded_boundary(c, area, r, steps)
    inner := rounded_boundary(c, {area.x + width, area.y + width, area.w - width * 2, area.h - width * 2},
        math.max(r - width, f32(0)), steps)
    if outer.count == 0 || inner.count != outer.count {
        return
    }
    rgba := render.rgba8(color)
    clear := rgba & 0xffffff
    base := batch(*c, {}, outer.count * 4, outer.count * 18)
    for i in 0..outer.count {
        ink := rgba
        normal := outer.outer[i] - outer.inner[i]
        length := math.length(normal)
        if length > 0 {
            gap := math.dot(outer.inner[i] - inner.outer[i], normal / length)
            if gap < 0 {
                coverage := math.clamp(1 + gap / length, f32(0), f32(1))
                ink = clear | (u32(f32(rgba >> 24) * coverage) << 24)
                middle := (outer.inner[i] + inner.outer[i]) / 2
                outer.inner[i] = middle
                inner.outer[i] = middle
            }
        }
        c.vertices.push({pos: inner.inner[i], rgba: clear})
        c.vertices.push({pos: inner.outer[i], rgba: ink})
        c.vertices.push({pos: outer.inner[i], rgba: ink})
        c.vertices.push({pos: outer.outer[i], rgba: clear})
        a := base + i * 4
        b := base + ((i + 1) % outer.count) * 4
        for j in 0..3 {
            rounded_strip(*c, a + j, b + j)
        }
    }
}

// The fill runs from the light-facing corner to the opposite corner.
// The rim responds to its normal so a highlight can turn around a rounded
// corner without another transparent layer or a texture per control.
pub struct SurfaceGradient {
    pub end, highlight: vec4
    pub light: vec2
    pub reflection: f32
}

// One non-overlapping mesh for a filled, inward-stroked control. In particular,
// the outer AA fringe contains border ink only: a light fill must not shine
// through a second, partially transparent stroke fringe at the same contour.
pub fun rounded_rect_surface(c: *Canvas, area: &viewport.Rect, radius: f32,
    fill: &vec4, width: f32 = 0, border: &vec4 = {}, gradient: SurfaceGradient? = none) {
    if !(area.w > 0 && area.h > 0) || !visible_rect(c, area) {
        return
    }
    if !(width > 0 && border.a > 0) {
        rounded_rect(*c, area, radius, fill)
        return
    }
    if !(fill.a > 0) {
        rounded_rect_lines(*c, area, radius, width, border)
        return
    }
    r := math.clamp(radius, f32(0), math.min(area.w, area.h) / 2)
    if width * 2 >= math.min(area.w, area.h) {
        rounded_rect(*c, area, r, border)
        return
    }
    inset: viewport.Rect = {area.x + width, area.y + width, area.w - width * 2, area.h - width * 2}
    if !(r > 0) {
        rect(*c, inset, fill)
        rounded_rect_lines(*c, area, 0, width, border)
        return
    }
    steps := math.clamp(curve_steps(c, r, 90), 2, 32)
    outer := rounded_boundary(c, area, r, steps)
    inner := rounded_boundary(c, inset, math.max(r - width, f32(0)), steps)
    if outer.count == 0 || inner.count != outer.count {
        return
    }
    core: vec2[132]
    for i in 0..outer.count {
        // The inner nominal contour is convex even when its radius is zero.
        // Its colour transition grows into the stroke, never into the outer
        // AA band. Very thin strokes collapse this transition without overlap.
        core[i] = (inner.inner[i] + inner.outer[i]) / 2
        normal := outer.outer[i] - outer.inner[i]
        if math.dot(outer.inner[i] - inner.outer[i], normal) < 0 {
            inner.outer[i] = outer.inner[i]
        }
        if math.dot(outer.inner[i] - core[i], normal) < 0 {
            core[i] = outer.inner[i]
        }
    }
    origin := point(c, {area.x + area.w / 2, area.y + area.h / 2})
    // Adjacent sectors share four vertices from the fill to the outer AA
    // fringe. Omit fully clipped sectors, but keep their neighbours' colours
    // in the coordinates of the whole control.
    keep: bool[132]
    offsets: int[132]
    segments := 0
    lo, hi := origin, origin
    for step in 0..=outer.count {
        i := step % outer.count
        low, high := origin, origin
        points: vec2[4] = {core[i], inner.outer[i], outer.inner[i], outer.outer[i]}
        for p in &points {
            low = {math.min(low.x, p.x), math.min(low.y, p.y)}
            high = {math.max(high.x, p.x), math.max(high.y, p.y)}
        }
        if step > 0 && visible(c, {math.min(low.x, lo.x), math.min(low.y, lo.y)},
            {
                math.max(high.x, hi.x), math.max(high.y, hi.y)
        }) {
            keep[step - 1] = true
            offsets[step - 1], offsets[i] = 1, 1
            segments += 1
        }
        lo, hi = low, high
    }
    if segments == 0 {
        return
    }
    vertices := 1
    for i in 0..outer.count {
        if offsets[i] != 0 {
            offsets[i] = vertices
            vertices += 4
        }
    }

    ink, edge := render.rgba8(fill), render.rgba8(border)
    middle := ink
    direction: vec2
    inverse, reflection: f32
    if shade := gradient {
        length := math.length(shade.light)
        direction = length > 0 ? shade.light / length : vec2{0, -1}
        extent := math.abs(math.dot(c.state.transform.x, direction)) * area.w +
        math.abs(math.dot(c.state.transform.y, direction)) * area.h
        inverse = extent > 0 ? 1 / extent : f32(0)
        reflection = math.clamp(shade.reflection, f32(0), f32(1))
        middle = render.rgba8((fill + shade.end) / 2)
    }
    ratio := pixel_scale(c)
    base := batch(*c, {}, vertices, segments * 21)
    c.vertices.push({pos: origin, rgba: middle})
    for i in 0..outer.count {
        if offsets[i] == 0 {
            continue
        }
        if shade := gradient {
            t := math.clamp(0.5 - math.dot(core[i] - origin, direction) * inverse, f32(0), f32(1))
            ink = render.rgba8(fill + (shade.end - fill) * t)
            normal := (outer.outer[i] - outer.inner[i]) * ratio
            facing := math.clamp(math.dot(normal, direction), f32(-1), f32(1))
            square := facing * facing
            intensity := square * square * (facing < 0 ? reflection : f32(1))
            edge = render.rgba8(border + (shade.highlight - border) * intensity)
        }
        c.vertices.push({pos: core[i], rgba: ink})
        c.vertices.push({pos: inner.outer[i], rgba: edge})
        c.vertices.push({pos: outer.inner[i], rgba: edge})
        c.vertices.push({pos: outer.outer[i], rgba: edge & 0xffffff})
        if !keep[i] {
            continue
        }
        a := base + offsets[i]
        b := base + offsets[(i + 1) % outer.count]
        c.indices.push(u16(base))
        c.indices.push(u16(a))
        c.indices.push(u16(b))
        for j in 0..3 {
            rounded_strip(*c, a + j, b + j)
        }
    }
}
