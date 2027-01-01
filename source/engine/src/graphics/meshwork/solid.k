// Mesh construction in local units. Each assembly uses one compact colour/gloss
// atlas. A material boundary splits vertices, but not draw calls.
package meshwork

import "std:math"
import "engine:internal/gfx"
import "engine:model"

pub const pi: f32 = 3.141592653589793
pub const tau: f32 = 6.283185307179586

pub struct Form {
    pub vertices: list[model.Vertex]
    pub indices: list[u32]
    ink: map[int, int]
    keys: list[int]
    // Fraction of the requested radial tessellation used by curved
    // primitives. Zero preserves authored counts. Flat faces, palette
    // coordinates, tangents and local dimensions remain unchanged.
    pub detail: f32
}

pub fun segments(f: &Form, count: int, minimum: int = 4) -> int {
    if !(f.detail > 0 && f.detail < 1) || count <= minimum {
        return count
    }
    return math.max(minimum, int(math.round(f32(count) * f.detail)))
}

pub struct Part {
    pub mesh: model.Mesh
    pub atlas: gfx.Texture
}

pub fun empty() -> Part = {atlas: gfx.empty_texture()}

pub fun close(part: *Part, gpu: &gfx.Device) {
    if part.atlas != gfx.empty_texture() {
        _ = gfx.free_texture(gpu, part.atlas)
    }
    part = empty()
}

pub fun unit(p: vec3, fallback: vec3 = {0, 1, 0}) -> vec3 {
    length := math.length(p)
    return length > 0.0000001 ? p / length : fallback
}

pub fun tint(rgb: int, a: f32 = 1) -> vec4 {
    return {f32((rgb >> 16) & 255) / 255, f32((rgb >> 8) & 255) / 255, f32(rgb & 255) / 255, a}
}

pub fun gradient(a, b: int, t: f32) -> int {
    x := math.clamp(t, f32(0), f32(1))
    c := tint(a) * (1 - x) + tint(b) * x
    return (int(c.r * 255 + 0.5) << 16) | (int(c.g * 255 + 0.5) << 8) | int(c.b * 255 + 0.5)
}

pub fun material(f: *Form, color: int, gloss: int = 100) -> vec2 {
    key := (color & 0xffffff) | ((gloss & 255) << 24)
    if !f.ink.has(key) {
        assert(f.keys.len < 4096)
        f.ink[key] = f.keys.len
        f.keys.push(key)
    }
    index := f.ink[key]
    return { (f32(index % 64) + 0.5) / 64, (f32(index / 64) + 0.5) / 64}
}

// Snapshot for custom texture bakers. UV cells index this list in row
// order (64 per row). The high byte is gloss, the other three are RGB.
pub fun palette(f: &Form) -> list[int] = f.keys.clone()

pub fun bake(f: &Form, r: *model.Renderer, gpu: &gfx.Device) -> Part or string {
    if f.vertices.len == 0 {
        return ok empty()
    }
    data: list[u8]
    data.reserve(64 * 64 * 4)
    for i in 0..4096 {
        key := i < f.keys.len ? f.keys[i] : 0
        data.push(u8((key >> 16) & 255))
        data.push(u8((key >> 8) & 255))
        data.push(u8(key & 255))
        data.push(u8((key >> 24) & 255))
    }
    joined := model.empty_mesh_builder()
    model.append(*joined, f.vertices, f.indices, false)?
    handles := model.upload(*r, &joined)?
    return ok {mesh: handles[0], atlas: gfx.texture(gpu, 64, 64, gfx.Format.RGBA8, &data)?}
}

pub fun draw(part: &Part, r: *model.Renderer, t: model.Transform, color: vec4 = {1, 1, 1, 1}, emission: f32 = 0, shadows: bool = true) -> void or string {
    if part.mesh == (model.Mesh{}) {
        return ok
    }
    return model.draw(*r, part.mesh, t, color, part.atlas, emission: emission,
        surface_grid: false, cast_shadow: shadows, repeat_uv: false, alpha_emission: false, surface_gloss: true)
}

pub fun vertex(f: *Form, p, n: vec3, uv: vec2, ao: f32 = 0) {
    f.vertices.push({pos: p, normal: n, uv: uv, occlusion: ao})
}

pub fun tri(f: *Form, a, b, c: int) {
    f.indices.push(u32(a))
    f.indices.push(u32(b))
    f.indices.push(u32(c))
}

pub fun square(f: *Form, a, b, c, d: int) {
    tri(*f, a, b, c)
    tri(*f, c, d, a)
}

pub fun facet(f: *Form, a, b, c: vec3, color: int, gloss: int = 100, ao: f32 = 0) {
    id := f.vertices.len
    uv := material(*f, color, gloss)
    n := unit(math.cross(b - a, c - a))
    vertex(*f, a, n, uv, ao)
    vertex(*f, b, n, uv, ao)
    vertex(*f, c, n, uv, ao)
    tri(*f, id, id + 1, id + 2)
}

pub fun face(f: *Form, a, b, c, d: vec3, color: int, gloss: int = 100, ao: f32 = 0) {
    id := f.vertices.len
    uv := material(*f, color, gloss)
    n := unit(math.cross(b - a, d - a))
    vertex(*f, a, n, uv, ao)
    vertex(*f, b, n, uv, ao)
    vertex(*f, c, n, uv, ao)
    vertex(*f, d, n, uv, ao)
    square(*f, id, id + 1, id + 2, id + 3)
}

