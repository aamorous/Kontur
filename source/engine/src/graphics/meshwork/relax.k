// Offline tangential relaxation for a welded triangle surface. Distribute
// vertices around crushed edges without blunting a well sampled feature.
package meshwork

import "std:math"
import "std:iter"

struct Ring {
    area, toward, field: vec3
    count, influence: f32
    fixed: bool
}

// Moving a pinched vertex towards the centroid alone can keep an
// entire fan folded over. Project the signed area constraint in the
// common tangent plane. All three free vertices share the correction.
fun untangle(points: *list[vec3], rings: &list[Ring], normals: &list[vec3], a, b, c: int) {
    ab, ac, bc := points[b] - points[a], points[c] - points[a], points[c] - points[b]
    n := unit(normals[a] + normals[b] + normals[c])
    area := math.dot(math.cross(ab, ac), n)
    edges := math.dot(ab, ab) + math.dot(ac, ac) + math.dot(bc, bc)
    // Twice area / sum of squared side lengths. 0.125 is a mean
    // ratio of sqrt(3)/4, comfortably below an equilateral triangle.
    deficit := edges * 0.125 - area
    if deficit <= 0 || edges < 1e-20 {
        return
    }
    da := rings[a].fixed ? vec3{} : math.cross(n, bc) + (ab + ac) * 0.25
    db := rings[b].fixed ? vec3{} : math.cross(ac, n) + (bc - ab) * 0.25
    dc := rings[c].fixed ? vec3{} : math.cross(n, ab) - (ac + bc) * 0.25
    da -= n * math.dot(n, da)
    db -= n * math.dot(n, db)
    dc -= n * math.dot(n, dc)
    denom := math.dot(da, da) + math.dot(db, db) + math.dot(dc, dc)
    if denom < 1e-14 * edges {
        return
    }
    gain := math.min(deficit / denom * 0.76, math.sqrt(edges / denom) * 0.26)
    points[a] += da * gain
    points[b] += db * gain
    points[c] += dc * gain
}

fun edge_key(a, b: int) -> u64 = u64(math.min(a, b)) << 32 | u64(math.max(a, b))

// Vertex indices and open boundaries survive unchanged. Recompute the
// normals after moving the interior points. The input must be oriented.
pub fun relax_surface(points: *list[vec3], indices: &list[u32], passes: int = 4, fair: bool = false) -> list[vec3] or string {
    if passes < 0 || passes > 32 || indices.len % 3 != 0 {
        return fail "meshwork.relax_surface: invalid pass or triangle count"
    }
    boundary: map[u64, int]
    rings := iter.filled(points.len, Ring{})
    for j, id in &indices {
        if id >= u32(points.len) {
            return fail "meshwork.relax_surface: invalid index"
        }
        b := indices[(j / 3) * 3 + (j + 1) % 3]
        if b == id {
            return fail "meshwork.relax_surface: repeated index"
        }
        key := edge_key(int(id), int(b))
        boundary[key] = (boundary.get(key) or 0) + 1
    }
    for edge, uses in &boundary {
        if uses != 2 {
            rings[int(edge >> 32)].fixed = true
            rings[int(edge & 0xffffffff)].fixed = true
        }
    }
    normals := iter.filled(points.len, vec3{})
    rest, axes: list[vec3]
    if fair {
        rest = points.clone()
        axes = iter.filled(points.len, vec3{})
    }
    for step in 0..=passes {
        for v in *rings {
            v = {fixed: v.fixed}
        }
        for face in 0..indices.len / 3 {
            i := face * 3
            a, b, c := int(indices[i]), int(indices[i + 1]), int(indices[i + 2])
            ab, ac := points[b] - points[a], points[c] - points[a]
            area := math.cross(ab, ac)
            for k in &int[3] {
                a, b, c
            } {
                rings[k].area += area
                rings[k].count += 1
            }
            rings[a].toward += ab
            rings[b].toward += ac - ab
            rings[c].toward -= ac
        }
        for i, v in &rings {
            normals[i] = unit(v.area)
        }
        if step == passes {
            break
        }
        if fair {
            // Interpolate the tangent plane across each vertex fan.
            for j, id in &indices {
                rings[int(id)].field += normals[int(indices[(j / 3) * 3 + (j + 1) % 3])]
            }
            for i, v in *rings {
                v.field = unit(v.field, normals[i])
                if step == 0 {
                    axes[i] = v.field
                }
            }
        }
        for face in 0..indices.len / 3 {
            i := face * 3
            a, b, c := int(indices[i]), int(indices[i + 1]), int(indices[i + 2])
            ab, ac, bc := points[b] - points[a], points[c] - points[a], points[c] - points[b]
            total := math.dot(ab, ab) + math.dot(ac, ac) + math.dot(bc, bc)
            // Signed mean ratio in the local tangent plane. A regular
            // triangle scores 1, a flat one 0 and a folded one < 0.
            n := unit(normals[a] + normals[b] + normals[c])
            quality := math.dot(math.cross(ab, ac), n) * 3.4641016 / math.max(f32(1e-20), total)
            amount := math.clamp((0.39 - quality) * 1.7, f32(0), f32(0.64))
            for k in &int[3] {
                a, b, c
            } {
                rings[k].influence = math.max(rings[k].influence, amount)
            }
        }
        for i, v in &rings {
            if !v.fixed && v.count > 0 && v.influence > 0 {
                toward := v.toward * (v.influence / v.count)
                normal := normals[i]
                points[i] += toward - normal * (math.dot(toward, normal) * (fair ? f32(1) : f32(0.91)))
            }
        }
        for face in 0..indices.len / 3 {
            i := face * 3
            untangle(*points, &rings, &normals, int(indices[i]), int(indices[i + 1]), int(indices[i + 2]))
        }
        if fair {
            for i, v in &rings {
                if !v.fixed {
                    // A chord on a sphere is perpendicular to the sum
                    // of its endpoint normals. Use the same second-order
                    // constraint for the step from the rest surface.
                    axis := unit(axes[i] + v.field, axes[i])
                    points[i] -= axis * math.dot(points[i] - rest[i], axis)
                }
            }
        }
    }
    return ok normals
}
