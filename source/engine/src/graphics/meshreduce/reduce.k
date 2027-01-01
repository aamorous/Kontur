// Offline endpoint-only quadric simplification. The result references the
// original vertex records, including split UVs and arbitrary rig data.
// Topology and orientation are checked again on each supplied animation pose.
package meshreduce

import "std:iter"
import "std:math"
import "std:sort"

pub struct Source {
    pub points: list[vec3]
    // Optional normals of the reference surface, in triangle winding order.
    pub normals: list[vec3]
    pub indices: list[u32]
    pub poses: list[list[vec3]]
    pub importance: list[f32]
    pub pinned: list[bool]
    // Optional map to canonical vertex indices. Equal positions in every
    // pose may share topology even when normals or UVs differ. A seam can
    // collapse only along an edge with a matching corner on each side.
    pub weld: list[u32]
}

pub struct Shape {
    pub source: list[u32]
    pub indices: list[u32]
}

struct Quadric {
    diagonal, cross, linear: vec3
    constant: f32
}

pub struct Chain {
    points, normals: list[vec3]
    poses: list[list[vec3]]
    importance: list[f32]
    indices: list[u32]
    // Without a weld map, indices are already the final vertex records.
    corners: list[u32]
    fixed: list[bool]
    forms: list[Quadric]
}

fun apply(q: Quadric, p: vec3) -> vec3 = {
    q.diagonal.x * p.x + q.cross.x * p.y + q.cross.y * p.z,
    q.diagonal.y * p.y + q.cross.x * p.x + q.cross.z * p.z,
    q.diagonal.z * p.z + q.cross.y * p.x + q.cross.z * p.y
}

// Coordinates in each quadric are relative to its endpoint. There is
// no subtraction of two large, almost equal world-space plane distances.
fun error(q: Quadric, d: vec3) -> f32 = math.max(f32(0), math.dot(d, apply(q, d) + q.linear * 2) + q.constant)

fun absorb(dst: *Quadric, src: Quadric, d: vec3) {
    dst.constant += error(src, d)
    dst.linear += src.linear + apply(src, d)
    dst.diagonal += src.diagonal
    dst.cross += src.cross
}

fun plane(q: *Quadric, n: vec3) {
    q.diagonal += vec3{n.x * n.x, n.y * n.y, n.z * n.z}
    q.cross += vec3{n.x * n.y, n.x * n.z, n.y * n.z}
}

fun next(i: int) -> int = i % 3 == 2 ? i - 2 : i + 1

fun edge(a, b: int) -> u64 = (u64(math.min(a, b)) << 32) | u64(math.max(a, b))

fun valid(p: vec3) -> bool = math.abs(p.x) < 1000000 && math.abs(p.y) < 1000000 && math.abs(p.z) < 1000000

pub fun open(s: Source) -> Chain or string {
    n := s.points.len
    if n < 3 || s.indices.len < 3 || s.indices.len % 3 != 0 || s.importance.len != 0 && s.importance.len != n {
        return fail "meshreduce: invalid mesh dimensions"
    }
    if s.normals.len != 0 && s.normals.len != n {
        return fail "meshreduce: invalid normal count"
    }
    for v in &s.normals {
        if !valid(v) || math.dot(v, v) < 0.000001 {
            return fail "meshreduce: invalid source normal"
        }
    }
    for frame in &s.poses {
        if frame.len != n {
            return fail "meshreduce: pose topology differs"
        }
        for p in &frame {
            if !valid(p) {
                return fail "meshreduce: invalid animated point"
            }
        }
    }
    c := Chain{points: s.points.take(), normals: s.normals.take(), poses: s.poses.take(), indices: s.indices.take(), importance: s.importance.take(), fixed: iter.filled(n, false), forms: iter.filled(n, Quadric{})}
    if s.pinned.len > 0 {
        if s.pinned.len != n {
            return fail "meshreduce: invalid pin count"
        }
        c.fixed = s.pinned.take()
    }
    if c.importance.len == 0 {
        c.importance = iter.filled(n, f32(1))
    }
    for i, p in &c.points {
        if !valid(p) || !(c.importance[i] > 0 && c.importance[i] < 100000) {
            return fail "meshreduce: invalid point or importance"
        }
    }
    if s.weld.len != 0 {
        if s.weld.len != n {
            return fail "meshreduce: invalid weld count"
        }
        for i, id in &s.weld {
            j := int(id)
            if j >= n || s.weld[j] != id || c.points[j] != c.points[i] {
                return fail "meshreduce: invalid weld target or position"
            }
            for pose in &c.poses {
                if pose[j] != pose[i] {
                    return fail "meshreduce: separated weld in pose"
                }
            }
            c.fixed[j] = c.fixed[j] || c.fixed[i]
            c.importance[j] = math.max(c.importance[j], c.importance[i])
        }
        c.corners = c.indices.clone()
        for index in *c.indices {
            if int(index) >= n {
                return fail "meshreduce: invalid weld index"
            }
            index = s.weld[index]
        }
    }
    // Do not merge material islands or change the outline of an open
    // surface. Imbalanced or non-manifold edges are locked too.
    balance: map[u64, int]
    for i, v in &c.indices {
        a, b := int(v), int(c.indices[next(i)])
        if a >= n || b >= n || a == b {
            return fail "meshreduce: invalid triangle"
        }
        key := edge(a, b)
        balance[key] = (balance.get(key) or 0) + (a < b ? 1 : 1000000)
    }
    for i, v in &c.indices {
        a, b := int(v), int(c.indices[next(i)])
        if (balance.get(edge(a, b)) or 0) != 1000001 {
            c.fixed[a] = true
            c.fixed[b] = true
        }
        if i % 3 == 0 {
            d := int(c.indices[i + 2])
            dir := math.cross(c.points[b] - c.points[a], c.points[d] - c.points[a])
            if math.length(dir) <= 0.00000000001 {
                c.fixed[a], c.fixed[b], c.fixed[d] = true, true, true
                continue
            }
            normal := math.normalize(dir)
            plane(*c.forms[a], normal)
            plane(*c.forms[b], normal)
            plane(*c.forms[d], normal)
        }
    }
    return ok c.take()
}

