// The Kontur draw queue batches adjacent compatible primitives.
// render also merges independent batches while preserving the order of overlapping primitives.
package shape

import "std:math"
import "engine:internal/render"
import "viewport"

pub struct Transform {
    pub x: vec2
    pub y: vec2
    pub offset: vec2
}

struct State {
    transform: Transform
    blend: render.Blend
    material: render.Material
    filter: render.Filter
    effect: render.Effect
    effect_region: vec4
    region_override: bool
    clipped: bool
    clip: viewport.Rect
}

pub struct Canvas {
    memory: arena
    pub vertices: list[render.Vertex] in memory
    pub indices: list[u16] in memory
    pub batches: list[render.Batch] in memory
    state: State
    stack: list[State] in memory
    targets: list[TargetState] in memory
    pass: render.Pass
    bounded: bool
    bounds: viewport.Rect
    pixel_ratio: f32
    path_y_ranges: list[PathYRange] in memory
    path_y_bins: list[PathYBin] in memory
    path_y_indices: list[int] in memory
    path_y_min, path_y_scale: f64
    path_edges: list[PathEdge] in memory
    path_levels: list[f32] in memory
    path_cuts: list[PathCut] in memory
    path_splits: list[f32] in memory
    path_boundary: list[PathEdge] in memory
    path_work: list[PathEdge] in memory
    path_starts, path_ends: list[PathEndpoint] in memory
}

pub fun empty_canvas() -> Canvas {
    return {}
}

// CPU frame arena. Keep the warm capacity plan, then rebuild its slices on reset.
pub fun reserve(c: *Canvas, vertices: int = 8192, indices: int = 16384, batches: int = 512, states: int = 32) {
    c.vertices.reserve(vertices)
    c.indices.reserve(indices)
    c.batches.reserve(batches)
    c.stack.reserve(states)
    c.targets.reserve(states)
}

pub fun begin(c: *Canvas) {
    vertices, indices, batches, states := c.vertices.cap, c.indices.cap, c.batches.cap, c.stack.cap
    target_states := c.targets.cap
    edges, levels, cuts := c.path_edges.cap, c.path_levels.cap, c.path_cuts.cap
    splits, boundary, work := c.path_splits.cap, c.path_boundary.cap, c.path_work.cap
    starts, ends := c.path_starts.cap, c.path_ends.cap
    y_ranges, y_bins, y_indices := c.path_y_ranges.cap, c.path_y_bins.cap, c.path_y_indices.cap
    c.memory.reset()
    reserve(*c, vertices, indices, batches, states)
    c.targets.reserve(target_states)
    c.path_y_ranges.reserve(y_ranges)
    c.path_y_bins.reserve(y_bins)
    c.path_y_indices.reserve(y_indices)
    c.path_edges.reserve(edges)
    c.path_levels.reserve(levels)
    c.path_cuts.reserve(cuts)
    c.path_splits.reserve(splits)
    c.path_boundary.reserve(boundary)
    c.path_work.reserve(work)
    c.path_starts.reserve(starts)
    c.path_ends.reserve(ends)
    c.state = {transform: {x: {1, 0}, y: {0, 1}}}
    c.bounded = false
    c.pass = {}
    c.pixel_ratio = 1
}

pub struct Memory {
    pub used, reserved, peak, growths: int
}

pub fun memory(c: &Canvas) -> Memory {
    return {
        used: c.memory.used(), reserved: c.memory.reserved(), peak: c.memory.peak(), growths: c.memory.growths()
    }
}

// Runtime supplies its visible screen, independently of the user's save/restore.
pub fun begin_frame(c: *Canvas, width: f32, height: f32, pixel_ratio: f32 = 1) {
    begin(*c)
    c.bounded = true
    c.bounds = {0, 0, width, height}
    c.pixel_ratio = pixel_ratio > 0 && pixel_ratio < 1e6 ? pixel_ratio : f32(1)
}

