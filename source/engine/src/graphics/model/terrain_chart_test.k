package model

import "std:math"
import "engine:internal/gfx"

@test fun terrain_projection_keeps_the_map_grain_and_wetness_in_a_single_instance() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu)?
    defer close(*r)
    r.active = true
    r.camera = camera_iso({}, 10, 23, 37, 160)
    part := mesh(*r, {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}, {0, 1, 2})?
    begin(*r, 512, 512)
    tile := gfx.texture(gpu, 1, 1, gfx.Format.RGBA8, {119, 121, 123, 132}, mipmaps: true)?
    defer {
        _ = gfx.free_texture(gpu, tile)
    }
    for snow in &{
        false, true
    } {
        for wet in &{
            f32(0), f32(0.353), f32(1), f32(2.5)
        } {
            draw(*r, part, identity(), texture: tile, terrain_detail_meters: 3.6, snow_cover: snow, anisotropic: true, terrain_chart: {-4, -2, 8}, terrain_wetness: wet, emission: 0.271)?
            item := &r.queue[r.queue.len - 1].instance
            assert(item.uv_rect == vec4{-4, -0.125, -2, 3.6})
            assert(item.n1.w == 0.271)
            assert(int(item.n2.w) == (snow ? 848 : 528))
            assert(math.abs(math.fract(item.n2.w) * 4 - math.min(wet, f32(1))) < 0.00023)
        }
    }
    draw(*r, part, identity(), texture: tile, terrain_detail_meters: 3.6, terrain_layers: true, terrain_chart: {-512, -512, 1024})?
    assert(r.queue[8].instance.uv_rect == vec4{-512, -1.0 / 1024, -512, -3.6})
    draw(*r, part, identity(), texture: tile, terrain_detail_meters: 3.6, terrain_wetness: 0.72)?
    assert(r.queue[9].instance.n2.w == 16 && r.queue[9].instance.uv_rect.y == 0.72)
    for bad in &{
        vec3{0, 0, -6}, vec3{8, 6, 0}
    } {
        switch draw(*r, part, identity(), texture: tile, terrain_detail_meters: 3.6, terrain_chart: bad) {
        case ok:
            assert(false)
        case fail:
        }
    }
    switch draw(*r, part, identity(), texture: tile, terrain_chart: {1, 2, 8}) {
    case ok:
        assert(false)
    case fail:
    }
    assert(r.queue.len == 10)
    draw(*r, part, identity(), texture: tile, terrain_detail_meters: 3.6, coastal_ground: true, snow_cover: true, terrain_wetness: 0.25)?
    assert(r.queue[10].instance.uv_rect.y == 2.25 && r.queue[10].instance.n2.w == 336)
    for invalid in 0..4 {
        switch draw(*r, part, identity(), texture: invalid == 3 ? gfx.empty_texture() : tile, terrain_detail_meters: invalid == 0 ? 0 : 3.6, terrain_layers: invalid == 1, terrain_chart: invalid == 2 ? vec3{0, 0, 8} : vec3{}, coastal_ground: true) {
        case ok:
            assert(false)
        case fail:
        }
    }
    assert(r.queue.len == 11)
    draw(*r, part, identity(), texture: tile, terrain_detail_meters: 1.6, terrain_layers: true, terrain_wetness: 0.42, terrain_macro_meters: 16)?
    assert(r.queue[11].instance.uv_rect == vec4{0.0625, 0.42, 1, -1.6})
    assert(r.queue[11].instance.n2.w == 16)
    draw(*r, part, identity(), texture: tile, terrain_detail_meters: 1.6, terrain_layers: true, uv_rect: {17, 1, 1, 1})?
    assert(r.queue[12].instance.uv_rect.x == 0)
    for invalid in 0..5 {
        switch draw(*r, part, identity(), texture: tile, terrain_detail_meters: 1.6, terrain_layers: invalid != 0, terrain_chart: invalid == 1 ? vec3{0, 0, 8} : vec3{}, terrain_macro_meters: invalid == 2 ? 1.6 : invalid == 3 ? f32(-1) : invalid == 4 ? f32(0.8) : f32(26)) {
        case ok:
            assert(false)
        case fail:
        }
    }
    assert(r.queue.len == 13)
    draw(*r, part, identity(), texture: tile, alpha_emission: false, repeat_uv: false, foliage_start: 37, foliage_range: 121)?
    assert(r.queue[13].instance.n1.w == -37 && r.queue[13].instance.uv_rect.w == 121)
    for invalid in 0..4 {
        switch draw(*r, part, identity(), texture: tile, alpha_emission: false, repeat_uv: false, foliage_start: invalid == 0 ? f32(-1) : f32(37), foliage_range: invalid == 1 ? 0 : invalid == 2 ? 37 : 121, emission: invalid == 3 ? f32(0.2) : f32(0)) {
        case ok:
            assert(false)
        case fail:
        }
    }
    assert(r.queue.len == 14)
    return ok
}
