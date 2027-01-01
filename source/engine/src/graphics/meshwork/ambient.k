// Deterministic, finite-radius ambient occlusion for offline mesh baking.
// A flat tree and escape indices avoid allocations during ray traversal.
package meshwork

import "std:math"
import "std:iter"

struct Face {
    a, e1, e2, center: vec3
}

struct Node {
    low, high: vec3
    first, count, after: int
}

pub struct Acceleration {
    faces: list[Face]
    nodes: list[Node]
}

fun min_coord(a, b: vec3) -> vec3 = {math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z)}

fun max_coord(a, b: vec3) -> vec3 = {math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z)}

fun component(v: vec3, axis: int) -> f32 = axis == 0 ? v.x : axis == 1 ? v.y : v.z

fun partition(b: *Acceleration, start, end, depth: int) {
    lo := b.faces[start].a
    hi := lo
    sum: vec3
    for i in start..end {
        f := b.faces[i]
        c, d := f.a + f.e1, f.a + f.e2
        lo = min_coord(lo, min_coord(f.a, min_coord(c, d)))
        hi = max_coord(hi, max_coord(f.a, max_coord(c, d)))
        sum += f.center
    }
    n := b.nodes.len
    b.nodes.push({low: lo, high: hi, first: start, count: end - start, after: n + 1})
    if end - start <= 7 || depth == 32 {
        return
    }
    size := hi - lo
    axis := size.x >= size.y && size.x >= size.z ? 0 : size.y >= size.z ? 1 : 2
    mid := component(sum, axis) / f32(end - start)
    cursor := start
    for i in start..end {
        if component(b.faces[i].center, axis) < mid {
            tmp := b.faces[i]
            b.faces[i] = b.faces[cursor]
            b.faces[cursor] = tmp
            cursor += 1
        }
    }
    if cursor == start || cursor == end {
        return
    }
    partition(*b, start, cursor, depth + 1)
    partition(*b, cursor, end, depth + 1)
    b.nodes[n].count = 0
    b.nodes[n].after = b.nodes.len
}

fun inv_axis(d: f32) -> f32 = math.abs(d) > 1e-12 ? 1 / d : d < 0 ? f32(-1e12) : f32(1e12)

pub fun trace(b: &Acceleration, p, dir: vec3, limit: f32) -> f32 {
    inv := vec3{inv_axis(dir.x), inv_axis(dir.y), inv_axis(dir.z)}
    cursor := 0
    nearest := limit
    for cursor < b.nodes.len {
        node := &b.nodes[cursor]
        u, v := node.low - p, node.high - p
        a := vec3{u.x * inv.x, u.y * inv.y, u.z * inv.z}
        c := vec3{v.x * inv.x, v.y * inv.y, v.z * inv.z}
        low, high := min_coord(a, c), max_coord(a, c)
        entry := math.max(f32(0), math.max(low.x, math.max(low.y, low.z)))
        exit := math.min(nearest, math.min(high.x, math.min(high.y, high.z)))
        if entry > exit {
            cursor = node.after
            continue
        }
        cursor += 1
        for i in node.first..node.first + node.count {
            f := &b.faces[i]
            h := math.cross(dir, f.e2)
            det := math.dot(f.e1, h)
            if math.abs(det) < 1e-14 {
                continue
            }
            delta := p - f.a
            x := math.dot(delta, h) / det
            if x < 0 || x > 1 {
                continue
            }
            q := math.cross(delta, f.e1)
            y := math.dot(dir, q) / det
            if y < 0 || x + y > 1 {
                continue
            }
            t := math.dot(f.e2, q) / det
            if t > 0 && t < nearest {
                nearest = t
            }
        }
    }
    return nearest
}

// Samples a cosine-weighted hemisphere around each vertex. Results are 0
// in the open, 1 in deep cavities, as expected by model.Vertex.occlusion.
pub fun ambient(points, normals: &list[vec3], indices: &list[u32], radius: f32, rays: int = 48) -> list[f32] or string {
    if points.len != normals.len || indices.len % 3 != 0 || !(radius > 0 && radius < 1e10) || rays < 1 || rays > 4096 {
        return fail "meshwork.ambient: неверные размеры сетки, радиус или число лучей"
    }
    tree := acceleration(points, indices)?
    out := iter.filled(points.len, f32(0))
    if tree.faces.len == 0 {
        return ok out
    }
    directions: list[vec3]
    for k in 0..rays {
        b := (f32(k) + 0.5) / f32(rays)
        theta := f32(k) * 2.39996323
        directions.push({math.cos(theta) * math.sqrt(b), math.sin(theta) * math.sqrt(b), math.sqrt(1 - b)})
    }
    for i, p in &points {
        n := unit(normals[i])
        basis := math.abs(n.y) < 0.9 ? vec3{0, 1, 0} : vec3{0, 0, 1}
        x := unit(math.cross(n, basis))
        y := math.cross(n, x)
        origin := p + n * (radius * 0.0016)
        blocked := f32(0)
        for d in &directions {
            t := trace(&tree, origin, x * d.x + y * d.y + n * d.z, radius) / radius
            blocked += (1 - t) * (1 - t) * (1 + 2 * t)
        }
        out[i] = blocked / f32(rays)
    }
    return ok out
}

// Reuse the triangle acceleration structure across independent lightmap charts.
pub fun acceleration(points: &list[vec3], indices: &list[u32]) -> Acceleration or string {
    if indices.len % 3 != 0 {
        return fail "meshwork.acceleration: нужны полные треугольники"
    }
    tree: Acceleration
    tree.faces.reserve(indices.len / 3)
    for i in 0..indices.len / 3 {
        a, b, c := int(indices[i * 3]), int(indices[i * 3 + 1]), int(indices[i * 3 + 2])
        if a >= points.len || b >= points.len || c >= points.len {
            return fail "meshwork.ambient: индекс вершины вне сетки"
        }
        p, q, r := points[a], points[b], points[c]
        tree.faces.push({p, q - p, r - p, (p + q + r) / 3})
    }
    if tree.faces.len > 0 {
        partition(*tree, 0, tree.faces.len, 0)
    }
    return ok tree
}
