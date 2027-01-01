package model

import "engine:internal/gfx"
import "viewport"

@test fun single_layer_culling_follows_the_object_and_camera() -> void or string {
    p: list[Vertex] = {{pos: {-0.5, -0.5, 0}}, {pos: {0.5, -0.5, 0}}, {pos: {0, 0.5, 0}}}
    ix: list[u32] = {0, 1, 2, 0, 2, 1}
    c := camera_look({0, 0, 4}, {})
    t := identity()
    t.scale = {2, 1, 0.8}
    f: Front
    cull(*f, &p, &ix, c, t, 480, 640)?
    assert(visible_faces(&f) == 1 && f.indices[1] == 1)
    t.rotation.y = 180
    cull(*f, &p, &ix, c, t, 480, 640)?
    assert(visible_faces(&f) == 1 && f.indices[1] == 2)
    c.fov, c.size = 0, 5
    cull(*f, &p, &ix, c, t, 480, 640)?
    assert(visible_faces(&f) == 1 && f.indices[1] == 2)
    t.position.x = 8
    cull(*f, &p, &ix, c, t, 480, 640)?
    assert(visible_faces(&f) == 0)
    t.position.x = 1.9
    cull(*f, &p, &ix, c, t, 480, 640)?
    assert(visible_faces(&f) == 1)
    switch cull(*f, &p, {0, 1, 2, 0, 2, 3}, c, t, 480, 640) {
    case ok:
        assert(false)
    case fail:
    }
    assert(visible_faces(&f) == 0)
    return ok
}

@test fun front_stream_is_restored_for_the_next_view() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32, single_layer: true)?
    defer close(*r)
    r.active = true
    r.offscreen = true
    r.camera = camera_look({0, 0, 4}, {})
    p: list[Vertex] = {{pos: {-0.5, -0.5, 0}, normal: {0, 0, 1}}, {pos: {0.5, -0.5, 0}, normal: {0, 0, 1}}, {pos: {0, 0.5, 0}, normal: {0, 0, 1}}}
    ix: list[u32] = {0, 1, 2, 0, 2, 1}
    m := dynamic_mesh(*r, &p, &ix)?
    before := r.meshes[m]
    f: Front
    front_faces(*f, m, &p, &ix, r.camera, identity(), 512, 512)?
    begin(*r, 512, 512)
    shadows(*r, false)
    draw(*r, m, identity(), {1, 1, 1, 0.8}, single_layer: true, cast_shadow: false)?
    view_size := viewport.View{512, 512, 512, 512, 1}
    prepare(*r, view_size)?
    ready := gfx.begin_frame(gpu)?
    assert(ready)
    defer gfx.cancel_frame(gpu)
    record_front(*r, view_size, &f, {})?
    assert(r.meshes[m].count == before.count && r.meshes[m].indices == before.indices)
    assert(gfx.stats(gpu).triangles == 2)
    return ok
}

@test fun stationary_front_shares_a_pass_with_two_moving_meshes() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32, single_layer: true)?
    defer close(*r)
    r.active, r.offscreen = true, true
    r.camera = camera_look({0, 0, 4}, {})
    p: list[Vertex] = {{pos: {-0.5, -0.5, 0}, normal: {0, 0, 1}}, {pos: {0.5, -0.5, 0}, normal: {0, 0, 1}}, {pos: {0, 0.5, 0}, normal: {0, 0, 1}}}
    ix: list[u32] = {0, 1, 2, 0, 2, 1}
    joined := empty_mesh_builder()
    append(*joined, &p, &ix, false)?
    append(*joined, &p, &ix, false)?
    parts := upload(*r, &joined)?
    a := dynamic_mesh(*r, &p, &ix)?
    b := dynamic_mesh(*r, &p, &ix)?
    item := parts[1]
    before := r.meshes[item]
    f, g, h: Front
    front_faces(*f, a, &p, &ix, r.camera, identity(), 512, 512)?
    front_faces(*g, b, &p, &ix, r.camera, identity(), 512, 512)?
    front_faces(*h, item, &p, &ix, r.camera, identity(), 512, 512)?
    begin(*r, 512, 512)
    shadows(*r, false)
    draw(*r, a, identity())?
    draw(*r, b, identity())?
    draw(*r, item, identity())?
    size := viewport.View{512, 512, 512, 512, 1}
    prepare(*r, size)?
    _, whole, _ := queue_cost(&r)
    _, clipped, _ := queue_cost(&r, front: &h)
    assert(whole == 6 && clipped == 5)
    assert(gfx.begin_frame(gpu)?)
    defer gfx.cancel_frame(gpu)
    switch record_front(*r, size, &f, &g, &f) {
    case ok:
        assert(false)
    case fail:
    }
    h.mesh = submesh(*r, item, 0, 1)?
    switch record_front(*r, size, &f, &g, &h) {
    case ok:
        assert(false)
    case fail:
    }
    assert(r.meshes[a].count == 6 && r.meshes[b].count == 6)
    h.mesh = item
    record_front(*r, size, &f, &g, &h)?
    assert(gfx.stats(gpu).triangles == 3)
    assert(r.meshes[item].indices == before.indices && r.meshes[item].count == before.count)
    assert(r.meshes[item].vertex_offset == before.vertex_offset && r.meshes[item].index_offset == before.index_offset)
    assert(r.meshes[a].count == 6 && r.meshes[b].count == 6)
    return ok
}