pub fun save(c: *Canvas) {
    c.stack.push(c.state)
}

fun fade_span(c: *Canvas, first, end: int, opacity: f32) {
    alpha := math.max(f32(0), opacity)
    for i in first..end {
        rgba := c.vertices[i].rgba
        faded := u32(f32(rgba >> 24) * alpha + 0.5)
        c.vertices[i].rgba = (rgba & 0x00ffffff) | (faded << 24)
    }
}

// Modulate all geometry added since first_vertex while retaining its RGB and coverage.
pub fun fade_vertices(c: *Canvas, first_vertex: int, opacity: f32) {
    if opacity >= 1 {
        return
    }
    fade_span(*c, math.clamp(first_vertex, 0, c.vertices.len), c.vertices.len, opacity)
}

// Fade just the current destination. A popup can capture its backdrop in
// the middle of the animation without baking that frame's opacity into it.
pub fun fade_layer(c: *Canvas, first_vertex: int, opacity: f32) {
    if opacity >= 1 || first_vertex >= c.vertices.len {
        return
    }
    target: render.Texture
    for i in 0..c.batches.len {
        if pass := c.batches[i].pass {
            target = pass.target
            continue
        }
        if target == c.pass.target {
            first := c.batches[i].vertex_first
            end := first + c.batches[i].vertex_count
            if end > first_vertex {
                fade_span(*c, math.max(first_vertex, first), end, opacity)
            }
        }
    }
}

// Start a separate UI layer without discarding geometry already submitted.
pub fun screen_space(c: *Canvas) {
    for c.targets.len > 0 {
        _ = end_target(*c)
    }
    c.state = {transform: {x: {1, 0}, y: {0, 1}}}
}

// Replace only coordinates; keep the caller's clip, material and blend.
pub fun set_transform(c: *Canvas, transform: &Transform) {
    c.state.transform = transform
}

pub fun restore(c: *Canvas) -> void or string {
    s := c.stack.pop() or return fail "shape.restore без shape.save"
    c.state = s
    return ok
}

pub fun translate(c: *Canvas, by: &vec2) {
    c.state.transform.offset += c.state.transform.x * by.x + c.state.transform.y * by.y
}

pub fun scale(c: *Canvas, by: &vec2) {
    c.state.transform.x *= by.x
    c.state.transform.y *= by.y
}

// Slant x around a fixed horizontal baseline.
pub fun slant(c: *Canvas, slope, baseline: f32) {
    c.state.transform.offset += c.state.transform.x * (slope * baseline)
    c.state.transform.y -= c.state.transform.x * slope
}

pub fun rotate(c: *Canvas, radians: f32) {
    x := c.state.transform.x
    y := c.state.transform.y
    co := math.cos(radians)
    si := math.sin(radians)
    c.state.transform.x = x * co + y * si
    c.state.transform.y = y * co - x * si
}

pub fun blend(c: *Canvas, mode: &render.Blend) {
    c.state.blend = mode
}

pub fun material(c: *Canvas, mode: &render.Material) {
    c.state.material = mode
}

@inline pub fun current_material(c: &Canvas) -> render.Material {
    return c.state.material
}

// Use screen coordinates. Nested clips can only reduce the visible area.
pub fun clip(c: *Canvas, rect: &viewport.Rect) {
    c.state.clip = c.state.clipped ? viewport.intersect(c.state.clip, rect) : rect
    c.state.clipped = true
}

@inline fun point(c: &Canvas, p: &vec2) -> vec2 {
    return c.state.transform.offset + c.state.transform.x * p.x + c.state.transform.y * p.y
}