struct Choice {
    a, b: int
    cost: f32
}

struct Neighbors {
    first, link, mark, remap: list[int]
    locked: list[bool]
    corner_to: list[int]
}

fun candidate(q: Quadric, d: vec3, weight: f32) -> f32 = (error(q, d) + math.dot(d, d) * 0.022) * weight

fun earlier(a, b: &Choice) -> bool = a.cost == b.cost ? (a.a == b.a ? a.b < b.b : a.a < b.a) : a.cost < b.cost

fun choices(c: &Chain, l: *Neighbors) -> list[Choice] {
    n := c.points.len
    l.first = iter.filled(n, -1)
    l.locked = iter.filled(n, false)
    l.mark = iter.filled(n, -1)
    l.remap = iter.filled(n, -1)
    if c.corners.len != 0 {
        l.corner_to = iter.filled(n, -1)
    }
    l.link.reserve(c.indices.len)
    work: list[Choice]
    work.reserve(c.indices.len / 2)
    for i, id in &c.indices {
        a, b := int(id), int(c.indices[next(i)])
        l.link.push(l.first[a])
        l.first[a] = i
        if a >= b || c.fixed[a] && c.fixed[b] {
            continue
        }
        d := c.points[b] - c.points[a]
        cost := candidate(c.forms[a], d, c.importance[a])
        reverse := candidate(c.forms[b], -d, c.importance[b])
        if c.fixed[a] || !c.fixed[b] && reverse < cost {
            work.push({b, a, reverse})
        } else {
            work.push({a, b, cost})
        }
    }
    sort.by(*work, earlier)
    return work.take()
}

fun valid_link(c: &Chain, l: *Neighbors, a, b, tag: int) -> bool {
    i := l.first[a]
    na, nb, common := 0, 0, 0
    for i >= 0 {
        l.mark[int(c.indices[next(i)])] = tag
        na += 1
        i = l.link[i]
    }
    i = l.first[b]
    for i >= 0 {
        common += int(l.mark[int(c.indices[next(i)])] == tag)
        nb += 1
        i = l.link[i]
    }
    // Collapsing a tetrahedron produces two coincident opposite faces.
    return common == 2 && na + nb > 6
}

fun preserves(indices: &list[u32], l: &Neighbors, a, b: int, points: &list[vec3], threshold: f32, normals: &list[vec3] = {}) -> bool {
    i := l.first[a]
    p, q := points[a], points[b]
    for i >= 0 {
        j := next(i)
        u, v := int(indices[j]), int(indices[next(j)])
        i = l.link[i]
        if u == b || v == b {
            continue
        }
        x, y := points[u], points[v]
        before := math.cross(x - p, y - p)
        after := math.cross(x - q, y - q)
        // Test against the original orientation too. Several small,
        // individually valid rotations can otherwise cross a rounded
        // rim and end up facing away from the source normals.
        if normals.len != 0 && math.dot(after, normals[u] + normals[v] + normals[b]) <= 0 {
            return false
        }
        size := math.dot(after, after)
        original := math.dot(before, before)
        alignment := math.dot(before, after)
        if !(size > original * 0.020 && alignment > 0 && alignment * alignment >= size * original * threshold) {
            return false
        }
        // Forbid a new sliver whose height is below 2% of its long edge.
        length := math.max(math.dot(x - q, x - q), math.max(math.dot(y - q, y - q), math.dot(x - y, x - y)))
        if size < 0.0004 * length * length && size < original {
            return false
        }
    }
    return true
}

