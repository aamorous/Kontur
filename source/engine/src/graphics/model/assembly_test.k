package model

import "engine:internal/gfx"

@test fun assembly_window_preserves_an_independent_shadow_proxy() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    shadows(*r, true)
    r.camera = camera_iso({})
    verts := list[Vertex]{{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}
    part := Section{mesh: mesh(*r, &verts, {0, 1, 2})?}
    shadow := mesh(*r, &verts, {0, 2, 1})?
    begin(*r, 960, 540)
    sight_lines(*r, {centre: {1, 0, 0}, radius: 2}, {centre: {2, 0, 0}, radius: 2})
    a := empty_assembly()
    draw_section(*r, part, &a, identity())?
    draw_section(*r, part, &a, identity(), shadow_mesh: shadow, dissolve: 0.75, aperture: Aperture.Secondary)?
    assert(r.queue.len == 2)
    assert(!r.queue[0].veil && r.queue[0].shadow_mesh == part.mesh)
    assert(r.queue[1].veil && r.queue[1].caster && r.queue[1].shadow_mesh == shadow)
    assert(r.queue[1].instance.n0.w == 17.75)
    return ok
}
