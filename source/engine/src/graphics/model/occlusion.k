// Surface-to-surface shading baked in object space. No dependency on a
// renderer or a particular up direction. Suitable for load-time static meshes.
package model

import "std:math"

// Project both sides. A thin strap or sheet still blocks the sky even if
// it was modelled with a single skin.
file fun raster_depth(depth: *list[f32], side: int, a, b, c: vec3) {
    ab, ac := b - a, c - a
    det := ab.x * ac.y - ab.y * ac.x
    if math.abs(det) < 0.00001 {
        return
    }
    left := math.max(0, int(math.ceil(math.min(a.x, math.min(b.x, c.x)))))
    right := math.min(side - 1, int(math.max(a.x, math.max(b.x, c.x))))
    top := math.max(0, int(math.ceil(math.min(a.y, math.min(b.y, c.y)))))
    bottom := math.min(side - 1, int(math.max(a.y, math.max(b.y, c.y))))
    if left > right || top > bottom {
        return
    }
    du := vec2{ac.y, -ac.x} / det
    dv := vec2{-ab.y, ab.x} / det
    for y in top..bottom + 1 {
        p := vec2{f32(left) - a.x, f32(y) - a.y}
        u, v := math.dot(du, p), math.dot(dv, p)
        for x in left..right + 1 {
            if u >= -0.0001 && v >= -0.0001 && u + v <= 1.0001 {
                q := y * side + x
                depth[q] = math.max(depth[q], a.z + u * ab.z + v * ac.z)
            }
            u += du.x
            v += dv.x
        }
    }
}

// Return a weighted fraction of the sky hidden behind neighbouring surfaces.
// The guard band and slope bias keep an open or grazing face from shading
// itself. Weight the four visibility results, never interpolate the depths.
file fun hidden(depth: &list[f32], side: int, p: vec3, cosine: f32) -> f32 {
    x, y := int(p.x), int(p.y)
    fx, fy := p.x - f32(x), p.y - f32(y)
    shadow := f32(0)
    for row in 0..2 {
        i := (y + row) * side + x
        wy := row == 0 ? 1 - fy : fy
        for col in 0..2 {
            delta := (depth[i + col] - p.z) * cosine
            if delta > 1.24 {
                wx := col == 0 ? 1 - fx : fx
                shadow += wx * wy * math.min(f32(1), (delta - 1.24) * 1.5)
            }
        }
    }
    return shadow
}

// Bake a rigid assembly as a whole, before splitting it into materials or
// building LODs. Existing artist-painted occlusion is applied multiplicatively.
// Empty, degenerate or malformed meshes are left alone.
pub fun bake_occlusion(g: *Geometry, strength: f32 = 0.68, side: int = 96, directions: int = 16) {
    if !(strength > 0 && strength <= 1) || side < 8 || side > 1024 || directions < 4 || directions > 512 || g.vertices.len == 0 || g.indices.len < 3 || g.indices.len % 3 != 0 {
        return
    }
    lo := g.vertices[0].pos
    hi := lo
    for v in &g.vertices {
        if !finite(v.pos) || !finite(v.normal) || !(v.occlusion >= 0 && v.occlusion <= 1) {
            return
        }
        for j in 0..3 {
            lo[j] = math.min(lo[j], v.pos[j])
            hi[j] = math.max(hi[j], v.pos[j])
        }
    }
    for k in &g.indices {
        if u64(k) >= u64(g.vertices.len) {
            return
        }
    }
    diagonal := math.length(hi - lo)
    if !(diagonal > 0 && diagonal < 3.402823466e38) {
        return
    }
    centre := lo + (hi - lo) * 0.5
    scale := f32(side - 4) / diagonal
    if !(scale > 0 && scale < 3.402823466e38) {
        return
    }
    offset := vec3{1, 1, 0} * (f32(side - 1) * 0.5)
    point: list[vec3]
    total: list[vec2]
    depth: list[f32]
    point.reserve(g.vertices.len)
    total.reserve(g.vertices.len)
    depth.reserve(side * side)
    for _ in 0..side * side {
        depth.push(0)
    }
    for _ in &g.vertices {
        point.push({})
        total.push({})
    }
    // Equal-area spiral. The offset avoids axis-aligned degeneracies.
    for k in 0..directions {
        y := 1 - 2 * (f32(k) + 0.5) / f32(directions)
        a := f32(k) * 2.39996323 + 0.322
        r := math.sqrt(1 - y * y)
        z := vec3{r * math.cos(a), y, r * math.sin(a)}
        u := normalized(vec3{z.z, 0, -z.x})
        v := cross(z, u)
        for d in *depth {
            d = -1e5
        }
        for i, w in &g.vertices {
            p := (w.pos - centre) * scale
            point[i] = vec3{dot(p, u), dot(p, v), dot(p, z)} + offset
        }
        for tri in 0..g.indices.len / 3 {
            j := tri * 3
            raster_depth(*depth, side, point[int(g.indices[j])], point[int(g.indices[j + 1])], point[int(g.indices[j + 2])])
        }
        for i, w in &g.vertices {
            cosine := dot(normalized(w.normal), z)
            if cosine <= 0 {
                continue
            }
            total[i] += vec2{hidden(&depth, side, point[i], cosine) * cosine, cosine}
        }
    }
    for i, w in &total {
        if w.y > 0 {
            v := *g.vertices[i]
            v.occlusion += (1 - v.occlusion) * strength * math.min(f32(1), w.x / w.y)
        }
    }
}
