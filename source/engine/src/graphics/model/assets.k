package model

import "meshfmt"
import "assets"
import kimg "../image/native.h"
import "engine:internal/gfx"
import "std:strings"
import "std:crypto"
import "std:math"

pub struct AssetPart {
    pub name: string
    pub mesh: Mesh
    pub texture: gfx.Texture
    pub color: vec4
}

pub struct Asset {
    pub parts: list[AssetPart]
    textures: list[gfx.Texture]
}

pub fun free_asset(r: *Renderer, asset: *Asset) {
    for part in &asset.parts {
        retire_mesh(*r, part.mesh)
    }
    for texture in &asset.textures {
        retire_texture(*r, texture)
    }
    asset.parts.clear()
    asset.textures.clear()
}

pub fun asset_data(r: *Renderer, data, path: &string, scenery: bool = false) -> Asset or string {
    raw: list[meshfmt.Part]
    lower := strings.to_lower(path)
    if strings.ends(&lower, ".obj") {
        raw = meshfmt.read_obj(data, path)?
    }
    else if strings.ends(&lower, ".stl") {
        raw = meshfmt.read_stl(data, path)?
    }
    else {
        raw = meshfmt.read_gltf(data, path, assets.read_file)?
    }
    return asset_parts(*r, &raw, scenery)
}

// Accept decoded or partitioned meshes without reloading textures, retaining
// CPU streams or uploading a redundant full copy before the separate parts.
pub fun asset_parts(r: *Renderer, raw: &list[meshfmt.Part], scenery: bool = false) -> Asset or string {
    out: Asset
    defer free_asset(*r, *out)
    builder: MeshBuilder
    cache: map[string, gfx.Texture]
    for part in &raw {
        vertices: list[Vertex]
        vertices.reserve(part.pos.len)
        for i, p in &part.pos {
            vertices.push({pos: p, normal: part.nrm.len > i ? part.nrm[i] : vec3{}, uv: part.uv.len > i ? part.uv[i] : vec2{}})
        }
        if part.nrm.len == 0 {
            if part.idx.len % 3 != 0 {
                return fail "model.asset_parts: неполный треугольник"
            }
            // Accumulate shared face normals once at load, then normalize.
            for tri in 0..part.idx.len / 3 {
                a := int(part.idx[tri * 3])
                b := int(part.idx[tri * 3 + 1])
                c := int(part.idx[tri * 3 + 2])
                if a < 0 || b < 0 || c < 0 || a >= part.pos.len || b >= part.pos.len || c >= part.pos.len {
                    return fail "model.asset_parts: индекс вне вершин"
                }
                normal := math.cross(part.pos[b] - part.pos[a], part.pos[c] - part.pos[a])
                vertices[a].normal += normal
                vertices[b].normal += normal
                vertices[c].normal += normal
            }
            for i in 0..vertices.len {
                n := math.length(vertices[i].normal)
                if n > 0 {
                    vertices[i].normal /= n
                }
            }
        }
        if scenery {
            append_carving(*builder, {vertices: vertices, indices: part.idx}, 52, 17, 2.2, separate: false)?
        } else {
            append(*builder, &vertices, part.idx)?
        }
        out.parts.push({name: part.name.clone(), color: part.color, texture: gfx.empty_texture()})
        if part.texture_path == "" && part.texture_data == none {
            continue
        }
        key: string
        if part.texture_path != "" {
            key.push("file:")
            key.push(part.texture_path)
        }
        else if part.texture_key != "" {
            key.push("data:")
            key.push(part.texture_key)
        }
        else if bytes := part.texture_data.clone() {
            key.push("data:")
            key.push(crypto.hex(crypto.sha256(bytes)))
        }
        if texture := cache.get(key) {
            out.parts[out.parts.len - 1].texture = texture
            continue
        }
        texture: gfx.Texture = gfx.empty_texture()
        if bytes := part.texture_data.clone() {
            texture = asset_texture(*r, bytes)?
        }
        else {
            bytes := assets.read(part.texture_path)?
            texture = asset_texture(*r, &bytes)?
        }
        out.parts[out.parts.len - 1].texture = texture
        out.textures.push(texture)
        cache[key] = texture
    }
    handles := upload(*r, &builder)?
    for i in 0..out.parts.len {
        out.parts[i].mesh = handles[i]
    }
    return ok out.take()
}

pub fun load(r: *Renderer, path: &string, scenery: bool = false) -> Asset or string {
    data := assets.read(path)?
    return asset_data(*r, &data, path, scenery)
}

pub fun draw_asset(r: *Renderer, asset: &Asset, transform: &Transform, tint: &vec4 = {1, 1, 1, 1}) -> void or string {
    for part in &asset.parts {
        draw(*r, part.mesh, transform, part.color * tint, part.texture)?
    }
    return ok
}

file fun asset_texture(r: *Renderer, bytes: &string) -> gfx.Texture or string {
    unsafe {
        width, height, status: i32
        length: u64
        pixels := kimg.decode(ptr[void](bytes), bytes.len, 67108864, 0, addr(width), addr(height), addr(length), addr(status))
        if pixels == {} {
            return fail "model: картинка: {string(kimg.message(status))}"
        }
        defer kimg.release(pixels)
        return gfx.texture(r.gpu, u32(width), u32(height), gfx.Format.RGBA8, pixels[0..int(length)], true)
    }
}
