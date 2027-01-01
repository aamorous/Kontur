package model

import "engine:internal/gfx"

@test fun a_carved_batch_links_only_smaller_owned_levels() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    g: Geometry
    for i in 0..178 {
        s := i < 2 ? f32(1) : i <= 13 ? f32(0.12) : f32(0.005)
        x := 2 + f32(i) * 0.013
        for p in & {
            vec3{x, 0, 0}, vec3{x + s, 0, 0}, vec3{x, s, 0}
        } {
            g.indices.push(u32(g.vertices.len))
            g.vertices.push({pos: p, normal: {0, 0, 1}})
        }
    }
    b: MeshBuilder
    append_carving(*b, &g, 64, 5, 1.5)?
    roots := upload(*r, &b)?
    assert(roots.len == 1)
    source := r.meshes[roots[0]]
    assert(source.fallback == source.lod[0] && source.importance == 1.5)
    assert(r.meshes[source.lod[0]].fallback == source.lod[1])
    assert(r.meshes[source.lod[1]].count == 6)
    release_mesh(*r, roots[0])?
    assert(!r.meshes.has(source.lod[0]) && !r.meshes.has(source.lod[1]))
    return ok
}

@test fun object_budget_groups_parts_without_touching_neighbours_or_casts() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 1024
    shadows(*r, true)
    verts: list[Vertex] = {{pos: {-2, 0, -2}, normal: {0, 1, 0}}, {pos: {0, 0, 2}, normal: {0, 1, 0}}, {pos: {2, 0, -2}, normal: {0, 1, 0}}}
    full := mesh(*r, &verts, {0, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0})?
    mid := mesh(*r, &verts, {0, 1, 2, 2, 1, 0})?
    low := mesh(*r, &verts, {0, 2, 1})?
    assert(proxy(*r, full, mid) && proxy(*r, mid, low))
    begin(*r, 960, 540)
    draw(*r, full, identity())?
    start := queue_mark(&r)
    draw(*r, full, identity(), keep_detail: true)?
    draw(*r, full, identity())?
    object_budget(*r, -1, 1)
    object_budget(*r, start, 0)
    object_budget(*r, queue_mark(&r), 1)
    assert(mesh_work(&r, full).triangles == 12)
    object_budget(*r, start, 6)
    assert(r.queue[0].mesh == full && r.queue[1].mesh == full && r.queue[2].mesh == mid)
    object_budget(*r, start, 1)
    assert(r.queue[1].mesh == full && r.queue[2].mesh == low)
    object_budget(*r, start, 3, include_locked: true)
    assert(r.queue[1].mesh == mid && r.queue[1].keep_detail)
    assert(r.queue[1].mesh_key == r.meshes[mid].key && r.queue[0].mesh == full)
    assert(mesh_work(&r, full).shadows == 12)
    frame_budget(*r, 2, 1)
    assert(r.queue[1].mesh == mid && mesh_work(&r, full).copies == 3)
    begin(*r, 960, 540)
    draw(*r, full, identity())?
    draw(*r, full, identity())?
    lods(*r, false)
    object_budget(*r, 0, 1)
    assert(mesh_work(&r, full).triangles == 8)
    lods(*r, true)
    object_budget(*r, 0, 1)
    assert(mesh_work(&r, full).triangles == 2)
    return ok
}