fun visible(c: &Canvas, lo: &vec2, hi: &vec2) -> bool {
    if c.bounded && (hi.x <= c.bounds.x || hi.y <= c.bounds.y || lo.x >= c.bounds.x + c.bounds.w || lo.y >= c.bounds.y + c.bounds.h) {
        return false
    }
    if c.state.clipped {
        r := c.state.clip
        if r.w <= 0 || r.h <= 0 || hi.x <= r.x || hi.y <= r.y || lo.x >= r.x + r.w || lo.y >= r.y + r.h {
            return false
        }
    }
    return true
}

pub fun visible_rect(c: &Canvas, area: &viewport.Rect) -> bool {
    if !c.bounded && !c.state.clipped {
        return true
    }
    origin := point(c, {area.x, area.y})
    dx := c.state.transform.x * area.w
    dy := c.state.transform.y * area.h
    lo := origin + vec2{math.min(f32(0), dx.x) + math.min(f32(0), dy.x), math.min(f32(0), dx.y) + math.min(f32(0), dy.y)}
    hi := origin + vec2{math.max(f32(0), dx.x) + math.max(f32(0), dy.x), math.max(f32(0), dx.y) + math.max(f32(0), dy.y)}
    return visible(c, lo, hi)
}

// Indices are local to each batch. Rebinding the vertex-buffer offset works on
// WebGL 2 / GLES 3 without uint32 indices or drawElementsBaseVertex extensions.
@inline fun batch(c: *Canvas, texture: &render.Texture, vertices: int, indices: int, region: &vec4 = {}) -> int {
    if c.batches.len > 0 {
        at := c.batches.len - 1
        prev := c.batches[at]
        // 0xffff is the fixed primitive-restart index in WebGL2/GLES. Keep
        // every referenced vertex below it on all backends.
        if prev.pass == none && prev.vertex_count + vertices <= 65535 && (c.state.effect.kind == render.EffectKind.None ? prev.effect.kind == render.EffectKind.None : prev.effect == c.state.effect && prev.effect_region == region) && prev.texture == texture && prev.filter == c.state.filter && prev.blend == c.state.blend && prev.material == c.state.material && prev.clipped == c.state.clipped && (!prev.clipped || prev.clip == c.state.clip) {
            base := prev.vertex_count
            c.batches[at].count += indices
            c.batches[at].vertex_count += vertices
            return base
        }
    }
    c.batches.push({first: c.indices.len, count: indices, vertex_first: c.vertices.len, vertex_count: vertices, texture: texture, blend: c.state.blend, material: c.state.material, filter: c.state.filter, effect: c.state.effect, effect_region: region, clipped: c.state.clipped, clip: c.state.clip})
    return 0
}

@inline fun emit_quad(c: *Canvas, a: &render.Vertex, b: &render.Vertex, d: &render.Vertex, e: &render.Vertex, texture: &render.Texture) {
    region: vec4
    if c.state.effect.kind != render.EffectKind.None {
        region = effect_bounds(c, {a.uv, b.uv, d.uv, e.uv})
    }
    base := batch(*c, texture, 4, 6, region)
    c.vertices.push(a)
    c.vertices.push(b)
    c.vertices.push(d)
    c.vertices.push(e)
    c.indices.push(u16(base))
    c.indices.push(u16(base + 1))
    c.indices.push(u16(base + 2))
    c.indices.push(u16(base))
    c.indices.push(u16(base + 2))
    c.indices.push(u16(base + 3))
}

fun quad(c: *Canvas, a: &render.Vertex, b: &render.Vertex, d: &render.Vertex, e: &render.Vertex, texture: &render.Texture) {
    lo := vec2{math.min(math.min(a.pos.x, b.pos.x), math.min(d.pos.x, e.pos.x)), math.min(math.min(a.pos.y, b.pos.y), math.min(d.pos.y, e.pos.y))}
    hi := vec2{math.max(math.max(a.pos.x, b.pos.x), math.max(d.pos.x, e.pos.x)), math.max(math.max(a.pos.y, b.pos.y), math.max(d.pos.y, e.pos.y))}
    if !visible(c, lo, hi) {
        return
    }
    emit_quad(*c, a, b, d, e, texture)
}

