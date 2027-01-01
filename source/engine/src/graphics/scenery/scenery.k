// Shared static scenery list. Cache immutable primitive handles, material
// bindings, bounds and transforms at load time. Renderer handles instancing.
package scenery

import "std:math"
import "std:build"
import "model"
import "image"
import "assets"
import "engine:internal/gfx"

pub struct Piece {
    pub pose: model.Transform
    pub tint, uv: vec4
    pub form: model.Primitive
    pub tile: int
    pub emission, cutoff: f32
    pub shadow: bool
}

pub struct Set {
    pub pieces: list[Piece]
}

pub struct Kit {
    pub meshes: model.Mesh[5]
    pub textures: list[gfx.Texture]
}

pub fun open(r: *model.Renderer) -> Kit or string {
    k: Kit
    for i in 0..5 {
        k.meshes[i] = model.primitive(*r, model.Primitive(i))?
    }
    k.textures.push(gfx.empty_texture())
    return ok k
}

pub fun close(k: *Kit, gpu: &gfx.Device) {
    for i in 1..k.textures.len {
        _ = gfx.free_texture(gpu, k.textures[i])
    }
    k = {}
}

pub fun material(k: *Kit, gpu: &gfx.Device, path: &string, max_edge: int = 1024, mobile_edge: int = 768) -> int or string {
    limit := max_edge
    when build.os == "android" || build.os == "ios" {
        limit = math.min(limit, mobile_edge)
    }
    img := image.decode(assets.read(path)?, max_edge: limit)?
    texture := gfx.texture(gpu, u32(img.width), u32(img.height), gfx.Format.RGBA8, image.pixels_copy(&img)?, true)?
    k.textures.push(texture)
    return ok k.textures.len - 1
}

pub fun contact(k: *Kit, gpu: &gfx.Device) -> int or string {
    pixels: list[u8]
    for y in 0..64 {
        for x in 0..64 {
            p := vec2{f32(x) - 31.5, f32(y) - 31.5} / 31.5
            alpha := 1 - math.smoothstep(f32(0.09), f32(0.98), math.length(p))
            pixels.push(15)
            pixels.push(16)
            pixels.push(24)
            pixels.push(u8(alpha * 156))
        }
    }
    k.textures.push(gfx.texture(gpu, 64, 64, gfx.Format.RGBA8, &pixels)?)
    return ok k.textures.len - 1
}

pub fun put(s: *Set, form: model.Primitive, at, size: vec3, tint: vec4, angle: vec3 = {}, tile: int = 0, repeat: vec2 = {1, 1}, shadow: bool = true, glow: f32 = 0, cutoff: f32 = 0) {
    s.pieces.push({form: form, pose: {position: at, scale: size, rotation: angle}, tint: tint, tile: tile, uv: {0, 0, repeat.x, repeat.y}, shadow: shadow, emission: glow, cutoff: cutoff})
}

pub fun box(s: *Set, at, size: vec3, tint: vec4, angle: vec3 = {}, tile: int = 0, repeat: vec2 = {1, 1}, shadow: bool = true, glow: f32 = 0, cutoff: f32 = 0) {
    put(*s, model.Primitive.Cube, at, size, tint, angle, tile, repeat, shadow, glow, cutoff)
}

pub fun round(s: *Set, at, size: vec3, tint: vec4, angle: vec3 = {}, shadow: bool = true, glow: f32 = 0, cutoff: f32 = 0) {
    put(*s, model.Primitive.Cylinder, at, size, tint, angle, shadow: shadow, glow: glow, cutoff: cutoff)
}

pub fun orb(s: *Set, at, size: vec3, tint: vec4, angle: vec3 = {}, shadow: bool = true, glow: f32 = 0, cutoff: f32 = 0) {
    put(*s, model.Primitive.Sphere, at, size, tint, angle, shadow: shadow, glow: glow, cutoff: cutoff)
}

pub fun ground(s: *Set, at: vec3, size: vec2, tint: vec4, tile: int, repeat: vec2 = {1, 1}, yaw: f32 = 0) {
    put(*s, model.Primitive.Plane, at, {size.x, 1, size.y}, tint, {0, yaw, 0}, tile, repeat, false)
}

pub fun segment(a, b: vec3, width: f32) -> model.Transform {
    d := b - a
    horizontal := math.length(vec2{d.x, d.z})
    return {position: (a + b) * 0.5, rotation: {math.atan2(horizontal, d.y) * 57.29578, math.atan2(d.x, d.z) * 57.29578, 0}, scale: {width, math.length(d), width}}
}

pub fun beam(s: *Set, a, b: vec3, width: f32, tint: vec4, glow: f32 = 0, cutoff: f32 = 0) {
    t := segment(a, b, width)
    box(*s, t.position, t.scale, tint, t.rotation, glow: glow, cutoff: cutoff)
}

pub fun paint(r: *model.Renderer, kit: &Kit, s: &Set, focus: vec3, detail: f32 = 1) -> void or string {
    for p in &s.pieces {
        if p.cutoff > 0 {
            d := p.pose.position - focus
            if math.dot(d, d) > p.cutoff * p.cutoff * detail * detail {
                continue
            }
        }
        if p.tile < 0 || p.tile >= kit.textures.len {
            return fail "scenery: неизвестный материал"
        }
        draw_texture := kit.textures[p.tile]
        model.draw(*r, kit.meshes[int(p.form)], p.pose, p.tint, draw_texture, p.uv, emission: p.emission,
            cast_shadow: p.shadow, blend_texture_alpha: p.tint.w < 0.999, alpha_emission: false, anisotropic: detail >= 0.99 && p.form == model.Primitive.Plane, mirror_tiles: p.tile > 0 && (p.uv.z != 1 || p.uv.w != 1))?
    }
    return ok
}

pub fun cast(r: *model.Renderer, kit: &Kit, kind: model.Primitive, at, size: vec3, color: vec4, rotation: vec3 = {}, glow: f32 = 0, shadow: bool = true, tile: int = 0) -> void or string {
    return model.draw(*r, kit.meshes[int(kind)], {position: at, rotation: rotation, scale: size}, color, kit.textures[tile], emission: glow, cast_shadow: shadow, blend_texture_alpha: color.w < 0.999, alpha_emission: false)
}
