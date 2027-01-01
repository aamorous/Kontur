package model

@test fun sparse_panels_keep_matching_main_shells_without_bridging_the_gap() -> void or string {
    g: Geometry
    for i in 0..3 {
        x := f32(i * 8)
        radius := i == 1 ? f32(0.09) : f32(1)
        for p in &{
            vec3{x, 0, 0}, vec3{x + radius, 0, 0}, vec3{x, radius, 0}
        } {
            g.indices.push(u32(g.vertices.len))
            g.vertices.push({pos: p, normal: {0, 0, 1}})
        }
    }
    gone := reduce_carving(&g, 3, separate: true)?
    assert(gone.indices.len == 0)
    pair := reduce_carving(&g, 3, keep_largest: true)?
    assert(pair.indices.len == 6)
    for i in 0..2 {
        for j in 0..3 {
            x := pair.vertices[int(pair.indices[3 * i + j])].pos.x
            assert(x >= f32(16 * i) && x <= f32(16 * i + 1))
        }
    }
    return ok
}

@test fun carving_preserves_both_windings_and_disconnected_surfaces() -> void or string {
    g: Geometry
    for layer in 0..2 {
        for face in 0..2 {
            side := face == 0 ? f32(1) : f32(-1)
            a := u32(g.vertices.len)
            for i in 0..3 {
                g.vertices.push({pos: {i == 1 ? 4 : 0, i == 2 ? 4 : 0, f32(layer) / 32}, normal: {0, 0, side}, uv: {f32(layer), f32(face)}, occlusion: 0.25})
            }
            g.indices.push(a)
            g.indices.push(a + (face == 0 ? 1 : 2))
            g.indices.push(a + (face == 0 ? 2 : 1))
            // A face occurring twice with the same winding must not waste
            // a triangle. A reverse side with another swatch is intentional.
            g.indices.push(g.indices[int(a) * 2 + 1])
            g.indices.push(g.indices[int(a) * 2 + 2])
            g.indices.push(a)
        }
    }
    together := reduce_carving(&g, 3)?
    assert(together.indices.len == 6)
    meshes := carving_scales(&g, {3, 4, 8}, separate: true)?
    assert(meshes.len == 3)
    for m in &meshes {
        assert(m.indices.len == 12 && m.vertices.len == 12)
        for v in &m.vertices {
            assert(v.uv.x == v.pos.z * 32 && v.occlusion == 0.25)
            assert(v.normal.z == (v.uv.y == 0 ? 1 : -1))
        }
    }
    return ok
}

@test fun carving_rejects_broken_indices_and_invalid_scales() {
    g := Geometry{vertices: {{pos: {0, 0, 0}}, {pos: {1, 0, 0}}, {pos: {1, 1, 0}}}, indices: {0, 1, 3}}
    for i in 0..2 {
        switch result in reduce_carving(&g, 8, separate: i == 0) {
        case ok:
            assert(false)
        case fail:
            assert(result != "")
        }
    }
    g.indices[2] = 2
    switch result in carving_scales(&g, {4, 0}, separate: true) {
    case ok:
        assert(false)
    case fail:
        assert(result != "")
    }
}

@test fun shared_carving_analysis_preserves_order_colour_and_vertex_weights() -> void or string {
    // Two disjoint creased strips, with duplicate positions along every
    // colour seam. Vertices share cells at some scales and split at others.
    g: Geometry
    for layer in 0..2 {
        for i in 0..39 {
            x := f32(i) * 0.071
            z := f32(layer) * 1.25
            a := u32(g.vertices.len)
            for p in &{
                vec3{x, 0, z}, vec3{x + 0.071, 0, z}, vec3{x, 0.1 + f32(i % 4) * 0.09, z + 0.017}
            } {
                g.vertices.push({pos: p, normal: {0, 0, 1}, uv: {f32(i), f32(layer)}, occlusion: 0.78})
            }
            for j in &{
                a, a + 1, a + 2
            } {
                g.indices.push(j)
            }
        }
    }
    steps := {12, 4, 3, 2, 12, 1024, 1}
    for split in &{
        false, true
    } {
        batch := carving_scales(&g, &steps, split)?
        assert(batch.len == steps.len && batch[5].indices.len > 0)
        for i, n in &steps {
            single := reduce_carving(&g, n, split)?
            assert(batch[i].indices == single.indices && batch[i].vertices == single.vertices)
        }
        assert(batch[0].vertices == batch[4].vertices)
    }
    return ok
}

@test fun collapsed_sources_still_check_indices_and_yield_one_result_per_scale() -> void or string {
    g := Geometry{vertices: {{}, {}, {}}, indices: {0, 1, 2}}
    for split in &{
        false, true
    } {
        batch := carving_scales(&g, {2, 4}, split)?
        assert(batch.len == 2 && batch[0].indices.len == 0 && batch[1].vertices.len == 0)
        g.indices[2] = 3
        switch carving_scales(&g, {2, 4}, split) {
        case ok:
            assert(false)
        case fail:
        }
        g.indices[2] = 2
    }
    return ok
}

@test fun moving_parts_share_seams_and_keep_their_own_bounds() -> void or string {
    g: Geometry
    for p in &vec3[9] {
        {
            0, 0, 0
        }, {1, 0, 0}, {1, 1, 0}, {0, 0, 0}, {1, 1, 0}, {0, 1, 0}, {0, 0, 0.01}, {1, 0, 0.01}, {1, 1, 0.01}
    } {
        g.indices.push(u32(g.vertices.len))
        g.vertices.push({pos: p, uv: {f32(g.indices.len), 0}})
    }
    islands := mesh_islands(&g)?
    assert(islands.piece.len == 9 && islands.bounds.len == 2)
    for i, k in &islands.piece {
        assert(k == (i < 6 ? 0 : 1))
    }
    assert(islands.bounds[0].lo == vec3{} && islands.bounds[0].hi == vec3{1, 1, 0})
    assert(islands.bounds[0].area == 1 && islands.bounds[1].area == 0.5)
    return ok
}
