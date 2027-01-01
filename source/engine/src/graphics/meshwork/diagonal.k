// Offline edge rotations for consistently oriented welded triangle surfaces.
package meshwork

import "std:iter"
import "std:math"

fun quality(a, b, c, n: vec3) -> f32 {
    ab, ac, bc := b - a, c - a, c - b
    return 3.4641016 * math.dot(math.cross(ab, ac), n) / math.max(f32(1e-20), math.dot(ab, ab) + math.dot(ac, ac) + math.dot(bc, bc))
}

fun corner(i, step: int) -> int = i / 3 * 3 + (i + step) % 3

// Flip an interior diagonal only if both new triangles face outwards
// and the worse triangle improves. Never change a sharp crease, an open
// boundary or the original vertex numbers. This is done before UV splits.
pub fun improve_diagonals(points: &list[vec3], indices: *list[u32], passes: int = 4) -> int or string {
    if passes < 0 || passes > 32 || indices.len % 3 != 0 {
        return fail "meshwork.improve_diagonals: invalid pass or triangle count"
    }
    for i, v in &indices {
        if v >= u32(points.len) || v == indices[corner(i, 1)] {
            return fail "meshwork.improve_diagonals: invalid edge"
        }
    }
    total := 0
    occupied := iter.filled(indices.len / 3, 0)
    incidence := iter.filled(points.len, 0)
    for v in &indices {
        incidence[int(v)] += 1
    }
    for pass in 1..=passes {
        edges: map[u64, int]
        for i, a in &indices {
            b := indices[corner(i, 1)]
            key := edge_key(int(a), int(b))
            if other := edges.get(key) {
                if other < 0 || indices[other] != b {
                    return fail "meshwork.improve_diagonals: non-manifold or inconsistent orientation"
                }
                edges[key] = -other - 1
            } else {
                edges[key] = i
            }
        }
        changed := 0
        for i in 0..indices.len {
            if occupied[i / 3] == pass {
                continue
            }
            a, b, c := int(indices[i]), int(indices[corner(i, 1)]), int(indices[corner(i, 2)])
            edge := edge_key(a, b)
            j := -1 - (edges.get(edge) or 0)
            if j < 0 || j >= i || occupied[j / 3] == pass {
                continue
            }
            d := int(indices[corner(j, 2)])
            if c == d || edges.has(edge_key(c, d)) {
                continue
            }
            pa, pb, pc, pd := points[a], points[b], points[c], points[d]
            n1 := math.cross(pb - pa, pc - pa)
            n2 := math.cross(pa - pb, pd - pb)
            n := unit(n1 + n2)
            q1, q2 := quality(pa, pb, pc, n), quality(pb, pa, pd, n)
            if math.dot(unit(n1), unit(n2)) < 0.8 && math.min(q1, q2) > 0.035 {
                continue
            }
            before := math.min(q1, q2)
            after := math.min(quality(pa, pd, pc, n), quality(pb, pc, pd, n))
            if after <= 0.09 || after <= before + 0.025 {
                continue
            }
            if incidence[c] + incidence[d] > incidence[a] + incidence[b] + 1 && after < before + 0.115 {
                continue
            }
            edges[edge_key(c, d)] = indices.len
            occupied[i / 3], occupied[j / 3] = pass, pass
            // (a,b,c) + (b,a,d) -> (a,d,c) + (b,c,d)
            indices[corner(i, 1)] = u32(d)
            indices[corner(j, 1)] = u32(c)
            incidence[a] -= 1
            incidence[b] -= 1
            incidence[c] += 1
            incidence[d] += 1
            changed += 1
        }
        total += changed
        if changed == 0 {
            break
        }
    }
    return ok total
}