// A manifold edge has two adjacent triangles. Record how each corner
// at the disappearing end reaches the other end along that same chart.
// A corner with no route is a third chart or an unrelated cut. A corner
// with two destinations would move a texture seam across the face.
struct CornerPair {
    src, dst: int[2]
}

fun along(c: &Chain, l: &Neighbors, a, b: int) -> CornerPair? {
    pair: CornerPair
    count := 0
    i := l.first[a]
    for i >= 0 {
        j := next(i)
        if int(c.indices[j]) != b {
            j = next(j)
        }
        if int(c.indices[j]) == b {
            if count == 2 {
                return none
            }
            pair.src[count] = int(c.corners[i])
            pair.dst[count] = int(c.corners[j])
            count += 1
        }
        i = l.link[i]
    }
    if count != 2 || pair.src[0] == pair.src[1] && pair.dst[0] != pair.dst[1] {
        return none
    }
    i = l.first[a]
    for i >= 0 {
        index := int(c.corners[i])
        if index != pair.src[0] && index != pair.src[1] {
            return none
        }
        i = l.link[i]
    }
    return pair
}

fun allowed(c: &Chain, l: &Neighbors, a, b: int) -> bool {
    if c.fixed[a] || !preserves(c.indices, l, a, b, c.points, 0.37, c.normals) {
        return false
    }
    for frame in &c.poses {
        if !preserves(c.indices, l, a, b, frame, 0.16) {
            return false
        }
    }
    if c.corners.len != 0 {
        _ = along(c, l, a, b) or return false
    }
    return true
}

fun lock(c: &Chain, l: *Neighbors, id: int) {
    l.locked[id] = true
    i := l.first[id]
    for i >= 0 {
        l.locked[int(c.indices[next(i)])] = true
        l.locked[int(c.indices[next(next(i))])] = true
        i = l.link[i]
    }
}

fun pass(c: *Chain, goal: int) -> bool {
    l: Neighbors
    work := choices(c, *l)
    faces := c.indices.len / 3
    for i, item in &work {
        a, b := item.a, item.b
        if l.locked[a] || l.locked[b] || !valid_link(c, *l, a, b, i) {
            continue
        }
        if !allowed(c, &l, a, b) {
            if !allowed(c, &l, b, a) {
                continue
            }
            a, b = b, a
        }
        if c.corners.len != 0 {
            pair := along(c, &l, a, b) or continue
            for j in 0..2 {
                l.corner_to[pair.src[j]] = pair.dst[j]
            }
        }
        absorb(*c.forms[b], c.forms[a], c.points[b] - c.points[a])
        c.importance[b] = math.max(c.importance[b], c.importance[a] * 0.91)
        l.remap[a] = b
        lock(c, *l, a)
        lock(c, *l, b)
        faces -= 2
        if faces <= goal {
            break
        }
    }
    if faces == c.indices.len / 3 {
        return false
    }
    filtered: list[u32]
    filtered.reserve(faces * 3)
    kept: list[u32]
    if c.corners.len != 0 {
        kept.reserve(faces * 3)
    }
    for i in 0..c.indices.len / 3 {
        corners: u32[3]
        for j in 0..3 {
            id := c.indices[i * 3 + j]
            to := l.remap[int(id)]
            corners[j] = to >= 0 ? u32(to) : id
        }
        if corners[0] != corners[1] && corners[1] != corners[2] && corners[2] != corners[0] {
            for j, v in &corners {
                filtered.push(v)
                if c.corners.len != 0 {
                    old := c.corners[i * 3 + j]
                    to := l.corner_to[int(old)]
                    kept.push(to >= 0 ? u32(to) : old)
                }
            }
        }
    }
    c.indices = filtered.take()
    c.corners = kept.take()
    return true
}

pub fun faces(c: &Chain) -> int = c.indices.len / 3

// Returns the closest retained topology. A locked boundary or an extreme
// pose can impose a larger minimum. Callers should check the actual count.
pub fun reduce(c: *Chain, target: int) -> Shape or string {
    if target < 1 || c.points.len == 0 {
        return fail "meshreduce: invalid target"
    }
    for faces(c) > target {
        if !pass(*c, target) {
            break
        }
    }
    result: Shape
    map_to := iter.filled(c.points.len, -1)
    result.indices.reserve(c.indices.len)
    for k, base in &c.indices {
        id := c.corners.len != 0 ? c.corners[k] : base
        i := int(id)
        if map_to[i] < 0 {
            map_to[i] = result.source.len
            result.source.push(id)
        }
        result.indices.push(u32(map_to[i]))
    }
    return ok result.take()
}