@test fun frame_budget_preserves_instances_and_uses_independent_proxies() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 1024
    shadows(*r, true)
    verts: list[Vertex] = {{pos: {-2, 0, -2}, normal: {0, 1, 0}}, {pos: {0, 0, 2}, normal: {0, 1, 0}}, {pos: {2, 0, -2}, normal: {0, 1, 0}}}
    fine := mesh(*r, &verts, {0, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0})?
    medium := mesh(*r, &verts, {0, 1, 2, 2, 1, 0})?
    coarse := mesh(*r, &verts, {0, 2, 1})?
    assert(proxy(*r, fine, medium))
    assert(proxy(*r, medium, coarse))
    assert(!proxy(*r, coarse, fine) && !proxy(*r, fine, fine))
    begin(*r, 960, 540)
    small := identity()
    small.scale = {0.25, 0.25, 0.25}
    draw(*r, fine, identity())?
    draw(*r, fine, small)?
    budget(*r, 5, 2)
    assert(r.queue[0].mesh == fine && r.queue[1].mesh == coarse)
    assert(r.queue[0].shadow_mesh == coarse && r.queue[1].shadow_mesh == coarse)
    assert(r.queue[1].mesh_key == r.meshes[coarse].key)
    work := mesh_work(&r, fine)
    assert(work.copies == 2 && work.triangles == 5 && work.casters == 2 && work.shadows == 2)
    budget(*r, 1, 0)
    assert(mesh_work(&r, fine).triangles == 2 && r.stats.lods == 2)
    begin(*r, 960, 540)
    draw(*r, fine, identity())?
    draw(*r, fine, small)?
    budget(*r, 5, 1, shared: true)
    shared := mesh_work(&r, fine)
    assert(shared.casters == 2 && shared.copies == 2 && shared.shadows == 2 && shared.triangles <= 4)
    begin(*r, 960, 540)
    draw(*r, fine, identity())?
    draw(*r, fine, small)?
    budget(*r, 5, 1)
    assert(mesh_work(&r, fine).triangles == 5)
    budget(*r, 0, 1, shared: true)
    assert(mesh_work(&r, fine).triangles == 5)
    // Only the highlighted copy gets the preference. Its shadow can
    // still be simplified first, and a tighter cap reduces both copies.
    begin(*r, 960, 540)
    draw(*r, fine, identity())?
    draw(*r, fine, small, detail_weight: 32)?
    budget(*r, 5, 5)
    assert(r.queue[0].mesh == coarse && r.queue[1].mesh == fine)
    assert(r.queue[0].shadow_mesh == fine && r.queue[1].shadow_mesh == coarse)
    budget(*r, 2, 2)
    assert(mesh_work(&r, fine).triangles == 2 && mesh_work(&r, fine).shadows == 2)
    lods(*r, false)
    begin(*r, 960, 540)
    draw(*r, fine, small)?
    budget(*r, 1, 1)
    assert(r.queue[0].mesh == fine && r.queue[0].shadow_mesh == fine)
    lods(*r, true)
    release_mesh(*r, medium)?
    begin(*r, 960, 540)
    draw(*r, fine, small)?
    budget(*r, 1, 1)
    assert(r.queue[0].mesh == fine)
    reset_queue(*r)
    release_mesh(*r, coarse)?
    release_mesh(*r, fine)?
    return ok
}

@test fun a_single_frame_target_returns_unused_shadow_space_and_charges_the_depth_replay() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 64, single_layer: true)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 512
    verts: list[Vertex] = {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}
    fine := mesh(*r, &verts, {0, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0})?
    small := mesh(*r, &verts, {0, 1, 2, 2, 1, 0})?
    assert(proxy(*r, fine, small))
    for sun in & {
        false, true
    } {
        shadows(*r, sun)
        begin(*r, 540, 960)
        draw(*r, fine, identity())?
        draw(*r, fine, identity(), cast_shadow: false)?
        frame_budget(*r, 8, 3)
        tally := mesh_work(&r, fine)
        assert(tally.copies == 2 && tally.casters == (sun ? 1 : 0))
        assert(tally.shadows == (sun ? 2 : 0) && tally.triangles + tally.shadows == 8)
        // Even an impossible target never drops the last silhouette.
        frame_budget(*r, 1, 1)
        left := mesh_work(&r, fine)
        assert(left.copies == 2 && left.triangles == 4 && left.casters == tally.casters)
    }
    for shell in & {
        false, true
    } {
        begin(*r, 540, 960)
        if shell {
            draw(*r, fine, identity(), {1, 1, 1, 0.7}, single_layer: true, cast_shadow: false)?
        } else {
            draw(*r, fine, identity(), aperture: Aperture.Veil, dissolve: 0.49, cast_shadow: false)?
        }
        _, single, _ := queue_cost(&r)
        _, full, _ := queue_cost(&r, depth: true)
        assert(single == 4 && full == 8)
        frame_budget(*r, 6, 2)
        _, after, _ := queue_cost(&r, depth: true)
        assert(after == 4 && mesh_work(&r, fine).copies == 1)
    }
    // Same surface in both views and one mirror-only neighbour.
    begin(*r, 540, 960)
    draw(*r, fine, identity(), cast_shadow: false)?
    draw(*r, fine, identity(), cast_shadow: false)?
    r.queue[0].reflected = true
    r.queue[1].reflected = true
    r.queue[1].visible = false
    frame_budget(*r, 6, 1)
    assert(r.queue[0].mesh == fine && r.queue[1].mesh == fine)
    frame_budget(*r, 6, 1, mirror: true)
    assert(r.queue[0].mesh == small && r.queue[1].mesh == small)
    assert(r.queue[0].visible && !r.queue[1].visible)
    reset_queue(*r)
    release_mesh(*r, small)?
    release_mesh(*r, fine)?
    return ok
}

