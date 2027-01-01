package model

import "engine:internal/gfx"

@test fun directional_indices_skip_only_axis_aligned_back_faces_and_keep_shadow_and_mirror_whole() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 64)?
    defer close(*r)
    b: MeshBuilder
    cube0 := primitive_data(Primitive.Cube)
    indices: list[u32]
    for _ in 0..10 {
        for at in &cube0.indices {
            indices.push(at)
        }
    }
    append_prefix(*b, cube0.vertices, &indices, 108, 96, 1, directional: true)?
    items := upload(*r, &b)?
    assert(items.len == 1)
    root := items[0]
    far := r.meshes[root].lod[1]
    original := r.meshes[far]
    assert(original.count == 288 && r.aspects.has(original.aspects))
    r.camera = camera_look({4, 0, 7}, {}, 58, 0.1, 100)
    q := Queued{mesh: root, source: root, shadow_mesh: root, visible: true, caster: true, extent: 14,
        instance: instance({scale: {2, 3, 1}}, {1, 1, 1, 1}, {0, 0, 1, 1})}
    side := seen_from(&r, q, far)
    assert(side != far && r.meshes[side].count == 192)
    r.camera.eye = {4, -7, 7}
    lower := seen_from(&r, q, far)
    assert(r.meshes[lower].count == 144)
    r.camera.eye = {4, 8, 7}
    upper := seen_from(&r, q, far)
    assert(r.meshes[upper].count == 144)
    assert(r.meshes[upper].index_offset + 48 * original.index_size == r.meshes[lower].index_offset)
    assert(r.meshes[upper].allocation == original.allocation && r.meshes[lower].allocation == original.allocation)
    r.camera.eye = {4, 0.01, 7}
    assert(seen_from(&r, q, far) == side)
    r.camera.eye = {0, -7, 0}
    assert(r.meshes[seen_from(&r, q, far)].count == 240)
    r.camera.eye = {4, 0, 7}
    r.queue.push(q)
    frame_budget(*r, 170, 97)
    assert(r.queue[0].mesh == side && r.queue[0].shadow_mesh == far)
    r.camera.eye = {0, 0, 7}
    assert(r.meshes[seen_from(&r, q, far)].count == 240)
    r.camera.eye = {0, 0, 0}
    assert(seen_from(&r, q, far) == far)
    r.camera.eye = {4, 0, 7}
    q.reflected = true
    assert(seen_from(&r, q, far) == far)
    q.reflected = false
    q.two_sided = true
    assert(seen_from(&r, q, far) == far)
    q.two_sided = false
    q.displaced = true
    assert(seen_from(&r, q, far) == far)
    q.displaced = false
    q.instance = instance({scale: {-1, 2, 1}}, {1, 1, 1, 1}, {0, 0, 1, 1})
    assert(seen_from(&r, q, far) == far)
    slice := submesh(*r, far, 0, 6)?
    assert(!r.aspects.has(r.meshes[slice].aspects))
    release_mesh(*r, root)?
    assert(!r.meshes.has(side) && !r.aspects.has(original.aspects))
    assert(!r.meshes.has(lower) && !r.meshes.has(upper))
    assert(r.allocations[original.allocation].references == 1)
    release_mesh(*r, slice)?
    assert(!r.allocations.has(original.allocation))
    assert(facing_axis({}, {0, 0, 1}, {1, 0, 0}) == 2)
    assert(facing_axis({}, {1, 0, 0}, {0, 0, 1}) == -2)
    assert(facing_axis({}, {1, 0, 0}, {0, 0.0001, 1}) == 0)
    assert(facing_axis({}, {1, 0, 0}, {2, 0, 0}) == 0)
    return ok
}
