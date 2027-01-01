// Thin curves with analytic cross-sections. Four vertices per station
// encode the two outer and two inner edges of a one-pixel box filter.
// Expand in the vertex stage so a stationary run is uploaded only once.
package model

import "std:math"

pub struct Strands {
    data: Geometry
    starts: list[int]
    radius: f32
}

fun check_strand(path: &list[vec3], radius: f32) -> void or string {
    if !(radius >= 0.00001 && radius <= 65504) || path.len < 2 {
        return fail "model.strand: нужен положительный радиус и как минимум две точки"
    }
    for j, p in &path {
        if !finite(p) {
            return fail "model.strand: координаты должны быть конечными"
        }
        if j > 0 {
            d := p - path[j - 1]
            if !(math.dot(d, d) > 0.0000000001 && math.dot(d, d) < 1e32) {
                return fail "model.strand: вырожденный сегмент"
            }
        }
    }
    return ok
}

fun strand_tangent(path: &list[vec3], i: int, p: vec3) -> vec3 {
    a := path[math.max(i - 1, 0)]
    b := path[math.min(i + 1, path.len - 1)]
    tangent := i == 0 ? b - p : p - a
    if i > 0 && i + 1 < path.len {
        avg := normalized(tangent) + normalized(b - p)
        if math.dot(avg, avg) > 0.00001 {
            tangent = avg
        }
    }
    return normalized(tangent)
}

// Radius is in world units, independent of the centreline transform.
// Several disconnected curves may share one geometry and one draw.
pub fun strand(lines: *Strands, path: &list[vec3], radius: f32) -> void or string {
    check_strand(path, radius)?
    lines.starts.push(lines.data.vertices.len)
    lines.radius = math.max(lines.radius, radius)
    for i, p in &path {
        tangent := strand_tangent(path, i, p)
        first := u32(lines.data.vertices.len)
        for x in &f32[4] {
            -2, -1, 1, 2
        } {
            lines.data.vertices.push({pos: p, normal: tangent, uv: {x, radius}})
        }
        if i == 0 {
            continue
        }
        for k in 0..3 {
            q := first + u32(k)
            for j in &u32[6] {
                q - 4, q, q + 1, q - 4, q + 1, q - 3
            } {lines.data.indices.push(j)}
        }
    }
    return ok
}

pub fun append_strands(builder: *MeshBuilder, lines: &Strands) -> void or string {
    append(*builder, lines.data.vertices, lines.data.indices, lods: false)?
    builder.pieces[builder.pieces.len - 1].strand_radius = lines.radius
    return ok
}

// One mutable centreline per run and one immutable index buffer. Keep
// the handle private so new positions cannot be applied to another mesh.
pub struct DynamicStrands {
    mesh: Mesh
    points: list[Vertex]
    starts: list[int]
    radius: f32
}

pub fun dynamic_strands(r: *Renderer, lines: Strands) -> DynamicStrands or string {
    if lines.starts.len == 0 {
        return fail "model.dynamic_strands: добавьте хотя бы одну линию"
    }
    m := dynamic_mesh(*r, lines.data.vertices, lines.data.indices)?
    r.meshes[m].strand_radius = lines.radius
    return ok DynamicStrands{mesh: m, points: lines.data.vertices.take(), starts: lines.starts.take(), radius: lines.radius}
}

pub fun strand_mesh(curves: &DynamicStrands) -> Mesh = curves.mesh

// Keep one dynamic upload but let separate runs use different materials.
// Like submesh, each returned handle must be freed independently.
pub fun strand_range(r: *Renderer, curves: &DynamicStrands, first, count: int) -> Mesh or string {
    if first < 0 || first >= curves.starts.len || count < 1 || count > curves.starts.len - first {
        return fail "model.strand_range: неверный диапазон линий"
    }
    end := first + count
    a := curves.starts[first] / 4 - first
    b := (end < curves.starts.len ? curves.starts[end] : curves.points.len) / 4 - end
    return submesh(*r, curves.mesh, a * 6, (b - a) * 6)
}

// Validate the whole changed run before touching the CPU copy. Adjacent
// runs do not share end tangents, even if their endpoints coincide.
pub fun reshape_strand(curves: *DynamicStrands, run: int, path: &list[vec3], radius: f32) -> void or string {
    if run < 0 || run >= curves.starts.len {
        return fail "model.reshape_strand: нет линии с таким индексом"
    }
    first := curves.starts[run]
    end := run + 1 < curves.starts.len ? curves.starts[run + 1] : curves.points.len
    if path.len != (end - first) / 4 {
        return fail "model.reshape_strand: число точек должно оставаться прежним"
    }
    check_strand(path, radius)?
    curves.radius = math.max(curves.radius, radius)
    for i, p in &path {
        tangent := strand_tangent(path, i, p)
        for j in 0..4 {
            at := first + i * 4 + j
            curves.points[at].pos = p
            curves.points[at].normal = tangent
            curves.points[at].uv.y = radius
        }
    }
    return ok
}

// Publish all changes together. The fringe uses a conservative maximum
// over poses, like the ordinary dynamic bounds of the centreline.
pub fun update_strands(r: *Renderer, curves: &DynamicStrands) -> void or string {
    if curves.starts.len == 0 {
        return fail "model.update_strands: нет изменяемых линий"
    }
    update_vertices(*r, curves.mesh, 0, curves.points)?
    piece := r.meshes[curves.mesh]
    if piece.strand_radius < curves.radius {
        if r.allocations[piece.allocation].references == 1 {
            r.meshes[curves.mesh].strand_radius = curves.radius
        } else {
            for _, alias in *r.meshes {
                if alias.allocation == piece.allocation {
                    alias.strand_radius = curves.radius
                }
            }
        }
    }
    return ok
}

// Include the subpixel fringe in the local bounds. Unlike a polygon's
// normal, the tangent follows the linear part of a non-uniform transform.
fun strand_instance(r: &Renderer, i: *Instance, scale, centre: vec3, radius, width: f32) -> vec3 {
    orthographic := r.camera.fov == 0
    step := 1 / math.max(f32(0.001), r.pixel_scale)
    i.n0.w = 0
    i.n2.w = -32
    i.uv_rect = {r.depth_axis.x, r.depth_axis.y, r.depth_axis.z, orthographic ? -step : step}
    pad := width + step * (orthographic ? f32(1) : math.length(centre - r.camera.eye) + radius)
    return vec3{pad, pad, pad} / vec3{math.abs(scale.x), math.abs(scale.y), math.abs(scale.z)}
}
