package model

import "engine:internal/gfx"

@test fun static_groups_preserve_first_material_and_original_member_order() {
    placements: list[Placement]
    centers: list[vec3]
    for i in 0..7 {
        p: Placement = {texture: gfx.empty_texture(), color: {0, 1, 1, 1}, uv_rect: {0, 0, 1, 1}}
        if i == 1 || i == 5 {
            p.color.x = 1
        }
        if i == 2 {
            p.uv_rect.z = 0.5
        }
        if i == 6 {
            p.color.x = -0.0
        }
        placements.push(p)
        centers.push({i == 4 ? f32(-0.1) : f32(0), 0, 0})
    }
    candidates: list[int] = {3, 1, 2, 6, 4, 5, 0}
    found := groups(&placements, &candidates, &centers, 1, 4)
    assert(found.len == 4)
    assert(found[0].members.len == 3 && found[0].members[0] == 3 && found[0].members[1] == 6 && found[0].members[2] == 0)
    assert(found[1].members.len == 2 && found[1].members[0] == 1 && found[1].members[1] == 5)
    assert(found[2].members.len == 1 && found[2].members[0] == 2)
    assert(found[3].key.cell.x == -1 && found[3].members[0] == 4)
    too_many := groups(&placements, &candidates, &centers, 1, 3)
    assert(too_many.len == 0)
}

@test fun static_bake_keeps_ambient_occlusion_and_texture_coordinates() {
    v := Vertex{pos: {1, 2, 3}, normal: {0, 1, 0}, uv: {0.25, 0.5}, occlusion: 0.75}
    t := Transform{position: {2, 3, 1}, scale: {2, 4, 0.5}}
    result := baked_vertex(v, instance(t, {1, 1, 1, 1}, {0, 0, 1, 1}))
    assert(result.pos == vec3{4, 11, 2.5} && result.normal == v.normal)
    assert(result.occlusion == v.occlusion && result.uv == v.uv)
}

@test fun model_order_is_stable_across_partial_runs_and_reused_frames() {
    r := empty_renderer()
    r.capacity = 513
    for count in &int[14] {
        0, 1, 7, 8, 9, 15, 16, 17, 32, 33, 97, 513, 510, 3
    } {
        begin(*r, 128, 128)
        for i in 0..count {
            r.queue.push({texture: gfx.empty_texture(), mesh_key: i * 7 % 9, transparent: i % 3 == 1, depth: f32(i * 13 % 7) - 2})
        }
        order(*r)
        assert(r.order.len == count)
        used: bool[513]
        for at, index in &r.order {
            assert(index >= 0 && index < count && !used[index])
            used[index] = true
            if at == 0 {
                continue
            }
            before := r.order[at - 1]
            a := &r.queue[before]
            b := &r.queue[index]
            if a.transparent != b.transparent {
                assert(b.transparent)
            } else if a.transparent {
                assert(a.depth > b.depth || (a.depth == b.depth && before < index))
            } else {
                assert(a.mesh_key < b.mesh_key || (a.mesh_key == b.mesh_key && before < index))
            }
        }
    }
}

@test fun offscreen_casters_do_not_split_a_visible_run_or_change_alpha_ties() {
    r := empty_renderer()
    r.capacity = 318
    begin(*r, 270, 510)
    mirror: list[i32]
    for i in 0..318 {
        r.queue.push({texture: gfx.empty_texture(), mesh_key: 3, transparent: i >= 302, caster: true, visible: i % 2 != 0, reflected: true})
        mirror.push(i32(i))
    }
    order(*r)
    assert(r.order.len == 318)
    for i in 0..151 {
        assert(r.order[i] == 2 * i + 1)
        assert(r.order[151 + i] == 2 * i)
    }
    for i in 302..318 {
        assert(r.order[i] == i)
    }
    sort_indices(*mirror, *r.order_tmp, r.queue, true)
    for i, index in &mirror {
        assert(index == i)
    }
}
