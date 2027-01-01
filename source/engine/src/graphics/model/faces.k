// Transient front faces for a one-sided surface. The vertex buffer
// remains shared by the depth and colour passes. Its full topology stays
// available for the next camera, on edge cases, and for shadow renderers.
package model

import "std:math"
import "engine:internal/gfx"
import "viewport"

pub struct Front {
    mesh: Mesh
    indices: list[u16]
    outside: list[u8]
    // Index count in the underlying shell. Zero means a single shell.
    base_count: u32
}

pub fun visible_faces(f: &Front) -> int = f.indices.len / 3

pub fun reset_front(f: *Front) {
    f.mesh = {}
    f.indices.clear()
    f.outside.clear()
    f.base_count = 0
}

// Camera and object transforms are applied in reverse to move four clip
// planes and the viewpoint into the mesh. No per-vertex perspective divide,
// including when the near plane cuts the object. Accept grazing triangles.
fun local_row(row: vec4, pose: &Transform, x, y, z: vec3) -> vec4 {
    n := (x * row.x + y * row.y + z * row.z) * pose.scale
    return {n.x, n.y, n.z, row.w + math.dot(row.xyz, pose.position)}
}

fun cull(f: *Front, vertices: &list[Vertex], indices: &list[u32], camera: &Camera, pose: &Transform, width, height: f32) -> void or string {
    reset_front(*f)
    if vertices.len > 65535 || indices.len % 3 != 0 || width <= 0 || height <= 0 ||
    !(pose.scale.x > 0 && pose.scale.y > 0 && pose.scale.z > 0) {
        return fail "model.front_faces: expected positive scale, view dimensions and a u16 triangle mesh"
    }
    x, y, z := rotation_rows(pose.rotation)
    perspective := camera.fov != 0
    eye := perspective ? camera.eye - pose.position : camera.eye - camera.target
    origin := (x * eye.x + y * eye.y + z * eye.z) / pose.scale
    m := view_projection(camera, width, height)
    rx := local_row(m.x, pose, x, y, z)
    ry := local_row(m.y, pose, x, y, z)
    rw := local_row(m.w, pose, x, y, z)
    f.outside.reserve(vertices.len)
    for v in &vertices {
        a := math.dot(rx.xyz, v.pos) + rx.w
        b := math.dot(ry.xyz, v.pos) + ry.w
        w := math.dot(rw.xyz, v.pos) + rw.w + 0.0001
        code := int(a < -w) + 2 * int(a > w) + 4 * int(b < -w) + 8 * int(b > w)
        f.outside.push(u8(code))
    }
    f.indices.reserve(indices.len)
    for i in 0..indices.len / 3 {
        a, b, c := int(indices[3 * i]), int(indices[3 * i + 1]), int(indices[3 * i + 2])
        if a >= vertices.len || b >= vertices.len || c >= vertices.len {
            reset_front(*f)
            return fail "model.front_faces: index outside vertex buffer"
        }
        if f.outside[a] & f.outside[b] & f.outside[c] != 0 {
            continue
        }
        p := vertices[a].pos
        normal := math.cross(vertices[b].pos - p, vertices[c].pos - p)
        view_vector := perspective ? origin - p : origin
        if math.dot(normal, view_vector) >= -0.0000001 {
            f.indices.push(u16(a))
            f.indices.push(u16(b))
            f.indices.push(u16(c))
        }
    }
    return ok
}

// A single translucent mesh can fold over itself. Draw a marked
// region as a second shell so an opaque feature is still visible
// through it. Keep each triangle in exactly one range of the existing
// index buffer, without duplicating vertices, face tests or uploads.
fun split_shell(f: *Front, overlay: &list[u8]) {
    first := 0
    last := f.indices.len
    for first < last {
        a := int(f.indices[first])
        b := int(f.indices[first + 1])
        c := int(f.indices[first + 2])
        if (overlay[a] | overlay[b] | overlay[c]) == 0 {
            first += 3
        } else {
            last -= 3
            if first < last {
                for i in 0..3 {
                    temp := f.indices[first + i]
                    f.indices[first + i] = f.indices[last + i]
                    f.indices[last + i] = temp
                }
            }
        }
    }
    f.base_count = first > 0 && first < f.indices.len ? u32(first) : 0
}

// Optional per-vertex mask for single_layer meshes. A nonzero vertex
// puts its triangle in the second shell. The base still occludes a
// marked triangle that lies behind it. An empty mask keeps one shell.
pub fun front_faces(f: *Front, mesh: Mesh, vertices: &list[Vertex], indices: &list[u32], camera: &Camera, pose: &Transform, width, height: f32, overlay: &list[u8] = {}) -> void or string {
    if overlay.len != 0 && overlay.len != vertices.len {
        reset_front(*f)
        return fail "model.front_faces: overlay must have one entry per vertex"
    }
    cull(*f, vertices, indices, camera, pose, width, height)?
    if overlay.len > 0 {
        split_shell(*f, overlay)
    }
    f.mesh = mesh
    return ok
}

fun install_front(r: *Renderer, f: &Front) -> MeshData or string {
    if !r.meshes.has(f.mesh) {
        return fail "model.front_faces: stale mesh"
    }
    original := r.meshes[f.mesh]
    // Only index bindings change. A fixed vertex stream is equally valid,
    // provided the draw cannot substitute another topology or sub-range.
    if original.range || original.lod[0] != (Mesh{}) || original.lod[1] != (Mesh{}) || original.fallback != (Mesh{}) ||
    original.strand_radius > 0 || original.vertex_count != u32(f.outside.len) || u32(f.indices.len) > original.count {
        return fail "model.front_faces: expected the same single-level mesh"
    }
    offset := gfx.upload(r.gpu, gfx.Stream.Index, f.indices)?
    r.meshes[f.mesh].indices = gfx.empty_buffer()
    r.meshes[f.mesh].index_offset = offset
    r.meshes[f.mesh].index_size = 2
    r.meshes[f.mesh].count = u32(f.indices.len)
    r.meshes[f.mesh].front_base = f.base_count
    r.meshes[f.mesh].meshlets = {}
    return ok original
}

// Call in the same place as record. Each supplied mesh must have exactly one
// placement in the queue. A reflection or shadow needs a different viewpoint.
// Restore the immutable buffer bindings before returning, even on an error.
pub fun record_front(r: *Renderer, view: &viewport.View, first, second: &Front, third: &Front = {}) -> void or string {
    if r.direct_pass || r.shadows_on && r.shadow_strength > 0 || r.reflection.active {
        // A direct pass submits later from composite. Its full immutable
        // stream remains valid, including for the other light direction.
        return record(*r, view)
    }
    a, b, c := first.indices.len > 0, second.indices.len > 0, third.indices.len > 0
    if a && b && first.mesh == second.mesh || c && (a && first.mesh == third.mesh || b && second.mesh == third.mesh) {
        return fail "model.record_front: two views of one mesh"
    }
    before_a, before_b, before_c: MeshData
    if a {
        before_a = install_front(*r, first)?
    }
    defer {
        if a {
            r.meshes[first.mesh] = before_a
        }
    }
    if b {
        before_b = install_front(*r, second)?
    }
    defer {
        if b {
            r.meshes[second.mesh] = before_b
        }
    }
    if c {
        before_c = install_front(*r, third)?
    }
    defer {
        if c {
            r.meshes[third.mesh] = before_c
        }
    }
    return record(*r, view)
}
