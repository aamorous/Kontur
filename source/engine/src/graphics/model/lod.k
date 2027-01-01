// Load-time vertex clustering from the original model.odin. Hard normal
// directions remain separate; no simplification or allocation in draw().
package model

import "std:math"

struct Cluster {
    pos, normal: vec3
    uv: vec2
    count, occlusion: f32
}

fun normal_bucket(n: &vec3) -> u64 {
    x: u64 = n.x > 0.38 ? 2 : n.x < -0.38 ? 0 : 1
    y: u64 = n.y > 0.38 ? 2 : n.y < -0.38 ? 0 : 1
    z: u64 = n.z > 0.38 ? 2 : n.z < -0.38 ? 0 : 1
    return x + 3 * y + 9 * z
}

// At less than 18 pixels, preserve the six principal directions but
// stop splitting every rounded bevel into more normal buckets.
fun major_axis(n: &vec3) -> u64 {
    x, y, z := math.abs(n.x), math.abs(n.y), math.abs(n.z)
    if x >= y && x >= z {
        return n.x < 0 ? 1 : 0
    }
    if y >= z {
        return n.y < 0 ? 3 : 2
    }
    return n.z < 0 ? 5 : 4
}

fun cluster(vertices: &list[Vertex], indices: &list[u32], lo, hi: &vec3, grid: f32, palette_tiles: int = 0, articulated: bool = false, limit: int = -1) -> Geometry {
    out: Geometry
    extent := hi - lo
    cell := math.max(extent.x, math.max(extent.y, extent.z)) / grid
    if cell <= 0 || !finite(extent) {
        return out
    }
    clusters: map[u64, u32]
    clusters.reserve(math.min(32768, vertices.len))
    remap: list[u32]
    remap.reserve(vertices.len)
    for v in &vertices {
        p := (v.pos - lo) / cell
        direction := articulated && grid <= 10 ? major_axis(v.normal) : normal_bucket(v.normal)
        key := u64(math.clamp(int(p.x), 0, 1023)) | (u64(math.clamp(int(p.y), 0, 1023)) << 10) | (u64(math.clamp(int(p.z), 0, 1023)) << 20) | (direction << 30)
        // Palette UVs address discrete paint chips. Averaging coordinates
        // across two swatches would sample an unrelated third material.
        if palette_tiles > 0 {
            tiles := f32(palette_tiles)
            col := u64(math.clamp(int(math.floor(v.uv.x * tiles)), 0, palette_tiles - 1))
            row := u64(math.clamp(int(math.floor(math.abs(v.uv.y) * tiles)), 0, palette_tiles - 1))
            key = key | (col << 35) | (row << 47)
            // A negative V denotes an explicit chart within the same chip.
            if v.uv.y < 0 {
                key |= u64(1) << 63
            }
        }
        id := clusters.get(key) or u32(clusters.len)
        if int(id) == clusters.len {
            clusters[key] = id
        }
        remap.push(id)
    }
    // Indices alone determine whether this candidate fits the budget.
    // Delay the vertex sums and normalisation until the mesh is accepted.
    out.indices.reserve(limit < 0 ? indices.len : math.min(indices.len, limit * 3))
    for t in 0..indices.len / 3 {
        a, b, c := remap[int(indices[t * 3])], remap[int(indices[t * 3 + 1])], remap[int(indices[t * 3 + 2])]
        if a == b || b == c || a == c {
            continue
        }
        if limit >= 0 && out.indices.len >= limit * 3 {
            return {}
        }
        out.indices.push(a)
        out.indices.push(b)
        out.indices.push(c)
    }
    acc: list[Cluster]
    acc.reserve(clusters.len)
    for _ in 0..clusters.len {
        acc.push({})
    }
    for i, v in &vertices {
        a := *acc[int(remap[i])]
        a.pos += v.pos
        a.normal += v.normal
        a.uv += v.uv
        a.occlusion += math.clamp(v.occlusion, f32(0), f32(1))
        a.count += 1
    }
    out.vertices.reserve(acc.len)
    for a in &acc {
        out.vertices.push({pos: a.pos / a.count, normal: normalized(a.normal), uv: a.uv / a.count, occlusion: a.occlusion / a.count})
    }
    return out
}

pub fun simplify(vertices: &list[Vertex], indices: &list[u32], grid: f32, palette_tiles: int = 0) -> Geometry or string {
    if palette_tiles < 0 || palette_tiles > 4096 {
        return fail "model.simplify: размер палитры от 0 до 4096"
    }
    if !(grid >= 1 && grid <= 1024) || vertices.len == 0 || indices.len % 3 != 0 {
        return fail "model.simplify: непустые вершины, полные треугольники, grid от 1 до 1024"
    }
    lo: vec3 = {3.402823466e38, 3.402823466e38, 3.402823466e38}
    hi := -lo
    for v in &vertices {
        if !finite(v.pos) || !finite(v.normal) || !(math.abs(v.uv.x) <= 65504 && math.abs(v.uv.y) <= 65504) {
            return fail "model.simplify: координаты должны быть конечными; UV помещаться в f16"
        }
        lo = {math.min(lo.x, v.pos.x), math.min(lo.y, v.pos.y), math.min(lo.z, v.pos.z)}
        hi = {math.max(hi.x, v.pos.x), math.max(hi.y, v.pos.y), math.max(hi.z, v.pos.z)}
    }
    for index in &indices {
        if u64(index) >= u64(vertices.len) {
            return fail "model.simplify: индекс вне вершин"
        }
    }
    out := cluster(vertices, indices, lo, hi, grid, palette_tiles)
    for v in &out.vertices {
        if !finite(v.pos) || !finite(v.normal) || !(math.abs(v.uv.x) <= 65504 && math.abs(v.uv.y) <= 65504) {
            return fail "model.simplify: сумма координат кластера не помещается в f32"
        }
    }
    return ok out
}
