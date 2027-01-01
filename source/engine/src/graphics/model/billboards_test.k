package model

import "std:math"
import "engine:internal/gfx"

@test fun axial_cards_keep_their_roots_and_enclose_every_azimuth_after_quantising() -> void or string {
    for i in 1..127 {
        geometry: Geometry
        width := f32(i) / 16
        assert(math.abs(axial_half_width(width, 7.875) - width) < 0.00001)
        axial_card(*geometry, {47, 0.6, -27}, 9.2, width, 7.875, {1, 0.25}, {0, 0.1}, {0.31, 0.041})?
        assert(geometry.vertices.len == 4 && geometry.indices.len == 6)
        assert(geometry.vertices[0].uv == vec2{1, 0.25} && geometry.vertices[3].uv == vec2{0, 0.1})
        for k, vertex in &geometry.vertices {
            x := (f32(packed_normal(normalized(vertex.normal).x)) - 128) / 127
            assert(math.abs(math.abs(x * (7.875 * (127.0 / 126))) - width) < 0.0001)
            assert((k < 2) == (vertex.normal.y < 0))
            assert(math.abs(vertex.pos.x - 47 - 1.35 * x * (7.875 * (127.0 / 126))) < 0.00001)
            assert(math.abs(vertex.pos.z + 27 - 1.35 * x * (7.875 * (127.0 / 126))) < 0.00001)
        }
    }
    for axis in &{
        vec3{0, -1, 0}, vec3{0, 1, 0}, vec3{-1, 0, 0}, normalized(vec3{-0.35, -0.95, 0.215})
    } {
        chart := axial_instance(axis, 7.875)
        assert(math.abs(math.length(chart.xy) - 1) < 0.00001)
        assert(math.abs(math.dot(chart.xy, axis.xz)) < 0.00001)
        assert(math.sqrt(1 + chart.w * chart.w) < 1.35)
    }
    return ok
}

@test fun tapered_cutouts_keep_the_tip_and_radius_on_both_sides_of_every_width_code() -> void or string {
    for mode in 0..4 {
        wide, inverted := mode % 2 == 1, mode >= 2
        span := wide ? f32(1.75) : 1.1875
        for i in 1..127 {
            g: Geometry
            w := f32(i) / 16
            axial_triangle(*g, {}, 2, w, 7.875, {1, 0}, {0, 1}, {0.30, 0.04}, wide, inverted)?
            assert(g.vertices.len == 3 && g.indices.len == 3)
            for k, v in &g.vertices {
                n := normalized(v.normal)
                x := (f32(packed_normal(n.x)) - 128) / 127
                y := (f32(packed_normal(n.y)) - 128) / 127
                z := (f32(packed_normal(n.z)) - 128) / 127
                assert(math.abs(math.abs(x * (7.875 * (127.0 / 126))) - w) < 0.0001)
                assert((math.abs(z) > math.abs(y)) == wide && math.abs(z) > 0.01)
                assert((z < 0) == inverted && (y > 0) == (k == 2))
                side := k == 2 ? f32(0) : k == 0 ? -span : span
                assert(math.abs(v.pos.x - 1.35 * side * w) < 0.0001 && v.pos.x == v.pos.z)
                assert(v.uv.x == 0.5 - side * 0.5 && v.uv.y == v.pos.y / 2)
                assert((v.uv.y < 0 || v.uv.y > 1) == (k == 2))
            }
        }
    }
    return ok
}

@test fun a_grove_uses_one_cutout_instance_and_rejects_invalid_widths() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu)?
    defer close(*r)
    r.active = true
    atlas := gfx.texture(gpu, 1, 1, gfx.Format.RGBA8, {101, 185, 95, 255}, mipmaps: true)?
    defer {
        _ = gfx.free_texture(gpu, atlas)
    }
    g: Geometry
    for width in &{
        f32(0), -1, 4.03
    } {
        switch axial_triangle(*g, {}, 1, width, 4, {}, {1, 1}) {
        case ok:
            assert(false)
        case fail:
        }
        switch axial_card(*g, {}, 1, width, 4, {}, {1, 1}) {
        case ok:
            assert(false)
        case fail:
        }
    }
    assert(g.vertices.len == 0 && g.indices.len == 0)
    for x in -12..13 {
        axial_card(*g, {f32(x), 0, 0}, 3, 1, 4, {0, 1}, {1, 0})?
    }
    grove := mesh(*r, g.vertices, g.indices)?
    for angle in &{
        f32(0), 61, 194, 270
    } {
        r.camera = camera_iso({}, 36, angle, 43)
        begin(*r, 896, 448)
        draw(*r, grove, identity(), texture: atlas, surface_grid: false, repeat_uv: false, alpha_emission: false, cast_shadow: false, axial_radius: 4)?
        assert(r.queue.len == 1)
        item := &r.queue[0].instance
        assert(item.n2.w == -64 && item.uv_rect == axial_instance(r.depth_axis, 4))
        _, triangles, shadows := queue_cost(&r)
        assert(triangles == 50 && shadows == 0)
    }
    begin(*r, 896, 448)
    moved := Transform{position: {1, 2, -2}, scale: {0.75, 1.5, 0.75}}
    draw(*r, grove, moved, texture: atlas, surface_grid: false, repeat_uv: false, alpha_emission: false, axial_radius: 4)?
    assert(r.queue[0].instance.uv_rect == axial_instance(r.depth_axis, 3))
    moved.scale.z = 0.8
    switch draw(*r, grove, moved, texture: atlas, surface_grid: false, repeat_uv: false, alpha_emission: false, axial_radius: 4) {
    case ok:
        assert(false)
    case fail:
    }
    switch draw(*r, grove, identity(), texture: atlas, axial_radius: 4) {
    case ok:
        assert(false)
    case fail:
    }
    return ok
}
