package model

import "engine:internal/gfx"

@test fun ordered_detail_ranges_mirror_their_own_indices_and_outlive_the_source() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    v: list[Vertex] = {{pos: {-4, 0, 0}}, {pos: {1, 0, 0}}, {pos: {2, 1, 0}}, {pos: {2, 0, 0}}, {pos: {1, 1, 0}}}
    for p in *v {
        p.normal = {0, 0, 1}
    }
    full: list[u32] = {0, 1, 2, 1, 3, 4, 3, 2, 4, 2, 3, 1}
    b: MeshBuilder
    switch append_prefix(*b, &v, &full, 2, 3) {
    case ok:
        return fail "reversed level boundaries"
    case fail:
    }
    switch append_index_lods(*b, &v, &full, {0, 2, 1}, {0, 1}) {
    case ok:
        return fail "incomplete triangle"
    case fail:
    }
    assert(b.roots.len == 0 && b.indices.len == 0)
    append_prefix(*b, &v, &full, 3, 1)?
    append_range(*b, 0, 1, 3, 2, 1)?
    append_reversed(*b, 1)?
    append_index_lods(*b, &v, &full, {3, 2, 4, 0, 3, 1}, {4, 3, 1})?
    append_reversed(*b, 3)?
    assert(b.roots.len == 5 && b.vertices.len == v.len * 2)
    prefix := b.pieces[b.roots[2]]
    assert(prefix.lo.x == 1 && prefix.hi.x == 2)
    assert(b.pieces[b.lods[2][1]].index_offset == prefix.index_offset)
    mirrored := b.pieces[b.lods[4][1]]
    at := int(mirrored.index_offset)
    assert(mirrored.count == 3 && at > int(b.pieces[b.roots[4]].index_offset))
    assert(b.indices[at] == 4 && b.indices[at + 2] == 1 && b.indices[at + 4] == 3)
    ids := upload(*r, &b)?
    allocation := r.meshes[ids[0]].allocation
    release_mesh(*r, ids[0])?
    for j in 1..ids.len {
        root := ids[j]
        mid := silhouette(&r, root, middle: true)
        far := silhouette(&r, root)
        assert(mid != root && mid != far && r.meshes[far].count == 3 && r.meshes[mid].count == 6)
        assert(r.meshes[root].allocation == allocation && r.meshes[far].allocation == allocation)
        release_mesh(*r, root)?
        assert(!r.meshes.has(mid) && !r.meshes.has(far))
    }
    assert(!r.allocations.has(allocation))
    return ok
}

@test fun close_detail_retains_visible_geometry_but_still_reduces_its_shadow() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 64, single_layer: true)?
    defer close(*r)
    r.active, r.shadow_strength = true, 1
    r.camera = camera_iso({}, 28, 42, 39, 145)
    r.shadow_size = 512
    verts: list[Vertex] = {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}
    full := mesh(*r, &verts, {0, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0})?
    low := mesh(*r, &verts, {0, 1, 2})?
    assert(proxy(*r, full, low))
    shadows(*r, true)
    begin(*r, 540, 960)
    draw(*r, full, identity(), keep_detail: true)?
    draw(*r, full, identity())?
    frame_budget(*r, 1, 1)
    assert(draw_work(&r, 0).colour == 4 && draw_work(&r, 1).colour == 1)
    assert(draw_work(&r, 0).shadow == 1 && draw_work(&r, 1).shadow == 1)
    assert(draw_work(&r, -1).original == 0 && draw_work(&r, 2).original == 0)
    return ok
}

@test fun skinned_levels_share_the_pose_buffer_without_welding_different_limbs() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    g: Geometry
    bones: list[int]
    for i in 0..150 {
        w := i < 5 ? f32(0.43) : i < 12 ? f32(0.162) : i < 47 ? f32(0.081) : f32(0.006)
        for p in &vec3[3] {
            {
                0, 0, 0
            }, {w, 0, 0}, {0, w, 0}
        } {
            g.indices.push(u32(g.vertices.len))
            g.vertices.push({pos: p, normal: {0, 0, 1}})
            bones.push(i % 2)
        }
    }
    small := skin_order(g.vertices, g.indices, 0.1, &bones)
    assert(small.len == 47 * 3)
    for i, index in &small {
        assert(bones[index] == (i / 3) % 2)
    }
    source, indices := skin_lod(g.vertices, g.indices, 0.1, &bones)?
    // Each limb keeps the origin and two vertices at each surviving scale.
    assert(source.len == 14 && indices.len == small.len)
    for i, index in &indices {
        assert(source[index] == small[i])
    }
    root := skinned_mesh(*r, g.vertices, g.indices, 0.1, &bones, shadow_step: 0.36)?
    cast := silhouette(&r, root, shadow_only: true)
    mid, far := silhouette(&r, root, true), silhouette(&r, root)
    assert(r.meshes[root].count == 450 && r.meshes[mid].count == 141 && r.meshes[far].count == 36)
    assert(r.meshes[mid].vertices == r.meshes[root].vertices && r.meshes[far].indices == r.meshes[root].indices)
    assert(r.meshes[cast].count == 15 && r.meshes[cast].vertices == r.meshes[root].vertices)
    assert(r.meshes[far].fallback == (Mesh{}))
    g.vertices[0].pos.x = 0.121
    update_vertices(*r, root, 0, g.vertices)?
    peer := submesh(*r, root, 1, 5)?
    g.vertices[0].pos.x = 2
    update_vertices(*r, peer, 0, g.vertices, pose_bounds: true)?
    assert(r.meshes[cast].hi.x == 2 && r.meshes[root].hi.x == 2)
    g.vertices[0].pos.x = 0.172
    update_vertices(*r, root, 0, g.vertices)?
    assert(r.meshes[peer].hi.x == 2)
    update_vertices(*r, mid, 0, {g.vertices[0]}, pose_bounds: true)?
    assert(r.meshes[cast].hi.x == 2)
    update_vertices(*r, root, 0, g.vertices, pose_bounds: true)?
    assert(r.meshes[peer].hi.x == 0.43 && r.meshes[mid].hi.x == 0.43 && r.meshes[far].hi.x == 0.43)
    release_mesh(*r, root)?
    assert(!r.meshes.has(mid) && !r.meshes.has(far) && !r.meshes.has(cast) && r.meshes.has(peer))
    assert(r.meshes[peer].next_dynamic == peer)
    g.vertices[0].pos.x = 9
    update_vertices(*r, peer, 0, g.vertices, pose_bounds: true)?
    assert(r.meshes[peer].hi.x == 9)
    release_mesh(*r, peer)?
    return ok
}
