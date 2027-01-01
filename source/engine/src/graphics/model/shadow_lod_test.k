package model

import "engine:internal/gfx"

@test fun shadow_pixels_choose_an_existing_lod_without_changing_the_visible_mesh() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 64
    shadows(*r, true)
    verts: list[Vertex] = {{pos: {-2, 0, -2}, normal: {0, 1, 0}}, {pos: {0, 0, 2}, normal: {0, 1, 0}}, {pos: {2, 0, -2}, normal: {0, 1, 0}}}
    large := mesh(*r, &verts, {0, 1, 2, 2, 1, 0})?
    small := mesh(*r, &verts, {0, 2, 1})?
    // A missing first LOD is valid when clustering saved too few faces.
    r.meshes[large].lod[1] = small
    begin(*r, 960, 540)
    assert(shadow_pixels(&r, 6) < 18 && projected_size(&r, 6, 0) > 48)
    draw(*r, large, identity())?
    r.shadow_lods = true
    draw(*r, large, identity())?
    draw(*r, large, identity(), shadow_mesh: large)?
    lods(*r, false)
    draw(*r, large, identity())?
    assert(r.queue.len == 4)
    for i in 0..4 {
        assert(r.queue[i].visible && r.queue[i].mesh == large && r.queue[i].instance == r.queue[0].instance)
        assert(r.queue[i].caster && r.queue[i].shadow_mesh == (i == 1 ? small : large))
    }
    end, colour, shade := queue_cost(&r)
    assert(end == 4 && colour == 8 && shade == 7)
    lods(*r, true)
    r.shadow_size = 2048
    begin(*r, 960, 540)
    draw(*r, large, identity())?
    assert(r.queue[0].shadow_mesh == large && shadow_pixels(&r, 6) > 48)
    // A finer light map cannot upgrade the eye's coarser choice.
    begin(*r, 960, 540, 50)
    draw(*r, large, identity())?
    assert(r.queue[0].mesh == small && r.queue[0].shadow_mesh == small)
    shadows(*r, false)
    assert(shadow_pixels(&r, 6) == 0)
    return ok
}

@test fun authored_skin_levels_share_the_pose_and_release_together() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    verts: list[Vertex] = {{pos: {-1, 0, 0}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, 0}, normal: {0, 1, 0}}, {pos: {0, 1, 0}, normal: {0, 1, 0}}}
    full: list[u32] = {0, 1, 2, 0, 3, 1, 2, 1, 3, 2, 3, 0}
    mid: list[u32] = {0, 1, 2, 0, 3, 1, 2, 1, 3}
    low: list[u32] = {0, 1, 2, 0, 3, 1}
    root := skinned_index_lods(*r, &verts, &full, &mid, &low, {0, 1, 2})?
    a := silhouette(&r, root, middle: true)
    b := silhouette(&r, root)
    c := silhouette(&r, root, shadow_only: true)
    assert(r.meshes[root].fallback == a && r.meshes[a].fallback == b && r.meshes[b].fallback == (Mesh{}))
    verts[0].pos.x = -3
    update_vertices(*r, root, 0, &verts, pose_bounds: true)?
    ranges: Mesh[4] = {
        root, a, b, c
    }
    for i, m in &ranges {
        assert(r.meshes[m].allocation == r.meshes[root].allocation)
        assert(r.meshes[m].count == u32(12 - i * 3))
        assert(r.meshes[m].lo.x == -3)
    }
    release_mesh(*r, root)?
    assert(!r.meshes.has(a) && !r.meshes.has(b) && !r.meshes.has(c))
    switch skinned_index_lods(*r, &verts, &full, &mid, &low, {0, 1, 4}) {
    case ok:
        assert(false)
    case fail:
    }
    switch skinned_index_lods(*r, &verts, &full, &low, &mid) {
    case ok:
        assert(false)
    case fail:
    }
    return ok
}
