// Packed lighting for a static scenery.Set. Each plane or cuboid face is a
// separate chart. Its texture coordinates occupy the existing UV16 stream.
// Material repeat uses world coordinates and keeps its full texel density.
package lightfield

import "std:math"
import "std:binary"
import "model"
import "scenery"
import "engine:internal/gfx"
import "image"
import "assets"

pub const VERSION = 1
pub const GRID = 128

pub struct Chart {
    pub piece, face, x, y, w, h: int
}

pub struct Atlas {
    pub version, pieces: int
    pub charts: list[Chart]
    pub probes, png: string
}

pub struct Face {
    pub at, across, down, normal: vec3
}

pub struct Draw {
    pub mesh: model.Mesh
    pub tile: int
    pub uv: vec4
    pub center: vec3
    pub cutoff: f32
}

pub struct Scene {
    pub lit: gfx.Texture
    pub remainder: scenery.Set
    pub draws: list[Draw]
    probes: string
}

pub fun surface(p: &scenery.Piece, geometry: &model.Geometry, side: int) -> Face {
    t := &p.pose
    v := &geometry.vertices
    i := side * 4
    origin := v[i + 3].pos
    return {
        at: t.position + model.turn(origin * t.scale, t.rotation),
        across: model.turn((v[i + 2].pos - origin) * t.scale, t.rotation),
        down: model.turn((v[i].pos - origin) * t.scale, t.rotation),
        normal: model.turn(v[i].normal, t.rotation)
    }
}

pub fun eligible(p: &scenery.Piece) -> bool = (p.form == model.Primitive.Plane || p.form == model.Primitive.Cube) && p.tint.w >= 0.999 && p.emission == 0

struct Batch {
    key, tile: int
    geometry: model.Geometry
    cutoff: f32
    anchor: vec3
}

fun quad(g: *model.Geometry, f: &Face, origin, span: vec2) {
    base := u32(g.vertices.len)
    g.vertices.push({pos: f.at + f.down, normal: f.normal, uv: origin + vec2{0, span.y}})
    g.vertices.push({pos: f.at + f.down + f.across, normal: f.normal, uv: origin + span})
    g.vertices.push({pos: f.at + f.across, normal: f.normal, uv: origin + vec2{span.x, 0}})
    g.vertices.push({pos: f.at, normal: f.normal, uv: origin})
    for k in &u32[6] {
        0, 1, 2, 0, 2, 3
    } {
        g.indices.push(base + k)
    }
}

pub fun exposure(s: &Scene, point: vec3) -> f32 {
    if s.probes.len != GRID * GRID {
        return 1
    }
    x := math.clamp(point.x * 2 + 63.5, f32(0), f32(GRID) - 1.01)
    y := math.clamp(point.z * 2 + 63.5, f32(0), f32(GRID) - 1.01)
    k := int(x) + int(y) * GRID
    u, v := x - math.floor(x), y - math.floor(y)
    a := math.lerp(f32(s.probes[k]), f32(s.probes[k + 1]), u)
    b := math.lerp(f32(s.probes[k + GRID]), f32(s.probes[k + GRID + 1]), u)
    return math.lerp(a, b, v) / 255
}

fun group_span(faces: int, near_only: bool) -> f32 {
    if near_only {
        return 13
    }
    return faces < 650 ? 42 : faces < 2100 ? 26 : faces < 5600 ? 17 : 13
}

