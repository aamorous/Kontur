package model

import "std:iter"
import "engine:internal/gfx"

file fun reject_mesh_file(r: *Renderer, raw: &string, limit: int) {
    switch load_meshlets(*r, raw, max_bytes: limit) {
    case ok:
        assert(false)
    case fail:
    }
}

@test fun baked_tree_matches_upload_and_first_use_preserves_seams() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32)?
    defer close(*r)
    g := meshlet_islands()
    g.vertices[0].uv = {0.125, 0.5}
    g.vertices.push({pos: g.vertices[0].pos, normal: {0, 0, -1}, uv: {0.875, 0.5}})
    g.vertices.push({pos: {1221, 2, 0}, normal: {1, 0, 0}})
    g.indices[0] = 99
    data := bake_meshlets(g.vertices, g.indices, 16)?
    payload := read_mesh_asset(&data, data.len)?
    assert(payload.vertices.len == 101 && payload.vertices[100].pos.x == 1221)
    assert(payload.indices[0] == 0 && payload.indices[6] == 3)
    assert(f32(payload.vertices[0].uv[0]) == 0.875 && f32(payload.vertices[3].uv[0]) == 0.125)
    for i, id in &g.indices {
        at := int(payload.indices[i * 2]) + 256 * int(payload.indices[i * 2 + 1])
        assert(payload.vertices[at].pos == g.vertices[int(id)].pos)
    }
    dynamic := meshlets(*r, g.vertices, g.indices, 16, gpu: false)?
    baked := load_meshlets(*r, &data, gpu: false)?
    a, b := r.meshes[dynamic], r.meshes[baked]
    assert(a.lo == b.lo && a.hi == b.hi && a.radius == b.radius && a.count == b.count)
    p := r.meshlet_plans[a.meshlets].clone()
    q := r.meshlet_plans[b.meshlets].clone()
    assert(p.depth == q.depth && q.depth == 2 && p.nodes.len == q.nodes.len)
    assert(p.boxes.len == q.boxes.len && q.boxes.len == 33)
    for j, node in &p.nodes {
        assert(node.center == q.nodes[j].center && node.extent == q.nodes[j].extent)
    }
    i := instance(identity(), {1, 1, 1, 1}, {0, 0, 1, 1})
    for n in -2..36 {
        x := f32(n - 16) * 40
        r.matrix = view_projection(camera_look({x, 0, 6}, {x, 0, 0}), 64, 64)
        f, count := meshlet_range(&r, &i, &p, g.indices.len)
        f2, count2 := meshlet_range(&r, &i, &q, g.indices.len)
        assert(f == f2 && count == count2)
    }
    release_mesh(*r, dynamic)?
    release_mesh(*r, baked)?
    return ok
}

@test fun bake_rejects_damaged_files_bad_indices_and_invalid_tree_even_with_checksum() -> void or string {
    r: Renderer
    g := meshlet_islands()
    data := bake_meshlets(g.vertices, g.indices, 16)?
    reject_mesh_file(*r, &data, data.len - 1)
    for n in & {0, 3, 4, 40, 44, data.len - 1} {
        reject_mesh_file(*r, data[..n], data.len)
    }
    asset := read_mesh_asset(&data, data.len)?
    asset.triangles = 0
    reject_mesh_file(*r, mesh_bytes(&asset), data.len)
    asset.triangles = 16
    asset.indices[0] = 255
    reject_mesh_file(*r, mesh_bytes(&asset), data.len)
    asset.indices[0] = 0
    asset.nodes[0].extent.x = -1
    reject_mesh_file(*r, mesh_bytes(&asset), data.len)
    asset.nodes.clear()
    reject_mesh_file(*r, mesh_bytes(&asset), data.len)
    g.indices[1] = 65535
    switch bake_meshlets(g.vertices, g.indices) {
    case ok:
        assert(false)
    case fail:
    }
    return ok
}

@test fun baked_u32_restart_boundary_keeps_all_vertices() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 8)?
    defer close(*r)
    v := iter.filled(65536, Vertex{normal: {0, 1, 0}})
    v[65535].pos = {1, 0, 0}
    ids: list[u32] = {65535, 0, 1}
    data := bake_meshlets(&v, &ids)?
    mesh := load_meshlets(*r, &data)?
    assert(r.meshes[mesh].index_size == 4 && r.meshes[mesh].vertex_count == 65536)
    assert(!r.meshlet_plans.has(r.meshes[mesh].meshlets))
    release_mesh(*r, mesh)?
    asset := read_mesh_asset(&data, data.len)?
    asset.indices[3] = 255
    reject_mesh_file(*r, mesh_bytes(&asset), data.len)
    return ok
}

@test fun face_optimizer_preserves_groups_winding_and_reduces_cache_misses() {
    ids: list[u32]
    for j in 0..2 {
        for t in 0..32 {
            base := u32(j * 32 + t % 8 * 4)
            ids.push(base)
            ids.push(base + 1)
            ids.push(base + 2 + u32(t / 8 % 2))
        }
    }
    out := ordered_faces(&ids, 64, 96)
    mark := iter.filled(64, 0)
    order: int[64]
    assert(out.len == ids.len)
    for j in 0..2 {
        before := face_order(*mark, &ids, j * 96, 32, false, *order)
        after := face_order(*mark, &out, j * 96, 32, false, *order)
        assert(after < before)
        seen: int[16]
        for f in 0..32 {
            at := j * 96 + 3 * f
            v := int(out[at])
            k := int(out[at + 2]) - v - 2
            assert(v / 32 == j && v % 4 == 0 && int(out[at + 1]) == v + 1 && k >= 0 && k <= 1)
            seen[v % 32 / 4 * 2 + k] += 1
        }
        for count in &seen {
            assert(count == 2)
        }
    }
}
