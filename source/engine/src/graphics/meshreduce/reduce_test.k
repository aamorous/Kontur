package meshreduce

import "std:math"

fun patch() -> Source {
    s: Source
    curled: list[vec3]
    for y in 0..9 {
        for x in 0..9 {
            id := y * 9 + x
            s.points.push({f32(x), f32(y), 0})
            s.pinned.push(id == 40)
            dy := f32(y - 4) * 0.24
            curled.push({f32(x), math.sin(dy) * 4, math.cos(dy) * 4})
            if x < 8 && y < 8 {
                for j in & {
                    0, 1, 9, 9, 1, 10
                } {
                    s.indices.push(u32(id + j))
                }
            }
        }
    }
    s.poses.push(curled.take())
    return s
}

fun check_patch(s: &Source, shape: &Shape) {
    present: bool[81]
    for k in &shape.source {
        assert(k < 81 && !present[int(k)])
        present[int(k)] = true
    }
    assert(present[40])
    for i in 0..9 {
        assert(present[i] && present[72 + i] && present[9 * i] && present[9 * i + 8])
    }
    for i in 0..shape.indices.len / 3 {
        ids: int[3]
        for j in 0..3 {
            ids[j] = int(shape.source[int(shape.indices[3 * i + j])])
        }
        a, b, c := ids[0], ids[1], ids[2]
        assert(math.cross(s.points[b] - s.points[a], s.points[c] - s.points[a]).z > 0)
        for p in &s.poses {
            assert(math.cross(p[b] - p[a], p[c] - p[a]).z > 0)
        }
    }
}

@test fun levels_keep_pins_outlines_and_winding_in_both_poses() -> void or string {
    s := patch()
    c := open(s.clone())?
    assert(faces(&c) == 128)
    a := reduce(*c, 88)?
    b := reduce(*c, 54)?
    assert(a.indices.len < s.indices.len && b.indices.len < a.indices.len)
    check_patch(&s, &a)
    check_patch(&s, &b)
    contains: bool[81]
    for id in &a.source {
        contains[int(id)] = true
    }
    for id in &b.source {
        assert(contains[int(id)])
    }
    l := levels(81, 128)
    append(*l, &a)?
    append(*l, &b)?
    copy := unpack(pack(&l), 81, 128)?
    aa := read(&copy, 0)?
    bb := read(&copy, 1)?
    assert(aa.source == a.source && aa.indices == a.indices)
    assert(bb.source == b.source && bb.indices == b.indices)
    again := open(s.take())?
    _ = reduce(*again, 88)?
    same := reduce(*again, 54)?
    assert(same.source == b.source && same.indices == b.indices)
    return ok
}

@test fun a_closed_tetrahedron_cannot_be_flattened_to_opposite_faces() -> void or string {
    s := Source{points: {{0, 0, 0}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, indices: {0, 1, 2, 1, 0, 3, 1, 3, 2, 2, 3, 0}}
    c := open(s.take())?
    saved := reduce(*c, 1)?
    assert(saved.indices.len == 12 && saved.source.len == 4)
    return ok
}

@test fun reject_out_of_range_indices_mismatched_poses_and_invalid_levels() -> void or string {
    s := patch()
    s.indices[0] = 81
    switch open(s.take()) {
    case ok:
        assert(false)
    case fail:
    }
    s = patch()
    s.poses[0].push({})
    switch open(s.take()) {
    case ok:
        assert(false)
    case fail:
    }
    l := levels(4, 2)
    switch append(*l, {source: {0, 1, 2}, indices: {0, 1, 3}}) {
    case ok:
        assert(false)
    case fail:
    }
    append(*l, {source: {0, 1, 2}, indices: {0, 1, 2}})?
    switch unpack(pack(&l), 5, 2) {
    case ok:
        assert(false)
    case fail:
    }
    l.shapes[0].indices[0] = 3
    switch unpack(pack(&l), 4, 2) {
    case ok:
        assert(false)
    case fail:
    }
    switch read(&l, 1) {
    case ok:
        assert(false)
    case fail:
    }
    return ok
}

// Split the middle row of a strip. All interior vertices are on the UV
// seam. Preserving it by pinning both charts cannot reach the target.
fun ribbon() -> Source {
    s: Source
    bent: list[vec3]
    for band in 0..4 {
        y := f32(band < 2 ? band : band - 1)
        for i in 0..9 {
            s.points.push({f32(i), y, 0})
            s.weld.push(u32(band == 2 ? 9 + i : band * 9 + i))
            bent.push({f32(i), y, math.sin(f32(i) * 0.21)})
            if band % 2 == 0 && i < 8 {
                a := u32(band * 9 + i)
                for k in &int[6] {
                    0, 1, 9, 9, 1, 10
                } {
                    s.indices.push(a + u32(k))
                }
            }
        }
    }
    s.poses.push(bent.take())
    return s
}

@test fun welded_charts_keep_paired_endpoints() -> void or string {
    s := ribbon()
    chain := open(s.clone())?
    shape := reduce(*chain, 24)?
    assert(shape.indices.len == 72)
    used: bool[36]
    for v in &shape.source {
        used[int(v)] = true
    }
    for i in 0..9 {
        assert(used[i] && used[27 + i])
        assert(used[9 + i] == used[18 + i])
    }
    for i in 0..shape.indices.len / 3 {
        side := int(shape.source[shape.indices[i * 3]]) / 18
        for k in 1..3 {
            assert(int(shape.source[shape.indices[i * 3 + k]]) / 18 == side)
        }
    }
    return ok
}

@test fun welds_require_identical_animation_and_consistent_ids() {
    for i in 0..6 {
        s := ribbon()
        switch i {
        case 0:
            s.weld.push(0)
        case 1:
            s.weld[18] = 36
        case 2:
            s.weld[18] = 10
        case 3:
            s.weld[9] = 18
        case 4:
            s.poses[0][18].z += 0.01
        case 5:
            s.indices[0] = 36
        }
        switch open(s.take()) {
        case ok:
            assert(false)
        case fail:
        }
    }
}
