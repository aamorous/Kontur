// Optional, lossless back-face rejection for static index prefixes.
// The last LOD of a street can consist almost entirely of flat walls,
// trim and panes. A conventional GPU still fetches and transforms the
// vertices of the reverse facade. For large axis-aligned sets we can
// select a smaller index range before the vertex shader instead.
package model

import "std:math"

// Nine directions in the horizontal plane. For a given direction
// all height variants are subranges of one index stream. A viewer in
// the lower half can never see the top of a slab above the midplane.
// Below the whole object this applies to every upward-facing triangle.
// The analogous two ranges start on the other end of the stream.
struct AspectPlan {
    source: int
    children: int[45]
}

struct Aspects {
    child: Mesh[45]
}

// Only exact planes are eligible. Keep roof slopes, bevels, triangles
// with no area and anything not parallel to the selected axes.
fun facing_axis(a, b, c: vec3) -> int {
    if a.x == b.x && b.x == c.x {
        d := (b.y - a.y) * (c.z - a.z) - (b.z - a.z) * (c.y - a.y)
        return d > 0 ? 1 : d < 0 ? -1 : 0
    }
    if a.z == b.z && b.z == c.z {
        d := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        return d > 0 ? 3 : d < 0 ? -3 : 0
    }
    if a.y == b.y && b.y == c.y {
        d := (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z)
        return d > 0 ? 2 : d < 0 ? -2 : 0
    }
    return 0
}

// Append private descriptors in the same allocation. They never own
// vertices, never enter the shadow chain and are not exported as roots.
fun aspect_indices(b: *MeshBuilder, vertices: &list[Vertex], indices: &list[u32]) {
    source := b.pieces.len - 1
    piece := b.pieces[source]
    n := int(piece.count) / 3
    if n < 64 || n > 4096 || int(piece.count) > indices.len {
        return
    }
    sizes: int[7]
    labels: list[int]
    bands: list[int][5]
    mid := piece.lo.y * 0.5 + piece.hi.y * 0.5
    labels.reserve(n)
    for j in 0..n {
        k := 3 * j
        a := vertices[indices[k]].pos
        id := facing_axis(a, vertices[indices[k + 1]].pos, vertices[indices[k + 2]].pos)
        labels.push(id)
        sizes[3 + id] += 1
        // Equal planes always go in the same band, in source order.
        slot := id == 2 ? a.y >= mid ? 0 : 1 : id == -2 ? a.y <= mid ? 4 : 3 : 2
        bands[slot].push(j)
    }
    if n - sizes[3] < n / 4 {
        return
    }
    stride := int(piece.index_size)
    plan := AspectPlan{source: source}
    first := b.pieces.len
    trims := int[5]{0, bands[0].len, bands[4].len, sizes[5], sizes[1]}
    for k in 0..9 {
        x := 1 - k % 3
        z := 3 * (1 - k / 3)
        skip := (x == 0 ? 0 : sizes[3 + x]) + (z == 0 ? 0 : sizes[3 + z])
        if k == 4 {
            if math.max(trims[3], trims[4]) < n / 8 {
                continue
            }
        } else if skip < n / 8 || skip == n {
            continue
        }
        total := (n - skip) * 3 * stride
        if b.indices.len + total > 4294967295 {
            continue
        }
        offset := b.indices.len
        for slot, trim in &trims {
            if slot == 0 && k == 4 || slot > 0 && (trim < 6 || trim + skip >= n) {
                continue
            }
            // Use the ordinary half-height range when it already removes
            // this entire direction. Each table entry owns a distinct handle.
            if slot > 2 && trim == trims[slot - 2] {
                continue
            }
            cut := slot == 1 || slot == 3 ? trim : 0
            view_piece := piece
            view_piece.index_offset = u32(offset + cut * 3 * stride)
            view_piece.count = u32((n - skip - trim) * 3)
            view_piece.range = true
            plan.children[k + slot * 9] = b.pieces.len
            b.pieces.push(view_piece)
        }
        b.indices.reserve(offset + total)
        for group in &bands {
            for j in &group {
                id := labels[j]
                if id != 0 && (id == x || id == z) {
                    continue
                }
                start := int(piece.index_offset) + j * 3 * stride
                for i in start..start + 3 * stride {
                    byte := b.indices[i]
                    b.indices.push(byte)
                }
            }
        }
    }
    if b.pieces.len > first {
        b.aspects.push(plan)
    }
}

file fun region(v, lo, hi: f32) -> int {
    // Leave a margin for matrix rounding at grazing incidence.
    pad := 0.012 + (math.abs(hi) + math.abs(lo)) * 0.00001
    return v > hi + pad ? 2 : v < lo - pad ? 0 : 1
}

fun seen_from(r: &Renderer, q: &Queued, mesh: Mesh) -> Mesh {
    m := &r.meshes[mesh]
    if !r.aspects.has(m.aspects) || q.two_sided || q.transparent || q.reflected || q.displaced ||
    !q.visible || r.camera.fov <= 0 || m.fallback != (Mesh{}) {
        return mesh
    }
    // Transform the eye, not each triangle, to the mesh's local frame.
    // Negative and singular transforms take the ordinary GPU route.
    i := &q.instance
    x := vec3{i.m0.x, i.m1.x, i.m2.x}
    y := vec3{i.m0.y, i.m1.y, i.m2.y}
    z := vec3{i.m0.z, i.m1.z, i.m2.z}
    nx := math.cross(y, z)
    det := math.dot(nx, x)
    if !(det > 0.0000001) {
        return mesh
    }
    eye := r.camera.eye - vec3{i.m0.w, i.m1.w, i.m2.w}
    a := region(math.dot(nx, eye) / det, m.lo.x, m.hi.x)
    b := region(math.dot(math.cross(x, y), eye) / det, m.lo.z, m.hi.z)
    h := math.dot(math.cross(z, x), eye) / det
    mid := m.lo.y * 0.5 + m.hi.y * 0.5
    height := region(h, m.lo.y, m.hi.y)
    half := region(h, mid, mid)
    slot := a + 3 * b
    views := &r.aspects[m.aspects]
    if views.child[slot] == (Mesh{}) {
        slot = 4
    }
    if height != 1 {
        full := views.child[slot + (height == 0 ? 27 : 36)]
        if full != (Mesh{}) {
            return full
        }
    }
    if half != 1 {
        cap := views.child[slot + (half == 0 ? 9 : 18)]
        if cap != (Mesh{}) {
            return cap
        }
    }
    alt := views.child[slot]
    return alt != (Mesh{}) ? alt : mesh
}
