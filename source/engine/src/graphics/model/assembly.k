// Rigid, solid-colour GLBs such as equipment and articulated board pieces.
// Bake node transforms via meshfmt, then gather by joint/material override.
// The material table replaces one draw per node with one draw per group.
package model

import "std:math"
import "assets"
import "engine:internal/gfx"
import "meshfmt"
import "std:binary"
import "std:zip"
import "image"

// Optional offline material swatches and per-vertex ambient occlusion.
// Only the GLB determines topology and rigging. Check its CRC before binding.
pub struct Swatches {
    pub source: int
    pub tiles: int
    pub density: f32
    pub material, occlusion, png: string
}

pub struct Section {
    pub tag: int
    pub mesh, mirrored: Mesh
}

pub struct Assembly {
    pub parts: list[Section]
    pub palette: gfx.Texture
    pub triangles, nodes, tiles: int
    pub density: f32
}

pub fun empty_assembly() -> Assembly = {palette: gfx.empty_texture()}

struct Gathered {
    tag: int
    shape: Geometry
}

pub fun palette_byte(n: f32) -> u8 {
    // glTF stores linear factors. The engine's RGBA8 colour atlas is sRGB.
    linear := math.clamp(n, f32(0), f32(1))
    encoded := linear <= 0.0031308 ? linear * 12.92 : 1.055 * math.pow(linear, f32(1.0 / 2.4)) - 0.055
    return u8(encoded * 255 + 0.5)
}

fun gather(parts: &list[meshfmt.Part], tag: fun(&string) -> int, colors: *list[u8], data: &Swatches) -> list[Gathered] or string {
    if parts.len < 1 || parts.len > 16384 {
        return fail "model.assembly: ожидается от 1 до 16384 частей"
    }
    groups: list[Gathered]
    start := 0
    for n, part in &parts {
        if part.texture_path != "" || part.texture_data != none || part.color.w < 0.999 || part.nrm.len != part.pos.len {
            return fail "model.assembly: нужны сплошные цвета и нормали вершин ({part.name})"
        }
        key := tag(part.name)
        index := 0
        for index < groups.len && groups[index].tag != key {
            index += 1
        }
        if index == groups.len {
            groups.push({tag: key})
        }
        colors.push(palette_byte(part.color.x))
        colors.push(palette_byte(part.color.y))
        colors.push(palette_byte(part.color.z))
        colors.push(part.surface_gloss)
        height := (parts.len + 127) / 128
        uv := vec2{ (f32(n % 128) + 0.5) / 128, (f32(n / 128) + 0.5) / f32(height)}
        if data.tiles > 0 {
            tile := int(data.material[n])
            if tile >= data.tiles * data.tiles || start > data.occlusion.len - part.pos.len {
                return fail "model.assembly: неверный номер материала или вершины"
            }
            uv = vec2{f32(tile % data.tiles) + 0.5, f32(tile / data.tiles) + 0.5} / f32(data.tiles)
        }
        base := u32(groups[index].shape.vertices.len)
        for i, p in &part.pos {
            ao := data.tiles > 0 ? f32(data.occlusion[start + i]) / 255 : f32(0)
            groups[index].shape.vertices.push({pos: p, normal: part.nrm[i], uv: uv, occlusion: ao})
        }
        start += part.pos.len
        for id in &part.idx {
            groups[index].shape.indices.push(base + id)
        }
    }
    for colors.len % 512 != 0 {
        colors.push(255)
    }
    return ok groups
}

// Paired rigid parts can share source geometry and a swatch. Reflect the
// original before packing, with reversed winding for back-face culling
// in the main and shadow passes. Do this only for the requested sections.
fun flip_x(g: *Geometry) {
    for v in *g.vertices {
        v.pos.x = -v.pos.x
        v.normal.x = -v.normal.x
    }
    for i in 0..g.indices.len / 3 {
        base := i * 3
        t := g.indices[base]
        g.indices[base] = g.indices[base + 1]
        g.indices[base + 1] = t
    }
}

