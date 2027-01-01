package meshwork

import "std:math"

@test fun diagonal_preserves_quad_orientation_and_improves_the_worst_corner() -> void or string {
    // The initial diagonal runs between two obtuse corners.
    p: list[vec3] = {{-2, 0, 0}, {2, 0, 0}, {0, 0.3, 0}, {0, -1, 0}}
    ids: list[u32] = {0, 1, 2, 1, 0, 3}
    n := vec3{0, 0, 1}
    before := quality(p[0], p[1], p[2], n)
    assert(improve_diagonals(&p, *ids)? == 1)
    assert(ids[0] == 0 && ids[1] == 3 && ids[2] == 2 && ids[3] == 1 && ids[4] == 2 && ids[5] == 3)
    for i in 0..2 {
        base := i * 3
        assert(quality(p[int(ids[base])], p[int(ids[base + 1])], p[int(ids[base + 2])], n) > before)
    }
    assert(improve_diagonals(&p, *ids)? == 0)
    return ok
}

@test fun crease_and_preexisting_diagonal_cannot_be_rotated() -> void or string {
    p: list[vec3] = {{-2, 0, 0}, {2, 0, 0}, {0, 0.3, 0}, {0, 0, -1}}
    ids: list[u32] = {0, 1, 2, 1, 0, 3}
    original := ids.clone()
    assert(improve_diagonals(&p, *ids)? == 0)
    assert(ids == original)
    p[3] = {0, -1, 0}
    // The opposite edge already belongs to another face.
    ids = {0, 1, 2, 1, 0, 3, 2, 1, 3, 2, 3, 0}
    original = ids.clone()
    assert(improve_diagonals(&p, *ids)? == 0)
    assert(ids == original)
    return ok
}

fun rejected(points: &list[vec3], bad: list[u32]) {
    copy := bad.clone()
    switch improve_diagonals(points, *bad) {
    case ok:
        assert(false)
    case fail:
    }
    assert(copy == bad)
}

@test fun invalid_or_nonmanifold_edges_fail_before_mutation() {
    p: list[vec3] = {{-2, 0, 0}, {2, 0, 0}, {0, 0.3, 0}, {0, -1, 0}, {1, 2, 0}}
    rejected(&p, {0, 1, 2, 3})
    rejected(&p, {0, 1, 2, 1, 0, 8})
    rejected(&p, {0, 1, 2, 1, 0, 1})
    rejected(&p, {0, 1, 2, 0, 1, 3})
    rejected(&p, {0, 1, 2, 1, 0, 3, 0, 1, 4})
}

@test fun fairing_a_tilted_fan_respects_the_rest_plane_and_boundary() -> void or string {
    p: list[vec3] = {{-1, -1, -1}, {1, -1, 1}, {1, 1, 1}, {-1, 1, -1}, {0.997, 0.88, 0.997}}
    ids: list[u32] = {0, 1, 4, 1, 2, 4, 2, 3, 4, 3, 0, 4}
    original := p.clone()
    _ = relax_surface(*p, &ids, 0, fair: true)?
    assert(original == p)
    normals := relax_surface(*p, &ids, 6, fair: true)?
    for i in 0..4 {
        assert(original[i] == p[i])
    }
    assert(math.abs(p[4].x - p[4].z) < 0.00001 && math.length(p[4]) < 1)
    for n in &normals {
        assert(math.dot(n, math.normalize(vec3{-1, 0, 1})) > 0.999)
    }
    return ok
}
