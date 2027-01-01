// Static geometry is baked explicitly at loading or after an edit. draw_batch
// never discovers/rebuilds geometry in a frame. Repeated meshes stay instanced.
package model

import "std:math"
import "engine:internal/gfx"

pub struct Placement {
    pub geometry: int
    pub transform: Transform
    pub color: vec4
    pub texture: gfx.Texture
    pub uv_rect: vec4
    pub dynamic: bool
}

pub struct BatchDraw {
    pub mesh: Mesh
    pub color: vec4
    pub texture: gfx.Texture
    pub uv_rect: vec4
}

pub struct Batch {
    pub draws: list[BatchDraw]
    pub members: list[bool]
    pub parts: int
}

struct GroupKey {
    cell: vec3
    color, uv_rect: vec4
    texture: gfx.Texture
}

struct Group {
    key: GroupKey
    members: list[int]
}

// The map is only an index. Keep first occurrence and member order in the
// lists so material order and chunk boundaries never depend on hash order.
fun groups(placements: &list[Placement], candidates: &list[int], centers: &list[vec3], cell: f32, limit: int) -> list[Group] {
    out: list[Group]
    by_key: map[GroupKey, int]
    last := -1
    for index in &candidates {
        p := &placements[index]
        c := centers[index] / cell
        key: GroupKey = {cell: {math.floor(c.x), math.floor(c.y), math.floor(c.z)}, color: p.color, uv_rect: p.uv_rect, texture: p.texture}
        if last < 0 || out[last].key != key {
            last = by_key.get(key) or -1
        }
        if last < 0 {
            // Group count can only grow, so a failed finer grid is final.
            if out.len >= limit {
                return {}
            }
            last = out.len
            by_key[key] = last
            out.push({key: key})
        }
        out[last].members.push(index)
    }
    return out
}

fun baked_vertex(v: &Vertex, matrix: &Instance) -> Vertex {
    n := v.normal
    result := v
    result.pos = transformed(v.pos, matrix)
    result.normal = normalized({dot(matrix.n0.xyz, n), dot(matrix.n1.xyz, n), dot(matrix.n2.xyz, n)})
    return result
}

pub fun bake(r: *Renderer, geometries: &list[Geometry], placements: &list[Placement]) -> Batch or string {
    out: Batch
    uses: list[int]
    centers: list[vec3]
    candidates: list[int]
    uses.reserve(geometries.len)
    out.members.reserve(placements.len)
    centers.reserve(placements.len)
    for _ in &geometries {
        uses.push(0)
    }
    for p in &placements {
        if p.geometry < 0 || p.geometry >= geometries.len || !finite(p.transform.position) || !finite(p.transform.rotation) || !finite(p.transform.scale) || p.transform.scale.x == 0 || p.transform.scale.y == 0 || p.transform.scale.z == 0 {
            return fail "model.bake: неверная геометрия или преобразование"
        }
        uses[p.geometry] += 1
        out.members.push(false)
        centers.push(p.transform.position)
    }
    lo: vec3 = {3.402823466e38, 3.402823466e38, 3.402823466e38}
    hi := -lo
    for index, p in &placements {
        source := &geometries[p.geometry]
        if p.dynamic || p.color.w < 0.999 || source.vertices.len == 0 || source.vertices.len > 4096 || uses[p.geometry] > 4 {
            continue
        }
        a: vec3 = {3.402823466e38, 3.402823466e38, 3.402823466e38}
        b := -a
        for v in &source.vertices {
            a = {math.min(a.x, v.pos.x), math.min(a.y, v.pos.y), math.min(a.z, v.pos.z)}
            b = {math.max(b.x, v.pos.x), math.max(b.y, v.pos.y), math.max(b.z, v.pos.z)}
        }
        center := transformed((a + b) / 2, instance(p.transform, p.color, p.uv_rect))
        centers[index] = center
        candidates.push(index)
        lo = {math.min(lo.x, center.x), math.min(lo.y, center.y), math.min(lo.z, center.z)}
        hi = {math.max(hi.x, center.x), math.max(hi.y, center.y), math.max(hi.z, center.z)}
    }
    if candidates.len < 6 {
        return ok out
    }
    extent := hi - lo
    cell := math.pow(f32(2), math.ceil(math.log2(math.max(math.max(extent.x, extent.y), math.max(extent.z, f32(0.001))))))
    selected: list[Group]
    limit := candidates.len / 48
    if limit > 0 && lo != hi {
        for _ in 0..8 {
            smaller := groups(placements, &candidates, &centers, cell / 2, limit)
            if smaller.len == 0 {
                break
            }
            cell /= 2
            selected = smaller
        }
    }
    if selected.len == 0 {
        selected = groups(placements, &candidates, &centers, cell, candidates.len)
    }
    builder: MeshBuilder
    for group in &selected {
        from := 0
        for from < group.members.len {
            to, count, indices := from, 0, 0
            for to < group.members.len {
                size := geometries[placements[group.members[to]].geometry].vertices.len
                if to > from && count + size > 200000 {
                    break
                }
                count += size
                indices += geometries[placements[group.members[to]].geometry].indices.len
                to += 1
            }
            if to - from >= 6 {
                combined: Geometry
                combined.vertices.reserve(count)
                combined.indices.reserve(indices)
                for member in from..to {
                    index := group.members[member]
                    p := placements[index]
                    source := &geometries[p.geometry]
                    matrix := instance(p.transform, p.color, p.uv_rect)
                    base := u32(combined.vertices.len)
                    for v in &source.vertices {
                        combined.vertices.push(baked_vertex(v, matrix))
                    }
                    for vertex in &source.indices {
                        if u64(vertex) >= u64(source.vertices.len) {
                            return fail "model.bake: индекс вне вершин"
                        }
                        combined.indices.push(base + vertex)
                    }
                    out.members[index] = true
                    out.parts += 1
                }
                append(*builder, combined.vertices, combined.indices)?
                out.draws.push({color: group.key.color, texture: group.key.texture, uv_rect: group.key.uv_rect})
            }
            from = to
        }
    }
    if out.draws.len > 0 {
        uploaded := upload(*r, &builder)?
        for i, mesh in &uploaded {
            out.draws[i].mesh = mesh
        }
    }
    return ok out
}

pub fun free_batch(r: *Renderer, batch: *Batch) -> void or string {
    // A failed release must leave the complete batch available for retry.
    for draw in &batch.draws {
        can_release_mesh(&r, draw.mesh)?
    }
    for draw in &batch.draws {
        release_idle_mesh(*r, draw.mesh)?
    }
    batch = {}
    return ok
}

pub fun draw_batch(r: *Renderer, batch: &Batch) -> void or string {
    for item in &batch.draws {
        draw(*r, item.mesh, identity(), item.color, item.texture, item.uv_rect)?
    }
    r.stats.merged += batch.parts
    r.stats.chunks += batch.draws.len
    return ok
}
