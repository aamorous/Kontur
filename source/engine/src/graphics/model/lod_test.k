package model

// A budget applies to surviving faces only. Rejected candidates contain
// neither partial indices nor a new copy of the vertex stream.
@test fun delayed_cluster_sums_keep_normal_colour_and_order_on_the_boundary() {
    v: list[Vertex] = {
        {
            pos: {0, 0, 0}, normal: {0, 0, 1}, uv: {0.1, 0.5}, occlusion: 0.25
        },
        {
            pos: {0.03125, 0, 0}, normal: {0, 0, 1}, uv: {0.3, 0.5}, occlusion: 0.75
        },
        {
            pos: {1, 0, 0}, normal: {0, 0, 1}, uv: {0.5, 0.5}
        },
        {
            pos: {0, 1, 0}, normal: {0, 0, 1}, uv: {0.5, 0.5}
        },
        {
            pos: {1, 1, 0}, normal: {0, 0, 1}, uv: {0.9, 0.5}
        }
    }
    faces: list[u32] = {0, 1, 2, 0, 2, 3, 2, 4, 3, 1, 0, 4}
    expected: list[u32] = {0, 1, 2, 1, 3, 2}
    full := cluster(&v, &faces, {}, {1, 1, 0}, 10, 2)
    exact := cluster(&v, &faces, {}, {1, 1, 0}, 10, 2, limit: 2)
    short := cluster(&v, &faces, {}, {1, 1, 0}, 10, 2, limit: 1)
    assert(exact.vertices == full.vertices && exact.indices == expected && full.indices == expected)
    assert(exact.vertices.len == 4 && exact.vertices[0].pos.x == 0.015625)
    assert(exact.vertices[0].normal.z == 1 && exact.vertices[0].occlusion == 0.5 && exact.vertices[0].uv.x == 0.2)
    assert(short.vertices.len == 0 && short.indices.len == 0)
}

@test fun a_rejected_middle_lod_still_leaves_room_for_a_smaller_one() -> void or string {
    v: list[Vertex] = {
        {
            pos: {0, 0, 0}, normal: {0, 1, 0}
        },
        {
            pos: {1, 0, 0}, normal: {0, 1, 0}
        },
        {
            pos: {0, 0, 1}, normal: {0, 1, 0}
        },
        {
            pos: {0.05, 0, 0}, normal: {0, 1, 0}
        }
    }
    faces: list[u32]
    for i in 0..600 {
        faces.push(0)
        faces.push(2)
        faces.push(i < 360 ? 1 : 3)
    }
    batch: MeshBuilder
    append(*batch, &v, &faces)?
    assert(batch.pieces.len == 2 && batch.roots.len == 1)
    assert(batch.lods[0][0] == -1 && batch.lods[0][1] == 1)
    assert(batch.pieces[0].count == 1800 && batch.pieces[1].count == 1080)
    return ok
}
