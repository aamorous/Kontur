// Spatially ordered triangle lists can share a single immutable index
// buffer. Preserve all triangle IDs and the authored order. No work is
// scheduled for ordinary meshes or for the shadow, mirror and lens views.
package model

import "std:math"
import "engine:internal/gfx"

struct Meshlets {
    boxes, nodes: list[gfx.MeshletBounds]
    offsets: int[6]
    depth, step: int
    gpu: bool
}

// Input has already passed append's finite-vertex and index checks.
fun meshlet_bounds(vertices: &list[Vertex], indices: &list[u32], step: int) -> list[gfx.MeshletBounds] {
    boxes: list[gfx.MeshletBounds]
    boxes.reserve((indices.len + step - 1) / step)
    first := 0
    for first < indices.len {
        last := math.min(indices.len, first + step)
        lo := vertices[int(indices[first])].pos
        hi := lo
        for j in first + 1..last {
            p := vertices[int(indices[j])].pos
            for a in 0..3 {
                lo[a] = math.min(lo[a], p[a])
                hi[a] = math.max(hi[a], p[a])
            }
        }
        center := lo * 0.5 + hi * 0.5
        half: vec3
        for a in 0..3 {
            // Round outwards, including on large maps far from the origin.
            half[a] = math.max(hi[a] - center[a], center[a] - lo[a]) + math.abs(center[a]) * 0.000002
        }
        if !finite(center) || !finite(half) {
            return {}
        }
        boxes.push({center: {center.x, center.y, center.z, 1}, extent: {half.x, half.y, half.z, 0}})
        first = last
    }
    return boxes
}

// Eight consecutive children share a parent. Nodes are packed bottom-up
// at upload. 65,535 leaves need at most six levels and about 1/7 extra
// bounds. No sorting, permutations or allocations in the draw loop.
fun meshlet_tree(plan: *Meshlets) {
    count := plan.boxes.len
    if count < 32 || count > 65535 || plan.depth != 0 {
        return
    }
    plan.nodes.reserve(count / 7 + 7)
    base := 0
    for count > 1 {
        next := plan.nodes.len
        plan.offsets[plan.depth] = next
        first := 0
        for first < count {
            last := math.min(count, first + 8)
            lo, hi: vec3
            for child in first..last {
                b := plan.depth == 0 ? plan.boxes[child] : plan.nodes[base + child]
                for axis in 0..3 {
                    l := b.center[axis] - b.extent[axis]
                    h := b.center[axis] + b.extent[axis]
                    lo[axis] = child == first ? l : math.min(lo[axis], l)
                    hi[axis] = child == first ? h : math.max(hi[axis], h)
                }
            }
            mid := lo * 0.5 + hi * 0.5
            half: vec3
            for axis in 0..3 {
                h := math.max(hi[axis] - mid[axis], mid[axis] - lo[axis])
                // Expand both for cancellation at distant origins and for
                // rounding during the transform of a parent support point.
                half[axis] = h + (math.abs(mid[axis]) + h) * 0.000004
            }
            if !finite(mid) || !finite(half) {
                plan.nodes.clear()
                plan.depth = 0
                return
            }
            plan.nodes.push({center: {mid.x, mid.y, mid.z, 1}, extent: {half.x, half.y, half.z, 0}})
            first = last
        }
        base = next
        count = plan.nodes.len - next
        plan.depth += 1
    }
}

// Group consecutive faces at upload. Model.draw, submesh and free keep the
// ordinary Mesh contract. Small or unsupported batches use CPU range culling.
pub fun meshlets(r: *Renderer, vertices: &list[Vertex], indices: &list[u32], triangles: int = 128, gpu: bool = true) -> Mesh or string {
    if triangles < 16 || triangles > 1024 {
        return fail "model.meshlets: в группе должно быть от 16 до 1024 треугольников"
    }
    step := triangles * 3
    if indices.len > step * 65535 {
        return fail "model.meshlets: больше 65535 групп, увеличьте размер группы или разделите сетку"
    }
    builder: MeshBuilder
    append(*builder, vertices, indices, lods: false)?
    plan: Meshlets
    if indices.len > step {
        plan.step = step
        plan.boxes = meshlet_bounds(vertices, indices, step)
        meshlet_tree(*plan)
    }
    return upload_meshlets(*r, &builder, plan.take(), gpu)
}