@test fun folded_shell_partitions_only_visible_triangles_once() -> void or string {
    p: list[Vertex] = {
        {
            pos: {-0.5, -0.5, 0}
        }, {pos: {0.5, -0.5, 0}}, {pos: {0, 0.5, 0}},
        {
            pos: {-0.5, -0.5, 0.1}
        }, {pos: {0.5, -0.5, 0.1}}, {pos: {0, 0.5, 0.1}}
    }
    ix: list[u32] = {3, 4, 5, 0, 2, 1, 0, 1, 2}
    camera := camera_look({0, 0, 4}, {})
    f: Front
    front_faces(*f, {}, &p, &ix, camera, identity(), 512, 512, {0, 0, 0, 0, 0, 1})?
    assert(visible_faces(&f) == 2 && f.base_count == 3)
    for i, index in &f.indices {
        assert(index == u16(i))
    }
    front_faces(*f, {}, &p, &ix, camera, identity(), 512, 512, {1, 1, 1, 1, 1, 1})?
    assert(visible_faces(&f) == 2 && f.base_count == 0)
    front_faces(*f, {}, &p, &ix, camera, identity(), 512, 512, {0, 0, 0, 0, 0, 0})?
    assert(visible_faces(&f) == 2 && f.base_count == 0)
    switch front_faces(*f, {}, &p, &ix, camera, identity(), 512, 512, {1}) {
    case ok:
        assert(false)
    case fail:
    }
    assert(visible_faces(&f) == 0 && f.base_count == 0)
    return ok
}

@test fun overlay_has_two_depth_resolves_on_one_upload() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32, single_layer: true)?
    defer close(*r)
    r.active = true
    r.offscreen = true
    r.camera = camera_look({0, 0, 4}, {})
    p: list[Vertex] = {
        {
            pos: {-0.5, -0.5, 0}, normal: {0, 0, 1}
        }, {pos: {0.5, -0.5, 0}, normal: {0, 0, 1}},
        {
            pos: {0, 0.5, 0}, normal: {0, 0, 1}
        }, {pos: {0, 0.5, 0.2}, normal: {0, 0, 1}}
    }
    ix: list[u32] = {0, 1, 3, 0, 1, 2}
    m := dynamic_mesh(*r, &p, &ix)?
    before := r.meshes[m]
    f: Front
    front_faces(*f, m, &p, &ix, r.camera, identity(), 512, 512, {0, 0, 0, 1})?
    begin(*r, 512, 512)
    shadows(*r, false)
    draw(*r, m, identity(), {1, 1, 1, 0.8}, single_layer: true, cast_shadow: false)?
    view_size := viewport.View{512, 512, 512, 512, 1}
    prepare(*r, view_size)?
    ready := gfx.begin_frame(gpu)?
    assert(ready)
    defer gfx.cancel_frame(gpu)
    record_front(*r, view_size, &f, {})?
    assert(r.meshes[m].front_base == 0 && r.meshes[m].indices == before.indices)
    assert(gfx.stats(gpu).triangles == 4 && r.stats.drawn == 4)
    return ok
}