pub fun assembly(r: *Renderer, path: &string, tag: fun(&string) -> int, surface: &string = "", mirror_x: (fun(int) -> bool)? = none) -> Assembly or string {
    source := assets.read(path)?
    raw := meshfmt.read_gltf(&source, path, assets.read_file)?
    data: Swatches
    if surface != "" {
        binary.decode_compact(assets.read(surface)?, *data, max_alloc: 16777216)?
        if data.source != zip.crc32(&source) || data.tiles < 1 || data.tiles > 16 || data.material.len != raw.len || !(data.density > 0 && data.density <= 1024) {
            return fail "model.assembly: нужно обновить материалы {path}"
        }
    }
    colors: list[u8]
    groups := gather(&raw, tag, *colors, &data)?
    builder: MeshBuilder
    out := empty_assembly()
    out.nodes = raw.len
    tiles := data.tiles > 0 ? data.tiles : 128
    mirrored: list[int]
    for g in *groups {
        append(*builder, g.shape.vertices, g.shape.indices, palette_tiles: tiles, articulated: true)?
        out.triangles += g.shape.indices.len / 3
        copy := -1
        if paired := mirror_x {
            if paired(g.tag) {
                copy = builder.roots.len
                flip_x(*g.shape)
                append(*builder, g.shape.vertices, g.shape.indices, palette_tiles: tiles, articulated: true)?
            }
        }
        mirrored.push(copy)
    }
    if data.tiles > 0 {
        tex := image.decode(data.png)?
        if tex.width != tex.height || tex.width % data.tiles != 0 || tex.width > 2048 {
            return fail "model.assembly: недопустимые размеры текстуры"
        }
        out.tiles, out.density = data.tiles, data.density
        out.palette = gfx.texture(r.gpu, u32(tex.width), u32(tex.height), gfx.Format.RGBA8, image.pixels_copy(&tex)?, true)?
    } else {
        out.palette = gfx.texture(r.gpu, 128, u32(colors.len / 512), gfx.Format.RGBA8, &colors)?
    }
    switch uploaded in upload(*r, &builder) {
    case ok:
        first := 0
        for i, copy in &mirrored {
            out.parts.push({tag: groups[i].tag, mesh: uploaded[first], mirrored: copy >= 0 ? uploaded[copy] : Mesh{}})
            first += copy >= 0 ? 2 : 1
        }
    case fail:
        _ = gfx.free_texture(r.gpu, out.palette)
        return fail uploaded
    }
    return ok out
}

pub fun free_assembly(r: *Renderer, a: *Assembly) {
    for section in &a.parts {
        retire_mesh(*r, section.mesh)
        if section.mirrored != (Mesh{}) {
            retire_mesh(*r, section.mirrored)
        }
    }
    if a.palette != gfx.empty_texture() {
        retire_texture(*r, a.palette)
    }
    a = empty_assembly()
}

pub fun turn(point, rotation: &vec3) -> vec3 {
    x, y, z := rotation_rows(rotation)
    return {math.dot(x, point), math.dot(y, point), math.dot(z, point)}
}

// Rotate a group about a local-space joint, including its pivot offset.
pub fun hinge(base: &Transform, pivot: &vec3, delta_x: f32) -> Transform {
    result := base
    result.rotation.x += delta_x
    result.position += turn(pivot * base.scale, base.rotation) - turn(pivot * base.scale, result.rotation)
    return result
}

pub fun draw_section(r: *Renderer, s: &Section, a: &Assembly, pose: &Transform, tint: &vec4 = {1, 1, 1, 1}, glow: f32 = 0, shadows: bool = true, shadow_mesh: Mesh = {}, dissolve: f32 = 0, aperture: Aperture = Aperture.Whole) -> void or string {
    return draw(*r, s.mesh, pose, tint, a.palette, emission: glow, cast_shadow: shadows, repeat_uv: false, alpha_emission: false, surface_gloss: true, palette_tiles: a.tiles, palette_density: a.density, shadow_mesh: shadow_mesh, dissolve: dissolve, aperture: aperture)
}