pub fun triangle(c: *Canvas, a: &vec2, b: &vec2, d: &vec2, color: &vec4) {
    pa, pb, pd := point(c, a), point(c, b), point(c, d)
    lo := vec2{math.min(pa.x, math.min(pb.x, pd.x)), math.min(pa.y, math.min(pb.y, pd.y))}
    hi := vec2{math.max(pa.x, math.max(pb.x, pd.x)), math.max(pa.y, math.max(pb.y, pd.y))}
    if !visible(c, lo, hi) {
        return
    }
    rgba := render.rgba8(color)
    base := batch(*c, {}, 3, 3)
    c.vertices.push({pos: pa, rgba: rgba})
    c.vertices.push({pos: pb, rgba: rgba})
    c.vertices.push({pos: pd, rgba: rgba})
    c.indices.push(u16(base))
    c.indices.push(u16(base + 1))
    c.indices.push(u16(base + 2))
}

pub fun rect(c: *Canvas, area: &viewport.Rect, color: &vec4) {
    image(*c, {}, area, {}, color)
}

pub fun triangle_colors(c: *Canvas, a, b, d: &vec2, ca, cb, cd: &vec4) {
    pa, pb, pd := point(c, a), point(c, b), point(c, d)
    lo := vec2{math.min(pa.x, math.min(pb.x, pd.x)), math.min(pa.y, math.min(pb.y, pd.y))}
    hi := vec2{math.max(pa.x, math.max(pb.x, pd.x)), math.max(pa.y, math.max(pb.y, pd.y))}
    if !visible(c, lo, hi) {
        return
    }
    base := batch(*c, {}, 3, 3)
    c.vertices.push({pos: pa, rgba: render.rgba8(ca)})
    c.vertices.push({pos: pb, rgba: render.rgba8(cb)})
    c.vertices.push({pos: pd, rgba: render.rgba8(cd)})
    c.indices.push(u16(base))
    c.indices.push(u16(base + 1))
    c.indices.push(u16(base + 2))
}

// Two triangles with interpolated vertex colors, one ordinary Canvas batch.
pub fun rect_gradient(c: *Canvas, area: &viewport.Rect, from, to: &vec4, vertical: bool = false) {
    a, b := render.rgba8(from), render.rgba8(to)
    quad(*c,
        {
            pos: point(c, {area.x, area.y}), rgba: a
        },
        {
            pos: point(c, {area.x + area.w, area.y}), rgba: vertical ? a : b
        },
        {
            pos: point(c, {area.x + area.w, area.y + area.h}), rgba: b
        },
        {
            pos: point(c, {area.x, area.y + area.h}), rgba: vertical ? b : a
        }, {})
}

pub fun image(c: *Canvas, texture: &render.Texture, area: &viewport.Rect, uv: &viewport.Rect, tint: &vec4) {
    image_rgba8(*c, texture, area, uv, render.rgba8(tint))
}

// Independent corner tints for textured gradients, in TL, TR, BR, BL order.
pub fun image_colors(c: *Canvas, texture: &render.Texture, area, uv: &viewport.Rect, colors: &vec4[4]) {
    quad(*c,
        {
            pos: point(c, {area.x, area.y}), uv: {uv.x, uv.y}, rgba: render.rgba8(colors[0])
        },
        {
            pos: point(c, {area.x + area.w, area.y}), uv: {uv.x + uv.w, uv.y}, rgba: render.rgba8(colors[1])
        },
        {
            pos: point(c, {area.x + area.w, area.y + area.h}), uv: {uv.x + uv.w, uv.y + uv.h}, rgba: render.rgba8(colors[2])
        },
        {
            pos: point(c, {area.x, area.y + area.h}), uv: {uv.x, uv.y + uv.h}, rgba: render.rgba8(colors[3])
        }, texture)
}