fun upload_meshlets(r: *Renderer, builder: &MeshBuilder, plan: Meshlets, gpu: bool) -> Mesh or string {
    roots := upload(*r, builder)?
    root := roots[0]
    if plan.boxes.len != 0 {
        item := r.meshes[root]
        plan.gpu = gpu && plan.boxes.len >= 32 && gfx.prepare_meshlets(r.gpu, item.indices, item.index_size, u32(plan.step), plan.boxes)
        r.meshes[root].meshlets = r.meshlet_plans.add(plan.take())
    }
    return ok root
}

// Pull the planes into object space once instead of transforming six
// support points on the CPU for every cluster. Scale may be nonuniform.
fun meshlet_planes(m: &Matrix, i: &Instance) -> gfx.ClipPlanes {
    world: vec4[6] = {m.w + m.x, m.w - m.x, m.w + m.y, m.w - m.y, m.z, m.w - m.z}
    clip: gfx.ClipPlanes
    for j, p in &world {
        local := i.m0 * p.x + i.m1 * p.y + i.m2 * p.z
        margin := (math.abs(i.m0.w * p.x) + math.abs(i.m1.w * p.y) + math.abs(i.m2.w * p.z) + math.abs(p.w)) * 0.000002
        local.w += p.w + margin
        clip.plane[j] = local
        clip.reach[j] = {math.abs(local.x), math.abs(local.y), math.abs(local.z), 0}
    }
    return clip
}

file fun meshlet_visible(r: &Renderer, i: &Instance, box: &gfx.MeshletBounds) -> bool {
    c := transformed(box.center.xyz, i)
    return visible(r.matrix, c, box.extent.xyz, i) && (r.cover.len == 0 || !covered(r, c, box.extent.xyz, i))
}

// Walk the same tree from either end. Reject parents only by the frustum.
// Screen-space depth/coverage tests still run on individual leaf boxes.
file fun meshlet_edge(r: &Renderer, i: &Instance, plan: &Meshlets, layer, node: int, reverse: bool) -> int {
    if layer == 0 {
        return meshlet_visible(r, i, plan.boxes[node]) ? node : -1
    }
    index := plan.offsets[layer - 1] + node
    b := plan.nodes[index]
    if !visible(r.matrix, transformed(b.center.xyz, i), b.extent.xyz, i) {
        return -1
    }
    count := layer == 1 ? plan.boxes.len : plan.offsets[layer - 1] - plan.offsets[layer - 2]
    first := node * 8
    end := math.min(count, first + 8)
    for j in first..end {
        child := reverse ? end - 1 - (j - first) : j
        hit := meshlet_edge(r, i, plan, layer - 1, child, reverse)
        if hit >= 0 {
            return hit
        }
    }
    return -1
}

// The portable path trims both ends but never fragments an existing draw.
// A visible gap can cost extra vertices, never a missing triangle or an
// extra command when an application already filled the frame arena.
fun meshlet_range(r: &Renderer, i: &Instance, plan: &Meshlets, count: int) -> int, int {
    start := 0
    end := plan.boxes.len
    if plan.depth > 0 {
        if !meshlet_visible(r, i, plan.boxes[0]) {
            start = meshlet_edge(r, i, plan, plan.depth, 0, false)
            if start < 0 {
                return count, 0
            }
        }
        if end > start + 1 && !meshlet_visible(r, i, plan.boxes[end - 1]) {
            end = meshlet_edge(r, i, plan, plan.depth, 0, true) + 1
        }
    } else {
        for start < end && !meshlet_visible(r, i, plan.boxes[start]) {
            start += 1
        }
        for end > start + 1 && !meshlet_visible(r, i, plan.boxes[end - 1]) {
            end -= 1
        }
    }
    first := math.min(count, start * plan.step)
    return first, math.min(count, end * plan.step) - first
}
