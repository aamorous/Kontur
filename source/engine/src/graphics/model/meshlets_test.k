package model

import "engine:internal/gfx"
import "viewport"

fun meshlet_islands() -> Geometry {
    g: Geometry
    for part in 0..33 {
        center := f32(part - 16) * 40
        base := u32(g.vertices.len)
        for p in &vec3[3]{{-1, -1, 0}, {1, -1, 0}, {0, 1, 0}} {
            g.vertices.push({pos: p + vec3{center, 0, 0}, normal: {0, 0, 1}})
        }
        for _ in 0..(part == 32 ? 1 : 16) {
            g.indices.push(base)
            g.indices.push(base + 1)
            g.indices.push(base + 2)
        }
    }
    return g
}

@test fun meshlet_planes_cover_world_support_with_negative_nonuniform_transforms() {
    g := meshlet_islands()
    boxes := meshlet_bounds(g.vertices, g.indices, 48)
    assert(boxes.len == 33)
    assert(boxes[16].center == vec4{0, 0, 0, 1} && boxes[16].extent == vec4{1, 1, 0, 0})
    for j in 0..31 {
        a := f32(j)
        m := view_projection(camera_look({a * 3, a * 2, 10}, {}, 60), 1920, 1080)
        p := instance({position: {a, -a, 5}, rotation: {a * 12, a * 7, -a * 9}, scale: {-1.2, 2, 0.7}},
            {1, 1, 1, 1}, {0, 0, 1, 1})
        clip := meshlet_planes(&m, &p)
        for box in &boxes {
            inside := true
            for k in 0..6 {
                q := box.center * clip.plane[k] + box.extent * clip.reach[k]
                if (q.x + q.y) + (q.z + q.w) < -0.0001 {
                    inside = false
                }
            }
            reference := visible(&m, transformed(box.center.xyz, &p), box.extent.xyz, &p)
            assert(!reference || inside)
        }
    }
}

@test fun meshlet_range_keeps_partial_last_group_and_trims_without_extra_draws() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32)?
    defer close(*r)
    r.active = true
    r.offscreen = true
    shadows(*r, false)
    g := meshlet_islands()
    switch meshlets(*r, g.vertices, g.indices, 0) {
    case ok:
        assert(false)
    case fail:
    }
    root := meshlets(*r, g.vertices, g.indices, 16, gpu: false)?
    h := r.meshes[root].meshlets
    assert(r.meshlet_plans.has(h))
    alias := submesh(*r, root, 0, 3)?
    assert(!r.meshlet_plans.has(r.meshes[alias].meshlets))
    view := viewport.View{64, 64, 64, 64, 1}
    r.camera = camera_look({0, 0, 6}, {})
    begin(*r, 64, 64)
    draw(*r, root)?
    prepare(*r, view)?
    assert(gfx.begin_frame(gpu)?)
    record(*r, view)?
    gfx.cancel_frame(gpu)
    assert(r.stats.trimmed_triangles == 497 && r.stats.triangles == 16 && r.stats.drawn == 1)
    assert(r.stats.indirect_draws == 0)
    p := instance(identity(), {1, 1, 1, 1}, {0, 0, 1, 1})
    for n in & {0, 1, 16, 31, 32} {
        x := f32(n - 16) * 40
        r.camera = camera_look({x, 0, 6}, {x, 0, 0})
        begin(*r, 64, 64)
        start, count := meshlet_range(&r, &p, r.meshlet_plans[h], g.indices.len)
        assert(start == n * 48 && count == (n == 32 ? 3 : 48))
    }
    release_mesh(*r, root)?
    assert(!r.meshlet_plans.has(h) && r.meshes.has(alias))
    release_mesh(*r, alias)?
    return ok
}

@test fun hierarchy_matches_ordered_scan_for_partial_levels_and_mirrored_instances() {
    r := empty_renderer()
    for count in &list[int]{31, 32, 33, 64, 65, 511, 512, 513, 4097} {
        a: Meshlets = {step: 48}
        for j in 0..count {
            x := f32(j - count / 2) * 3
            a.boxes.push({center: {x, f32(j % 5), f32(j % 7), 1}, extent: {1, 0.9, 1, 0}})
        }
        b := a.clone()
        meshlet_tree(*b)
        assert((b.depth != 0) == (count >= 32))
        for scene in 0..53 {
            f := f32(scene)
            r.matrix = view_projection(camera_look({f * 3, f * 2, 10}, {}, 60), 1920, 1080)
            p := instance({position: {f * 2, scene == 52 ? f32(1e6) : -f, 5}, rotation: {f * 12, f * 7, -f * 9}, scale: {-1.2, 2, 0.7}},
                {1, 1, 1, 1}, {0, 0, 1, 1})
            size := count * 48 - 45
            first, length := meshlet_range(&r, &p, &a, size)
            start, remaining := meshlet_range(&r, &p, &b, size)
            assert(first == start && length == remaining)
        }
    }
}