@test fun crowded_sun_map_keeps_the_foreground_and_all_colour_copies() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 512
    shadows(*r, true)
    verts: list[Vertex] = {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}
    m := mesh(*r, &verts, {0, 1, 2, 2, 1, 0})?
    for i in 0..5 {
        draw(*r, m, identity(), keep_detail: i == 0)?
        r.queue[i].extent = f32(2 + 6 * i)
    }
    frame_budget(*r, 14, 4)
    assert(mesh_work(&r, m).casters == 5)
    frame_budget(*r, 14, 4, secondary_shadows: true)
    t := mesh_work(&r, m)
    assert(t.copies == 5 && t.triangles == 10 && t.casters == 2 && t.shadows == 4)
    assert(r.queue[0].caster && r.queue[4].caster && !r.queue[1].caster)
    frame_budget(*r, 3, 1, secondary_shadows: true)
    assert(mesh_work(&r, m).copies == 5 && r.queue[0].caster)
    reset_queue(*r)
    release_mesh(*r, m)?
    return ok
}

@test fun a_peak_uses_smaller_casters_before_removing_shadows() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 512
    shadows(*r, true)
    verts: list[Vertex] = {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}
    m := mesh(*r, &verts, {0, 1, 2, 2, 1, 0})?
    sun := mesh(*r, &verts, {0, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0})?
    assert(proxy(*r, sun, m))
    for i in 0..5 {
        draw(*r, m, identity(), shadow_mesh: sun, keep_detail: i == 0)?
    }
    frame_budget(*r, 20, 20, secondary_shadows: true, peak: 21)
    t := mesh_work(&r, m)
    assert(t.copies == 5 && t.triangles == 10 && t.casters == 5 && t.shadows == 10)
    for q in &r.queue {
        assert(q.mesh == m && q.shadow_mesh == m)
    }
    frame_budget(*r, 11, 10, secondary_shadows: true, peak: 12)
    left := mesh_work(&r, m)
    assert(left.copies == 5 && left.triangles == 10 && left.casters == 1 && left.shadows == 2)
    assert(r.queue[0].caster)
    reset_queue(*r)
    // A contact-critical shadow can be retained without locking colour.
    // Both views use the cheaper proxy, and only the second still casts.
    for i in 0..2 {
        draw(*r, sun, identity(), keep_shadow: i == 1)?
    }
    frame_budget(*r, 6, 2, secondary_shadows: true, peak: 6)
    pinned := mesh_work(&r, sun)
    assert(pinned.triangles == 4 && pinned.shadows == 2)
    assert(!r.queue[0].caster && r.queue[1].caster && !r.queue[1].keep_detail)
    reset_queue(*r)
    release_mesh(*r, sun)?
    release_mesh(*r, m)?
    return ok
}

// Seven different ranges share the same two GPU buffers. A pipeline
// change separates the two groups of three. The first range is instanced.
@test fun indexed_ranges_preserve_instances_and_pipeline_boundaries() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32)?
    defer close(*r)
    r.active, r.offscreen = true, true
    r.camera = camera_look({0, 0, 4}, {})
    p: list[Vertex] = {{pos: {-0.25, -0.25, 0}, normal: {0, 0, 1}}, {pos: {0.25, -0.25, 0}, normal: {0, 0, 1}}, {pos: {0, 0.25, 0}, normal: {0, 0, 1}}}
    atlas: MeshBuilder
    for _ in 0..7 {
        append(*atlas, &p, {0, 1, 2}, lods: false)?
    }
    items := upload(*r, &atlas)?
    begin(*r, 128, 128)
    shadows(*r, false)
    draw(*r, items[0], position: {0, 0.6, 0})?
    for i, m in &items {
        draw(*r, m, position: {0.39 * f32(i - 3), 0, 0}, two_sided: i == 3)?
    }
    prepare(*r, {128, 128, 128, 128, 1})?
    assert(gfx.begin_frame(gpu)?)
    record(*r, {128, 128, 128, 128, 1})?
    gfx.submit(gpu)?
    stats := gfx.stats(gpu)
    assert(stats.triangles == 8)
    assert(stats.draw_calls == 3 || stats.draw_calls == 7)
    return ok
}
