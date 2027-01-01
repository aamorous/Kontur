package meshwork

import "std:math"

@test fun pinched_fan_moves_its_interior_but_keeps_the_outline() -> void or string {
    points: list[vec3] = {{-1, -1, 0}, {1, -1, 0}, {1, 1, 0}, {-1, 1, 0}, {0.997, 0.88, 0}}
    original := points.clone()
    indices: list[u32] = {0, 1, 4, 1, 2, 4, 2, 3, 4, 3, 0, 4}
    normals := relax_surface(*points, &indices)?
    for i in 0..4 {
        assert(points[i] == original[i])
    }
    assert(math.length(points[4]) < 0.75 && points[4].z == 0)
    for n in &normals {
        assert(n.z > 0.999)
    }
    points[4] = {}
    clean := points.clone()
    _ = relax_surface(*points, &indices)?
    assert(points == clean)
    return ok
}

@test fun relaxation_rejects_invalid_topology_before_moving_a_point() {
    points: list[vec3] = {{}, {1, 0, 0}, {0, 1, 0}}
    clean := points.clone()
    switch relax_surface(*points, {0, 2, 4}) {
    case ok:
        assert(false)
    case fail:
    }
    switch relax_surface(*points, {0, 1, 0}) {
    case ok:
        assert(false)
    case fail:
    }
    assert(points == clean)
}

@test fun ambient_can_distinguish_an_exposed_surface_from_a_narrow_gap() -> void or string {
    points: list[vec3] = {{0, 0, 0}}
    normals: list[vec3] = {{0, 0, 1}}
    triangles: list[u32]
    for i in 0..5 {
        // Five squares exercise both the tree and triangle intersection.
        x := (f32(i) - 2) * 2
        start := u32(points.len)
        points.push({x - 1, -1, 0.1})
        points.push({x + 1, -1, 0.1})
        points.push({x + 1, 1, 0.1})
        points.push({x - 1, 1, 0.1})
        for j in 0..4 {
            normals.push({0, 0, 1})
        }
        for k in &u32[6] {
            0, 1, 2, 0, 2, 3
        } {
            triangles.push(start + k)
        }
    }
    short := ambient(&points, &normals, &triangles, 0.08)?
    assert(short[0] == 0)
    shaded := ambient(&points, &normals, &triangles, 1)?
    repeated := ambient(&points, &normals, &triangles, 1)?
    assert(shaded == repeated)
    assert(shaded[0] > 0.82 && shaded[0] < 1)
    for i in 1..shaded.len {
        assert(shaded[i] == 0)
    }
    return ok
}

@test fun invalid_mesh_can_never_index_past_the_vertex_buffer() {
    switch ambient({{0, 0, 0}}, {{0, 1, 0}}, {0, 1, 0}, 1) {
    case ok:
        assert(false)
    case fail:
    }
    switch ambient({}, {}, {}, 0) {
    case ok:
        assert(false)
    case fail:
    }
}

@test fun ellipsoid_drops_singular_triangles_at_the_two_poles() {
    f: Form
    ellipsoid(*f, {1, -2, 3}, {0.8, 1.2, 1.7}, 0xffbb66, sides: 16, rings: 10)
    assert(f.indices.len == 16 * 2 * 9 * 3)
    for t in 0..f.indices.len / 3 {
        a := f.vertices[int(f.indices[t * 3])]
        b := f.vertices[int(f.indices[t * 3 + 1])]
        c := f.vertices[int(f.indices[t * 3 + 2])]
        winding := math.cross(b.pos - a.pos, c.pos - a.pos)
        assert(math.dot(winding, a.normal + b.normal + c.normal) > 0.000001)
        assert(math.abs(math.length(a.normal) - 1) < 0.0001)
    }
}
