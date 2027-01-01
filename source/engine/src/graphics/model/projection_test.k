package model

import "engine:internal/gfx"
import "std:math"

@test fun texture_demand_follows_mesh_projection_and_visibility() {
    r := empty_renderer()
    mesh := Mesh(r.meshes.add({vertices: gfx.empty_buffer(), indices: gfx.empty_buffer(), radius: 1, lo: {-1, 0, 0}, hi: {1, 0, 0}}))
    t := identity()
    r.camera = camera_look({0, 0, 10}, {}, 90)
    begin(*r, 300, 300, 600)
    assert(math.abs(projected_mesh_size(&r, mesh, t) - 60) < 0.01)
    t.position.z = -10
    assert(math.abs(projected_mesh_size(&r, mesh, t) - 30) < 0.01)
    t.scale.x = -2
    assert(math.abs(projected_mesh_size(&r, mesh, t) - 60) < 0.01)
    t.position.x = 100
    assert(projected_mesh_size(&r, mesh, t) == 0)
    t.position = {0, 0, 40}
    assert(projected_mesh_size(&r, mesh, t) == 0)
    r.camera = camera_iso({}, 12)
    begin(*r, 300, 300, 600)
    assert(math.abs(projected_mesh_size(&r, mesh, identity()) - 100) < 0.01)
    assert(projected_mesh_size(&r, mesh, {}) == 0)
    r.meshes.remove(mesh)
    assert(projected_mesh_size(&r, mesh, identity()) == 0)
}

@test fun perspective_preserves_millimetre_gaps_far_from_origin() {
    for eye in &vec3[3] {
        {
            0, 0, 0
        }, {-3478, 38.5, 5412}, {7350, 54, -7025}
    } {
        cam := camera_look(eye, eye + vec3{5, 0.5, -3}, 61, 0.052, 720)
        cam.roll = 16
        original := view_projection(cam, 1280, 590)
        delta := vec3{3, 0.375, -2}
        p := vec4{delta.x, delta.y, delta.z, 1}
        variants := Matrix[2]{original, magnifier_projection(original, {0.14, 0.09, 1.53, 2.16})}
        for projection in &variants {
            clip := local_perspective(projection, cam.near, cam.far)
            assert(clip.x.w == 0 && clip.y.w == 0 && clip.w.w == 0)
            q := p + vec4{eye.x, eye.y, eye.z, 0}
            assert(math.abs(math.dot(clip.x, p) - math.dot(projection.x, q)) < 0.006)
            assert(math.abs(math.dot(clip.y, p) - math.dot(projection.y, q)) < 0.006)
            w := math.dot(clip.w, p)
            assert(math.abs(w - math.dot(projection.w, q)) < 0.002)
            first := (w * clip.z.x + clip.z.w) / w
            rear := w + 0.006
            second := (rear * clip.z.x + clip.z.w) / rear
            assert(first < second && second < 1)
            assert(math.abs(clip.z.x * cam.near + clip.z.w) < 1e-6)
            assert(math.abs((clip.z.x * cam.far + clip.z.w) / cam.far - 1) < 1e-6)
        }
    }
}
