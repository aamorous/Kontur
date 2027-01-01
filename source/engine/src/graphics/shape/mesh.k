package shape

import "engine:internal/render"
import "std:math"
import "viewport"

struct CoverageVertex {
    pos: vec2
    alpha: u32
}

struct CoverageSpan {
    first_vertex, vertices, first_index, indices: int
    bounds: viewport.Rect
}

// An immutable mesh captured from an untextured coverage pass. It keeps the
// original index order and can reject consecutive groups before vertex work.
pub struct CoverageMesh {
    vertices: list[CoverageVertex]
    indices: list[u16]
    spans: list[CoverageSpan]
}

pub fun coverage_size(mesh: &CoverageMesh) -> int, int {
    return mesh.vertices.len, mesh.indices.len
}

// Capture a dedicated Canvas pass in local coordinates. Its original alpha
// values and shared vertices are retained. Existing 16-bit batch splits are
// respected, including when a large path spans multiple Canvas batches.
pub fun retain_coverage(c: &Canvas, scale: f32, max_vertices, max_indices: int) -> CoverageMesh? {
    if !(scale > 0) || c.vertices.len > max_vertices || c.indices.len > max_indices {
        return none
    }
    mesh: CoverageMesh
    mesh.vertices.reserve(c.vertices.len)
    mesh.indices.reserve(c.indices.len)
    for b in &c.batches {
        if b.pass != none || b.texture != (render.Texture{}) || b.material != render.Material.Texture || b.clipped ||
        b.effect.kind != render.EffectKind.None {
            return none
        }
        start := b.first
        for start < b.first + b.count {
            end := math.min(start + 192, b.first + b.count)
            low, high := c.indices[start], c.indices[start]
            for i in start..end {
                index := c.indices[i]
                if index < low {
                    low = index
                }
                if index > high {
                    high = index
                }
            }
            first, last := b.vertex_first + int(low), b.vertex_first + int(high)
            vertices := last - first + 1
            if vertices > max_vertices - mesh.vertices.len {
                return none
            }
            lo, hi := c.vertices[first].pos / scale, c.vertices[first].pos / scale
            span := CoverageSpan{first_vertex: mesh.vertices.len, vertices: vertices, first_index: mesh.indices.len, indices: end - start}
            for i in first..last + 1 {
                v := c.vertices[i]
                p := v.pos / scale
                lo = {math.min(lo.x, p.x), math.min(lo.y, p.y)}
                hi = {math.max(hi.x, p.x), math.max(hi.y, p.y)}
                mesh.vertices.push({p, v.rgba & 0xff000000})
            }
            for i in start..end {
                mesh.indices.push(c.indices[i] - low)
            }
            span.bounds = {lo.x, lo.y, hi.x - lo.x, hi.y - lo.y}
            mesh.spans.push(span)
            start = end
        }
    }
    return mesh.take()
}

// Replay opaque-colored coverage, preserving clipping and painter order. Only
// the tint RGB changes. GPU scissoring clips the visible groups at the edge.
pub fun draw_coverage(c: *Canvas, mesh: &CoverageMesh, rgba: u32, offset: &vec2 = {}, scale: f32 = 1) -> int {
    if !(scale > 0) {
        return 0
    }
    previous := c.state.material
    c.state.material = render.Material.Texture
    defer c.state.material = previous
    rgb := rgba & 0x00ffffff
    drawn := 0
    transform := c.state.transform
    origin := point(c, offset)
    x, y := transform.x * scale, transform.y * scale
    for span in &mesh.spans {
        r := span.bounds
        if !visible_rect(c, {offset.x + r.x * scale, offset.y + r.y * scale, r.w * scale, r.h * scale}) {
            continue
        }
        base := batch(*c, {}, span.vertices, span.indices)
        for i in span.first_vertex..span.first_vertex + span.vertices {
            v := mesh.vertices[i]
            c.vertices.push({pos: origin + x * v.pos.x + y * v.pos.y, rgba: rgb | v.alpha})
        }
        for i in span.first_index..span.first_index + span.indices {
            c.indices.push(u16(base) + mesh.indices[i])
        }
        drawn += span.indices / 3
    }
    return drawn
}

// Textured triangle; the normal Canvas transform, clipping and batch limits apply.
pub fun triangle_image(c: *Canvas, texture: &render.Texture, positions, uv: &vec2[3], tint: &vec4 = {1, 1, 1, 1}) {
    a, b, d := point(c, positions[0]), point(c, positions[1]), point(c, positions[2])
    lo := vec2{math.min(a.x, math.min(b.x, d.x)), math.min(a.y, math.min(b.y, d.y))}
    hi := vec2{math.max(a.x, math.max(b.x, d.x)), math.max(a.y, math.max(b.y, d.y))}
    if !visible(c, lo, hi) {
        return
    }
    rgba := render.rgba8(tint)
    base := batch(*c, texture, 3, 3, effect_bounds(c, {uv[0], uv[1], uv[2], uv[2]}))
    c.vertices.push({pos: a, uv: uv[0], rgba: rgba})
    c.vertices.push({pos: b, uv: uv[1], rgba: rgba})
    c.vertices.push({pos: d, uv: uv[2], rgba: rgba})
    c.indices.push(u16(base))
    c.indices.push(u16(base + 1))
    c.indices.push(u16(base + 2))
}

// Replay a retained, untextured indexed mesh with per-vertex alpha coverage.
// The current transform, clip, material and blend apply just like triangle_colors.
// Invalid input emits nothing; meshes larger than one u16 batch use triangles.
pub fun mesh_coverage(c: *Canvas, positions: &list[vec2], coverage: &list[u8], indices: &list[int],
    tint: &vec4 = {1, 1, 1, 1}, offset: &vec2 = {}, scale: f32 = 1) {
    if positions.len == 0 || positions.len != coverage.len || indices.len == 0 || indices.len % 3 != 0 || !(scale > 0 && tint.w > 0) {
        return
    }
    for index in &indices {
        if index < 0 || index >= positions.len {
            return
        }
    }
    lo, hi := positions[0], positions[0]
    for p in &positions {
        lo = {math.min(lo.x, p.x), math.min(lo.y, p.y)}
        hi = {math.max(hi.x, p.x), math.max(hi.y, p.y)}
    }
    if !visible_rect(c, {offset.x + lo.x * scale, offset.y + lo.y * scale, (hi.x - lo.x) * scale, (hi.y - lo.y) * scale}) {
        return
    }
    if positions.len > 65535 {
        for i in 0..indices.len / 3 {
            a, b, d := indices[i * 3], indices[i * 3 + 1], indices[i * 3 + 2]
            triangle_colors(*c, offset + positions[a] * scale, offset + positions[b] * scale, offset + positions[d] * scale,
                {
                    tint.x, tint.y, tint.z, tint.w * f32(coverage[a]) / 255
                },
                {
                    tint.x, tint.y, tint.z, tint.w * f32(coverage[b]) / 255
                },
                {
                    tint.x, tint.y, tint.z, tint.w * f32(coverage[d]) / 255
            })
        }
        return
    }
    base := batch(*c, {}, positions.len, indices.len)
    rgb := render.rgba8(tint) & 0x00ffffff
    for i, p in &positions {
        alpha := u32(math.clamp(tint.w * f32(coverage[i]) / 255, f32(0), f32(1)) * 255 + 0.5)
        c.vertices.push({pos: point(c, offset + p * scale), rgba: rgb | (alpha << 24)})
    }
    for index in &indices {
        c.indices.push(u16(base + index))
    }
}