// Draw in local coordinates around the supplied origin. Only coordinates
// change for this quad, so no copy of the material, effects or clip is needed.
@inline pub fun image_transformed(c: *Canvas, texture: &render.Texture, area, uv: &viewport.Rect, tint: &vec4, origin: &vec2, radians: f32, factor: f32 = 1) {
    previous := c.state.transform
    translate(*c, origin)
    if radians != 0 {
        rotate(*c, radians)
    }
    if factor != 1 {
        scale(*c, {factor, factor})
    }
    image_rgba8(*c, texture, area, uv, render.rgba8(tint))
    c.state.transform = previous
}

// Four UV corners on one rectangle: atlas rotations keep shared geometry edges.
// Corner order is TL, TR, BR, BL.
pub fun image_uv(c: *Canvas, texture: &render.Texture, area: &viewport.Rect, uv: &vec2[4], tint: &vec4) {
    origin := point(c, {area.x, area.y})
    dx := c.state.transform.x * area.w
    dy := c.state.transform.y * area.h
    if c.bounded || c.state.clipped {
        lo := origin + vec2{math.min(f32(0), dx.x) + math.min(f32(0), dy.x), math.min(f32(0), dx.y) + math.min(f32(0), dy.y)}
        hi := origin + vec2{math.max(f32(0), dx.x) + math.max(f32(0), dy.x), math.max(f32(0), dx.y) + math.max(f32(0), dy.y)}
        if !visible(c, lo, hi) {
            return
        }
    }
    rgba := render.rgba8(tint)
    emit_quad(*c, {pos: origin, uv: uv[0], rgba: rgba}, {pos: origin + dx, uv: uv[1], rgba: rgba},
        {
            pos: origin + dx + dy, uv: uv[2], rgba: rgba
        }, {pos: origin + dy, uv: uv[3], rgba: rgba}, texture)
}

// Game objects may keep a packed tint; avoid float→RGBA8 conversion per sprite.
@inline pub fun image_rgba8(c: *Canvas, texture: &render.Texture, area: &viewport.Rect, uv: &viewport.Rect, rgba: u32) {
    // One transformed origin and two edge vectors, rather than four matrix multiplies.
    origin := point(c, {area.x, area.y})
    dx := c.state.transform.x * area.w
    dy := c.state.transform.y * area.h
    if c.bounded || c.state.clipped {
        lo := origin + vec2{math.min(f32(0), dx.x) + math.min(f32(0), dy.x), math.min(f32(0), dx.y) + math.min(f32(0), dy.y)}
        hi := origin + vec2{math.max(f32(0), dx.x) + math.max(f32(0), dy.x), math.max(f32(0), dx.y) + math.max(f32(0), dy.y)}
        if !visible(c, lo, hi) {
            return
        }
    }
    a := render.Vertex{pos: origin, uv: {uv.x, uv.y}, rgba: rgba}
    b := render.Vertex{pos: origin + dx, uv: {uv.x + uv.w, uv.y}, rgba: rgba}
    d := render.Vertex{pos: origin + dx + dy, uv: {uv.x + uv.w, uv.y + uv.h}, rgba: rgba}
    e := render.Vertex{pos: origin + dy, uv: {uv.x, uv.y + uv.h}, rgba: rgba}
    emit_quad(*c, a, b, d, e, texture)
}

pub fun line(c: *Canvas, a: &vec2, b: &vec2, width: f32, color: &vec4) {
    v := b - a
    len := math.sqrt(v.x * v.x + v.y * v.y)
    if len <= 0 || width <= 0 {
        return
    }
    n := vec2{-v.y, v.x} * (width / (2 * len))
    rgba := render.rgba8(color)
    quad(*c, {pos: point(c, a + n), rgba: rgba}, {pos: point(c, a - n), rgba: rgba}, {pos: point(c, b - n), rgba: rgba}, {pos: point(c, b + n), rgba: rgba}, {})
}

