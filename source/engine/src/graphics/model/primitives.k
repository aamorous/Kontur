// Unit-size primitives from the original engine. Generate/upload at loading;
// subsequent lookups use the renderer's generation-checked mesh cache.
package model

import "std:math"

pub enum Primitive {
    Cube
    Plane
    Sphere
    Cylinder
    Cone
}

pub struct Geometry {
    pub vertices: list[Vertex]
    pub indices: list[u32]
}

const primitive_pi: f32 = 3.141592653589793

fun primitive_triangle(out: *Geometry, a, b, c: u32) {
    out.indices.push(a)
    out.indices.push(b)
    out.indices.push(c)
}

fun primitive_quad(out: *Geometry, middle, right, up, normal: &vec3) {
    base := u32(out.vertices.len)
    r, u := right * 0.5, up * 0.5
    out.vertices.push({pos: middle - r - u, normal: normal, uv: {0, 1}})
    out.vertices.push({pos: middle + r - u, normal: normal, uv: {1, 1}})
    out.vertices.push({pos: middle + r + u, normal: normal, uv: {1, 0}})
    out.vertices.push({pos: middle - r + u, normal: normal, uv: {0, 0}})
    primitive_triangle(*out, base, base + 1, base + 2)
    primitive_triangle(*out, base, base + 2, base + 3)
}

fun primitive_round(out: *Geometry, top: f32) {
    out.vertices.reserve(top == 0 ? 40 : 54)
    out.indices.reserve(top == 0 ? 108 : 144)
    for s in 0..13 {
        angle := 2 * primitive_pi * f32(s) / 12
        d: vec3 = {math.sin(angle), 0, math.cos(angle)}
        normal := normalized(vec3{d.x, 0.5 - top, d.z})
        out.vertices.push({pos: d * 0.5 + vec3{0, -0.5, 0}, normal: normal, uv: {f32(s) / 12, 1}})
        out.vertices.push({pos: d * top + vec3{0, 0.5, 0}, normal: normal, uv: {f32(s) / 12, 0}})
    }
    for s in 0..12 {
        i := u32(s * 2)
        primitive_triangle(*out, i, i + 2, i + 1)
        primitive_triangle(*out, i + 1, i + 2, i + 3)
    }
    for end in 0..2 {
        if end == 1 && top == 0 {
            continue
        }
        y, radius := end == 0 ? f32(-0.5) : f32(0.5), end == 0 ? f32(0.5) : top
        normal: vec3 = {0, end == 0 ? f32(-1) : f32(1), 0}
        middle := u32(out.vertices.len)
        out.vertices.push({pos: {0, y, 0}, normal: normal, uv: {0.5, 0.5}})
        for s in 0..13 {
            angle := 2 * primitive_pi * f32(s) / 12
            sine, cosine := math.sin(angle), math.cos(angle)
            out.vertices.push({pos: {sine * radius, y, cosine * radius}, normal: normal, uv: {0.5 + sine * 0.5, 0.5 + cosine * 0.5}})
        }
        for s in 0..12 {
            step := u32(s)
            if end == 0 {
                primitive_triangle(*out, middle, middle + 2 + step, middle + 1 + step)
            }
            else {
                primitive_triangle(*out, middle, middle + 1 + step, middle + 2 + step)
            }
        }
    }
}

// Owned CPU data, also usable with MeshBuilder to pack primitives into shared
// buffers. Each invocation allocates; use cube/plane/etc for cached GPU handles.
pub fun primitive_data(kind: &Primitive) -> Geometry {
    out: Geometry
    switch kind {
    case Cube:
        out.vertices.reserve(24)
        out.indices.reserve(36)
        faces: vec3[6][3] = {
            {
                {
                    0, 0, 1
                }, {1, 0, 0}, {0, 1, 0}
            }, {{0, 0, -1}, {-1, 0, 0}, {0, 1, 0}},
            {
                {
                    1, 0, 0
                }, {0, 0, -1}, {0, 1, 0}
            }, {{-1, 0, 0}, {0, 0, 1}, {0, 1, 0}},
            {
                {
                    0, 1, 0
                }, {1, 0, 0}, {0, 0, -1}
            }, {{0, -1, 0}, {1, 0, 0}, {0, 0, 1}}
        }
        for face in &faces {
            primitive_quad(*out, face[0] * 0.5, face[1], face[2], face[0])
        }
    case Plane:
        out.vertices.reserve(4)
        out.indices.reserve(6)
        primitive_quad(*out, {}, {1, 0, 0}, {0, 0, -1}, {0, 1, 0})
    case Sphere:
        out.vertices.reserve(117)
        out.indices.reserve(576)
        for r in 0..9 {
            a := primitive_pi * f32(r) / 8
            for s in 0..13 {
                b := 2 * primitive_pi * f32(s) / 12
                normal: vec3 = {math.sin(a) * math.sin(b), math.cos(a), math.sin(a) * math.cos(b)}
                out.vertices.push({pos: normal * 0.5, normal: normal, uv: {f32(s) / 12, f32(r) / 8}})
            }
        }
        for r in 0..8 {
            for s in 0..12 {
                i := u32(r * 13 + s)
                j := i + 13
                primitive_triangle(*out, i, j, i + 1)
                primitive_triangle(*out, i + 1, j, j + 1)
            }
        }
    case Cylinder:
        primitive_round(*out, 0.5)
    case Cone:
        primitive_round(*out, 0)
    }
    return out
}

pub fun primitive(r: *Renderer, kind: &Primitive) -> Mesh or string {
    index := int(kind)
    cached := r.primitives[index]
    if r.meshes.has(cached) {
        return ok cached
    }
    data := primitive_data(kind)
    result := mesh(*r, data.vertices, data.indices)?
    r.primitives[index] = result
    return ok result
}

pub fun cube(r: *Renderer) -> Mesh or string {
    return primitive(*r, Primitive.Cube)
}

pub fun plane(r: *Renderer) -> Mesh or string {
    return primitive(*r, Primitive.Plane)
}

pub fun sphere(r: *Renderer) -> Mesh or string {
    return primitive(*r, Primitive.Sphere)
}

pub fun cylinder(r: *Renderer) -> Mesh or string {
    return primitive(*r, Primitive.Cylinder)
}

pub fun cone(r: *Renderer) -> Mesh or string {
    return primitive(*r, Primitive.Cone)
}
