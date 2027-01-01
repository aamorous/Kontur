package model

import "std:math"
import "engine:internal/gfx"

@test fun reflected_pair_keeps_winding_uv_and_contact_shade() {
    g: Geometry
    n := vec3{-0.8, 0, 0.6}
    g.vertices.push({pos: {1, 2, 3}, normal: n, uv: {0.25, 0.75}, occlusion: 0.436})
    g.vertices.push({pos: {4, 2, 7}, normal: n})
    g.vertices.push({pos: {1, 3, 3}, normal: n})
    for i in 0..3 {
        g.indices.push(u32(i))
    }
    flip_x(*g)
    assert(g.vertices[0].pos == vec3{-1, 2, 3})
    assert(g.vertices[0].uv == vec2{0.25, 0.75} && g.vertices[0].occlusion == f32(0.436))
    a := g.vertices[int(g.indices[0])].pos
    b := g.vertices[int(g.indices[1])].pos
    c := g.vertices[int(g.indices[2])].pos
    assert(math.dot(math.cross(b - a, c - a), g.vertices[0].normal) > 4.999)
    flip_x(*g)
    for i, v in &g.vertices {
        assert(v.normal == n && g.indices[i] == u32(i))
    }
}

@test fun matrix_basis_matches_direct_joint_transform() {
    a, b, c := rotation_rows({26, -71, 34})
    q := math.transpose(mat3{a, b, c})
    j := Joint{origin: {-1, 0.25, 2}, size: 1.8, basis: rotation_basis(q)}
    p := vec3{0.37, 0.48, -0.14}
    assert(math.length(joint_point(j, p) - (j.origin + (q * p) * j.size)) < 0.00001)
    assert(j.basis == root_joint({}, {26, -71, 34}).basis)
}

@test fun animated_pivots_follow_scaled_parent() {
    shoulder := vec3{0.3, 1.4, -0.03}
    elbow := vec3{0.4, 1.1, -0.24}
    tip := vec3{0.51, 1.14, -0.43}
    for angle in &f32[6] {
        0, 34.9, 90, -90, 180, 365
    } {
        root := root_joint({2, 4, -12}, {1, angle, 0}, 1.63)
        arm := joint(root, shoulder, {31, -12, 19})
        hand := joint(arm, elbow, {-20, 49, 0})
        assert(math.length(joint_point(root, shoulder) - joint_point(arm, shoulder)) < 0.00001)
        assert(math.length(joint_point(arm, elbow) - joint_point(hand, elbow)) < 0.00001)
        wrist := joint_point(hand, tip)
        assert(math.abs(math.length(wrist - joint_point(arm, elbow)) - math.length(tip - elbow) * root.size) < 0.00001)
        t := Transform{position: hand.origin, scale: {1.63, 1.63, 1.63}}
        packed := instance(t, {1, 1, 1, 1}, {}, hand.basis)
        assert(math.length(transformed(tip, packed) - wrist) < 0.00001)
    }
}

@test fun discrete_materials_survive_lod() {
    v: list[Vertex]
    for side in &f32[2] {
        0.25, 0.75
    } {
        for pos in &vec3[3] {
            {
                0, 0, 0
            }, {0, 1, 0}, {1, 0, 0}
        } {
            v.push({pos: pos, normal: {0, 0, 1}, uv: {side, 0.5}, occlusion: side})
        }
    }
    first := cluster(&v, {0, 1, 2, 3, 4, 5}, {}, {1, 1, 1}, 16, 2, true)
    smooth := cluster(&v, {0, 1, 2, 3, 4, 5}, {}, {1, 1, 1}, 16)
    assert(first.vertices.len == 6 && smooth.vertices.len == 3)
    for i, vertex in &first.vertices {
        assert(vertex.uv == v[i].uv && vertex.occlusion == v[i].occlusion)
    }
    for vertex in &smooth.vertices {
        assert(vertex.occlusion == 0.5)
    }
}

@test fun ink_is_independent_of_shadow_only_dissolve() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu)?
    defer close(*r)
    r.active = true
    r.camera = camera_iso({})
    m := mesh(*r, {{pos: {-1, 0, -1}, normal: {0, 1, 0}}, {pos: {0, 0, 1}, normal: {0, 1, 0}}, {pos: {1, 0, -1}, normal: {0, 1, 0}}}, {0, 1, 2})?
    begin(*r, 640, 360)
    draw(*r, m, identity(), paint: Paint.Face)?
    assert(r.queue[0].instance.n0.w == 1)
    r.ink = {1, 0.5}
    for ink in &Paint {
        start := r.queue.len
        draw(*r, m, identity(), paint: ink)?
        draw(*r, m, identity(), paint: ink, dissolve: 0.625)?
        draw(*r, m, identity(), paint: ink, dissolve: 1, cast_shadow: false)?
        draw(*r, m, identity(), paint: ink, blend_texture_alpha: true)?
        assert(r.queue.len == start + 3)
        expected := 1 + 2 * f32(int(ink))
        assert(r.queue[start].visible && r.queue[start].instance.n0.w == expected)
        assert(r.queue[start + 1].visible && r.queue[start + 1].instance.n0.w == expected + 0.625)
        assert(r.queue[start + 2].transparent && r.queue[start + 2].instance.n0.w == 0)
    }
    return ok
}

@test fun joint_shadow_reuses_the_smallest_existing_lod_with_identical_pose() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, compact: true)?
    defer close(*r)
    r.camera = camera_iso({}, 9, 42, 39, 145)
    r.active, r.shadow_strength = true, 1
    shadows(*r, true)
    vertices: list[Vertex]
    indices: list[u32]
    for y in 0..33 {
        for x in 0..33 {
            p := vec3{f32(x - 16) / 8, 0, f32(y - 16) / 8}
            vertices.push({pos: p, normal: {0, 1, 0}})
            if x > 0 && y > 0 {
                at := u32(y * 33 + x)
                for id in &u32[6] {
                    at - 34, at, at - 33, at - 34, at - 1, at
                } {
                    indices.push(id)
                }
            }
        }
    }
    part := Section{mesh: mesh(*r, &vertices, &indices)?}
    lod := r.meshes[part.mesh].lod[1]
    assert(lod != Mesh{} && r.meshes[lod].count < r.meshes[part.mesh].count)
    begin(*r, 960, 540)
    joint := root_joint({0.4, 0.2, 0.6}, {13, 44, 3})
    material := empty_assembly()
    draw_joint(*r, part, &material, joint)?
    draw_joint(*r, part, &material, joint, coarse_shadow: true)?
    assert(r.queue.len == 2 && r.queue[1].caster)
    assert(r.queue[0].mesh == part.mesh && r.queue[1].mesh == part.mesh)
    assert(r.queue[0].instance == r.queue[1].instance)
    assert(r.queue[0].shadow_mesh == part.mesh && r.queue[1].shadow_mesh == lod)
    lods(*r, false)
    draw_joint(*r, part, &material, joint, coarse_shadow: true)?
    assert(r.queue[2].shadow_mesh == part.mesh)
    return ok
}