pub fun ellipse(c: *Canvas, center: &vec2, radii: &vec2, color: &vec4, segments: int = 48) {
    if radii.x <= 0 || radii.y <= 0 {
        return
    }
    steps := math.clamp(segments, 3, 4096)
    p := point(c, center)
    ex := math.abs(c.state.transform.x.x) * radii.x + math.abs(c.state.transform.y.x) * radii.y
    ey := math.abs(c.state.transform.x.y) * radii.x + math.abs(c.state.transform.y.y) * radii.y
    if !visible(c, p - vec2{ex, ey}, p + vec2{ex, ey}) {
        return
    }
    rgba := render.rgba8(color)
    base := batch(*c, {}, steps + 1, steps * 3)
    c.vertices.push({pos: p, rgba: rgba})
    for i in 0..steps {
        a := f32(i) * 6.28318530718 / f32(steps)
        c.vertices.push({pos: point(c, center + vec2{math.cos(a) * radii.x, math.sin(a) * radii.y}), rgba: rgba})
        c.indices.push(u16(base))
        c.indices.push(u16(base + 1 + i))
        c.indices.push(u16(base + 1 + (i + 1) % steps))
    }
}

// A transparent ring, without painting over its centre. Two vertices per step.
pub fun ellipse_lines(c: *Canvas, center, radii: &vec2, width: f32, color: &vec4, segments: int = 48) {
    if !(radii.x > 0 && radii.y > 0 && width > 0) {
        return
    }
    if width >= math.min(radii.x, radii.y) {
        ellipse(*c, center, radii, color, segments)
        return
    }
    p := point(c, center)
    ex := math.abs(c.state.transform.x.x) * radii.x + math.abs(c.state.transform.y.x) * radii.y
    ey := math.abs(c.state.transform.x.y) * radii.x + math.abs(c.state.transform.y.y) * radii.y
    if !visible(c, p - vec2{ex, ey}, p + vec2{ex, ey}) {
        return
    }
    steps := math.clamp(segments, 3, 4096)
    inner := radii - vec2{width, width}
    rgba := render.rgba8(color)
    base := batch(*c, {}, steps * 2, steps * 6)
    for i in 0..steps {
        angle := f32(i) * 6.28318530718 / f32(steps)
        direction := vec2{math.cos(angle), math.sin(angle)}
        c.vertices.push({pos: point(c, center + vec2{direction.x * radii.x, direction.y * radii.y}), rgba: rgba})
        c.vertices.push({pos: point(c, center + vec2{direction.x * inner.x, direction.y * inner.y}), rgba: rgba})
        a := base + i * 2
        b := base + ((i + 1) % steps) * 2
        c.indices.push(u16(a))
        c.indices.push(u16(b))
        c.indices.push(u16(a + 1))
        c.indices.push(u16(a + 1))
        c.indices.push(u16(b))
        c.indices.push(u16(b + 1))
    }
}

pub fun rect_lines(c: *Canvas, area: &viewport.Rect, width: f32, color: &vec4) {
    if !(width > 0) {
        return
    }
    x := math.min(area.x, area.x + area.w)
    y := math.min(area.y, area.y + area.h)
    w, h := math.abs(area.w), math.abs(area.h)
    half := width / 2
    // A centred, closed stroke. Separate butt-ended lines leave a missing
    // quarter-square at every outer corner. Disjoint strips fill those corners
    // without double blending translucent borders or changing their centreline.
    if width >= math.min(w, h) {
        rect(*c, {x - half, y - half, w + width, h + width}, color)
        return
    }
    rect(*c, {x - half, y - half, w + width, width}, color)
    rect(*c, {x - half, y + h - half, w + width, width}, color)
    rect(*c, {x - half, y + half, width, h - width}, color)
    rect(*c, {x + w - half, y + half, width, h - width}, color)
}
