package model

import "std:math"
import "engine:internal/gfx"

@test fun animated_and_still_water_share_an_atlas_without_changing_ordinary_instances() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu)?
    defer close(*r)
    r.active = true
    r.camera = camera_iso({}, 10, 23, 37, 160)
    part := mesh(*r, {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}, {0, 1, 2})?
    uv := vec4{0.12, 0.21, 0.25, 0.50}
    begin(*r, 512, 512)
    draw(*r, part, identity(), uv_rect: uv, water_time: 8, repeat_uv: false, cast_shadow: false)?
    draw(*r, part, identity(), uv_rect: uv, water_time: 32008, repeat_uv: false, cast_shadow: false)?
    draw(*r, part, identity(), uv_rect: uv, water_time: 1, calm_water: true)?
    draw(*r, part, identity(), uv_rect: uv, emission: 0.3)?
    draw(*r, part, identity(), palette_tiles: 20, snow_cover: true)?
    draw(*r, part, identity(), terrain_detail_meters: 4, snow_cover: true)?
    draw(*r, part, identity(), water_time: 1, snow_cover: true)?
    draw(*r, part, identity(), surface_gloss: true, snow_cover: true)?
    draw(*r, part, identity(), translucent_sheen: true, snow_cover: true)?
    draw(*r, part, identity(), translucent_sheen: true, snow_cover: true, water_time: 2)?
    metal := gfx.texture(gpu, 2, 2, gfx.Format.RGBA8, {255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255}, mipmaps: true)?
    defer {
        _ = gfx.free_texture(gpu, metal)
    }
    draw(*r, part, identity(), texture: metal, snow_cover: true, anisotropic: true)?
    draw(*r, part, identity(), texture: metal, water_time: 4, anisotropic: true)?
    draw(*r, part, identity(), texture: metal, translucent_sheen: true, anisotropic: true)?
    draw(*r, part, identity(), palette_tiles: 20, snow_cover: true, dissolve: 0.5)?
    draw(*r, part, identity(), color: {1, 1, 1, 0.52}, dissolve: 1)?
    draw(*r, part, identity(), cast_shadow: false, dissolve: 1)?
    assert(r.queue.len == 15)
    assert(r.queue[13].instance.n0.w == 1.5 && r.queue[13].instance.n2.w == 328 && !r.queue[13].transparent)
    assert(r.queue[14].instance.n0.w == 0 && r.queue[14].transparent)
    assert(r.queue[10].instance.n2.w == 832 && r.queue[11].instance.n2.w == 800 && r.queue[12].instance.n2.w == 768)
    assert(r.queue[8].instance.n2.w == 256 && r.queue[9].instance.n2.w == 288)
    assert(r.queue[4].instance.n2.w == 328 && r.queue[4].instance.uv_rect.w == 20)
    assert(r.queue[5].instance.n2.w == 336 && r.queue[5].instance.uv_rect.w == 4)
    assert(r.queue[6].instance.n2.w == 288 && r.queue[7].instance.n2.w == 32)
    a, b := r.queue[0].instance, r.queue[1].instance
    assert(a.uv_rect == uv && a.n2.w == 290 && a.n1.w == b.n1.w)
    assert(math.abs(a.n1.w - 1.5707963) < 0.0001 && !r.queue[0].caster)
    assert(r.queue[2].instance.n2.w == 288 && r.queue[2].instance.n1.w < 0)
    assert(r.queue[3].instance.n2.w == 0 && r.queue[3].instance.n1.w == 0.3 && r.queue[3].instance.uv_rect == uv)
    draw(*r, part, identity(), texture: metal, skin_diffuse: true, translucent_sheen: true, anisotropic: true, repeat_uv: false)?
    draw(*r, part, identity(), skin_diffuse: true, water_time: 2)?
    draw(*r, part, identity(), skin_diffuse: true, snow_cover: true, surface_grid: false)?
    assert(r.queue[15].instance.n2.w == 866 && r.queue[16].instance.n2.w == 288 && r.queue[17].instance.n2.w == 353)
    draw(*r, part, identity(), texture: metal, skin_diffuse: true, surface_gloss: true, anisotropic: true, repeat_uv: false)?
    draw(*r, part, identity(), skin_diffuse: true, surface_gloss: true)?
    assert(r.queue[18].instance.n2.w == 930 && r.queue[19].instance.n2.w == 352)
    draw(*r, part, identity(), texture: metal, water_time: 4, shoreline: true, anisotropic: true, emission: 0.46)?
    draw(*r, part, identity(), water_time: 0, shoreline: true, calm_water: true)?
    assert(r.queue[20].instance.n2.w == 960 && r.queue[20].instance.uv_rect.x == 0.46)
    assert(r.queue[21].instance.n2.w == 448 && r.queue[21].instance.n1.w < 0)
    switch draw(*r, part, identity(), water_time: 4, shoreline: true, uv_rect: uv) {
    case ok:
        assert(false)
    case fail:
    }
    assert(r.queue.len == 22)
    draw(*r, part, identity(), uv_rect: uv, water_time: 8, sheltered_water: true, repeat_uv: false)?
    draw(*r, part, identity(), uv_rect: uv, water_time: 32008, sheltered_water: true, calm_water: true)?
    still := &r.queue[22].instance
    assert(still.n2.w == 482 && still.uv_rect == uv && still.n1.w == a.n1.w)
    assert(r.queue[23].instance.n2.w == 480 && r.queue[23].instance.n1.w < 0)
    switch draw(*r, part, identity(), water_time: 4, shoreline: true, sheltered_water: true) {
    case ok:
        assert(false)
    case fail:
    }
    assert(r.queue.len == 24)
    return ok
}