pub fun load(r: *model.Renderer, gpu: &gfx.Device, set: &scenery.Set, name: &string, material: fun(int) -> vec2) -> Scene or string {
    data: Atlas
    binary.decode_compact(assets.read(name)?, *data, max_alloc: 33554432)?
    if data.version != VERSION || data.pieces != set.pieces.len || data.charts.len == 0 || data.probes.len != GRID * GRID {
        return fail "lightfield: пересоберите карту освещения {name}"
    }
    atlas := image.decode(data.png)?
    batches: list[Batch]
    index: map[int, int]
    out := Scene{lit: gfx.empty_texture(), probes: data.probes.take()}
    cube, plane := model.primitive_data(model.Primitive.Cube), model.primitive_data(model.Primitive.Plane)
    dims := vec2{f32(atlas.width), f32(atlas.height)}
    // A rare finish such as a sill or trim should not require one draw per
    // street block. Keep tight cells on dense materials for occlusion and
    // on the short-distance layer, where early rejection matters most.
    usage: map[int, int]
    for c in &data.charts {
        if c.piece >= 0 && c.piece < set.pieces.len {
            tile := set.pieces[c.piece].tile
            total := usage.get(tile) or 0
            usage[tile] = total + 1
        }
    }
    for c in &data.charts {
        if c.piece < 0 || c.piece >= set.pieces.len || c.x < 0 || c.y < 0 || c.w < 1 || c.h < 1 || c.x > atlas.width - c.w || c.y > atlas.height - c.h {
            return fail "lightfield: недопустимая область атласа"
        }
        p := &set.pieces[c.piece]
        if !eligible(p) || c.face < 0 || c.face >= (p.form == model.Primitive.Plane ? 1 : 6) {
            return fail "lightfield: изменилась геометрия {name}"
        }
        f := p.form == model.Primitive.Plane ? surface(p, &plane, c.face) : surface(p, &cube, c.face)
        mid := f.at + (f.across + f.down) * 0.5
        short := p.cutoff > 0 && p.cutoff < 21
        // Fine details can disappear independently from a building.
        span_m := group_span(usage[p.tile], short)
        cell_x := int(math.floor(mid.x / span_m))
        cell_z := int(math.floor(mid.z / span_m))
        key := p.tile * 131072 + (short ? 65536 : 0) + (cell_x + 127) * 256 + cell_z + 127
        if !index.has(key) {
            index[key] = batches.len
            batches.push({key: key, tile: p.tile, cutoff: short ? 26 : 0, anchor: { (f32(cell_x) + 0.5) * span_m, 2, (f32(cell_z) + 0.5) * span_m}})
        }
        uv := vec2{f32(c.x) + 0.5, f32(c.y) + 0.5} / dims
        span := vec2{f32(c.w - 1), f32(c.h - 1)} / dims
        quad(*batches[index[key]].geometry, f, uv, span)
    }
    builder: model.MeshBuilder
    for b in &batches {
        model.append(*builder, b.geometry.vertices, b.geometry.indices, false)?
    }
    uploaded := model.upload(*r, &builder)?
    for i, b in &batches {
        scale := material(b.tile)
        out.draws.push({mesh: uploaded[i], tile: b.tile, center: b.anchor, cutoff: b.cutoff, uv: {0, 0, scale.x, scale.y}})
    }
    for p in &set.pieces {
        if !eligible(p) {
            copy := p
            strength := exposure(&out, p.pose.position)
            if p.pose.position.y <= 3 && p.tint.w >= 0.999 && p.emission == 0 {
                copy.tint *= vec4{strength, strength, strength, 1}
            }
            copy.shadow = false
            out.remainder.pieces.push(copy)
        }
    }
    out.lit = gfx.texture(gpu, u32(atlas.width), u32(atlas.height), gfx.Format.RGBA8, image.pixels_copy(&atlas)?)?
    return ok out
}

pub fun close(r: *model.Renderer, gpu: &gfx.Device, s: *Scene) {
    for b in &s.draws {
        _ = model.free(*r, b.mesh)
    }
    if s.lit != gfx.empty_texture() {
        _ = gfx.free_texture(gpu, s.lit)
    }
    s = {lit: gfx.empty_texture()}
}

pub fun draw(r: *model.Renderer, k: &scenery.Kit, s: &Scene, focus: vec3, detail: f32) -> void or string {
    r.lightmap = s.lit
    for b in &s.draws {
        if b.cutoff > 0 && math.length(b.center - focus) > b.cutoff * detail {
            continue
        }
        model.draw(*r, b.mesh, model.identity(), texture: k.textures[b.tile], uv_rect: b.uv, cast_shadow: false, mirror_tiles: true, lightmapped: true, anisotropic: detail >= 0.99, alpha_emission: false)?
    }
    return scenery.paint(*r, k, s.remainder, focus, detail)
}