// Parallelepiped from centre and half-axes. X cross Y points along +Z.
pub fun block(f: *Form, center, x, y, z: vec3, color: int, gloss: int = 100) {
    a, b, c, d := center - x - y - z, center + x - y - z, center + x + y - z, center - x + y - z
    e, g, h, j := center - x - y + z, center + x - y + z, center + x + y + z, center - x + y + z
    face(*f, d, c, b, a, color, gloss)
    face(*f, e, g, h, j, color, gloss)
    face(*f, a, e, j, d, color, gloss)
    face(*f, g, b, c, h, color, gloss)
    face(*f, j, h, c, d, color, gloss)
    face(*f, a, b, g, e, color, gloss, 0.22)
}

pub fun box(f: *Form, center, size: vec3, color: int, gloss: int = 100) {
    block(*f, center, {size.x / 2, 0, 0}, {0, size.y / 2, 0}, {0, 0, size.z / 2}, color, gloss)
}

fun circle_frame(axis: vec3) -> vec3, vec3 {
    x := unit(math.cross(math.abs(axis.x) < 0.78 ? vec3{1, 0, 0} : vec3{0, 0, 1}, axis))
    return x, math.cross(axis, x)
}

pub fun cone(f: *Form, a, b: vec3, ra, rb: f32, color: int, sides: int = 12, gloss: int = 100, ends: bool = true) {
    sides = segments(f, sides)
    length := math.length(b - a)
    if !(length > 0.000001 && sides >= 3) {
        return
    }
    axis := (b - a) / length
    x, y := circle_frame(axis)
    id := f.vertices.len
    uv := material(*f, color, gloss)
    for i in 0..sides {
        angle := tau * f32(i) / f32(sides)
        rim := x * math.cos(angle) + y * math.sin(angle)
        n := unit(rim + axis * ((ra - rb) / length))
        vertex(*f, a + rim * ra, n, uv)
        vertex(*f, b + rim * rb, n, uv)
        from := id + 2 * i
        to := id + 2 * ((i + 1) % sides)
        square(*f, from, to, to + 1, from + 1)
    }
    if ends {
        if ra > 0.000001 {
            cap(*f, a, -axis, ra, color, sides, gloss)
        }
        if rb > 0.000001 {
            cap(*f, b, axis, rb, color, sides, gloss)
        }
    }
}

pub fun rod(f: *Form, a, b: vec3, radius: f32, color: int, sides: int = 10, gloss: int = 110) {
    cone(*f, a, b, radius, radius, color, sides, gloss)
}

pub fun disc(f: *Form, center, normal: vec3, radius: f32, color: int, sides: int = 16, gloss: int = 100) {
    cap(*f, center, normal, radius, color, segments(f, sides), gloss)
}

fun cap(f: *Form, center, normal: vec3, radius: f32, color: int, sides, gloss: int) {
    axis := unit(normal)
    x, y := circle_frame(axis)
    id := f.vertices.len
    uv := material(*f, color, gloss)
    vertex(*f, center, axis, uv)
    for i in 0..sides {
        angle := tau * f32(i) / f32(sides)
        vertex(*f, center + (x * math.cos(angle) + y * math.sin(angle)) * radius, axis, uv)
        tri(*f, id, id + i + 1, id + 1 + (i + 1) % sides)
    }
}

pub fun ellipsoid(f: *Form, center, extent: vec3, color: int, gloss: int = 110, sides: int = 20, rings: int = 12) {
    sides = segments(f, sides, 6)
    rings = segments(f, rings, 3)
    id := f.vertices.len
    uv := material(*f, color, gloss)
    for j in 0..=rings {
        a := pi * (f32(j) / f32(rings) - 0.5)
        for i in 0..sides {
            b := tau * f32(i) / f32(sides)
            d := vec3{math.cos(b) * math.cos(a), math.sin(a), math.sin(b) * math.cos(a)}
            vertex(*f, center + extent * d, unit(d / extent), uv)
            if j < rings {
                here := id + j * sides + i
                next := id + j * sides + (i + 1) % sides
                if j + 1 < rings {
                    tri(*f, here, here + sides, next + sides)
                }
                if j > 0 {
                    tri(*f, next + sides, next, here)
                }
            }
        }
    }
}

pub fun torus(f: *Form, center, normal: vec3, radius, bead: f32, color: int,
    segments: int = 24, rings: int = 7, gloss: int = 100) {
    if f.detail > 0 && f.detail < 1 {
        segments = math.min(segments, math.max(6, int(math.round(f32(segments) * f.detail))))
        rings = math.min(rings, math.max(3, int(math.round(f32(rings) * f.detail))))
    }
    axis := unit(normal)
    x, y := circle_frame(axis)
    id := f.vertices.len
    uv := material(*f, color, gloss)
    for i in 0..segments {
        angle := tau * f32(i) / f32(segments)
        radial := x * math.cos(angle) + y * math.sin(angle)
        for j in 0..rings {
            arc := tau * f32(j) / f32(rings)
            n := radial * math.cos(arc) + axis * math.sin(arc)
            vertex(*f, center + radial * radius + n * bead, n, uv)
            k := id + i * rings
            l := id + ((i + 1) % segments) * rings
            next := (j + 1) % rings
            square(*f, k + j, l + j, l + next, k + next)
        }
    }
}
