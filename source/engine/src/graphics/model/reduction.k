package model

import "std:math"

// Collapse positions, not paint. Cabinet work and carved figures are
// often built from hundreds of closed pieces. Their independent UV,
// smoothing and palette seams must not pin every vertex in place.
struct Knot {
    sum: vec3
    weight: f32
}

struct Facet {
    start: int
    area: f32
}

// Use the cyclic order of the corners. The back of a thin double sided
// surface still needs its own winding and may have a different material.
file fun facet_id(a, b, c: u64) -> u64 {
    if b < a && b < c {
        return (b << 42) | (c << 21) | a
    }
    if c < a {
        return (c << 42) | (a << 21) | b
    }
    return (a << 42) | (b << 21) | c
}

pub struct MeshIsland {
    pub lo, hi: vec3
    pub area: f32
}

pub struct MeshIslands {
    pub piece: list[int]
    pub bounds: list[MeshIsland]
}

// Map each original vertex to a connected component, welding positions
// across UV and normal seams. Coordinates stay in the supplied frame.
pub fun mesh_islands(g: &Geometry) -> MeshIslands or string {
    study := measure_carving(g, true, false)?
    if study.span == 0 {
        return fail "model.mesh_islands: все вершины совпадают"
    }
    return ok study.joined.take()
}

// All reductions of one source share its bounds, connectivity and source
// triangle areas. Cell membership, weights and paint remain per scale.
struct CarvingStudy {
    origin: vec3
    span: f32
    joined: MeshIslands
    areas: list[f32]
}

file fun ancestor(ids: *list[int], i: int) -> int {
    for ids[i] != i {
        ids[i] = ids[ids[i]]
        i = ids[i]
    }
    return i
}

// Weld shared positions across seams, then identify connected shells.
// A log cannot pull a corner of the roof towards itself. Nor can the
// dark underside of the roof close the bright surface above it.
file fun joinery(g: &Geometry, origin: vec3, size: f32, areas: &list[f32]) -> MeshIslands {
    result: MeshIslands
    parents: list[int]
    known: map[u64, int]
    parents.reserve(g.vertices.len)
    known.reserve(math.min(g.vertices.len, 32768))
    for i, v in &g.vertices {
        p := ((v.pos - origin) / size) * 1048576
        key := u64(p.x + 0.5) | (u64(p.y + 0.5) << 21) | (u64(p.z + 0.5) << 42)
        k := known.get(key) or i
        if k == i {
            known[key] = i
        }
        parents.push(k)
    }
    for j in 0..g.indices.len / 3 {
        i := j * 3
        a, b, c := int(g.indices[i]), int(g.indices[i + 1]), int(g.indices[i + 2])
        x, y, z := ancestor(*parents, a), ancestor(*parents, b), ancestor(*parents, c)
        first := math.min(x, math.min(y, z))
        parents[x] = first
        parents[y] = first
        parents[z] = first
    }
    result.piece.reserve(parents.len)
    for i, v in &g.vertices {
        k := ancestor(*parents, i)
        if k == i {
            result.piece.push(result.bounds.len)
            result.bounds.push({lo: v.pos, hi: v.pos})
        } else {
            id := result.piece[k]
            result.piece.push(id)
        }
        island := *result.bounds[result.piece[i]]
        island.lo = {math.min(island.lo.x, v.pos.x), math.min(island.lo.y, v.pos.y), math.min(island.lo.z, v.pos.z)}
        island.hi = {math.max(island.hi.x, v.pos.x), math.max(island.hi.y, v.pos.y), math.max(island.hi.z, v.pos.z)}
    }
    for j, area in &areas {
        a := int(g.indices[j * 3])
        result.bounds[result.piece[a]].area += area * 0.5
    }
    return result
}

file fun cell_axis(off, extent, cuts: f32) -> u64 {
    if extent <= 0 {
        return 0
    }
    return u64(off / extent * cuts + 0.5)
}

file fun axis_count(extent, step: f32) -> f32 = math.max(f32(1), math.floor(extent / step + 0.5))

file fun measure_carving(g: &Geometry, separate, multiple: bool) -> CarvingStudy or string {
    if g.vertices.len == 0 || g.indices.len % 3 != 0 || g.vertices.len >= 2097152 {
        return fail "model.reduce_carving: проверьте размер сетки и шаг"
    }
    lo, hi := g.vertices[0].pos, g.vertices[0].pos
    for v in &g.vertices {
        if !finite(v.pos) {
            return fail "model.reduce_carving: неконечная координата"
        }
        lo = {math.min(lo.x, v.pos.x), math.min(lo.y, v.pos.y), math.min(lo.z, v.pos.z)}
        hi = {math.max(hi.x, v.pos.x), math.max(hi.y, v.pos.y), math.max(hi.z, v.pos.z)}
    }
    span := hi - lo
    study := CarvingStudy{origin: lo, span: math.max(span.x, math.max(span.y, span.z))}
    if !(study.span < 3.4e38) {
        return fail "model.reduce_carving: переполнение координаты"
    }
    if separate || multiple {
        study.areas.reserve(g.indices.len / 3)
    }
    for t in 0..g.indices.len / 3 {
        i := t * 3
        x, y, z := int(g.indices[i]), int(g.indices[i + 1]), int(g.indices[i + 2])
        if x >= g.vertices.len || y >= g.vertices.len || z >= g.vertices.len || x < 0 || y < 0 || z < 0 {
            return fail "model.reduce_carving: индекс вне вершин"
        }
        if separate || multiple {
            p := g.vertices[x].pos
            study.areas.push(math.length(math.cross(g.vertices[y].pos - p, g.vertices[z].pos - p)))
        }
    }
    if separate && study.span > 0 {
        study.joined = joinery(g, lo, study.span, study.areas)
    }
    return ok study
}

pub fun carving_scales(g: &Geometry, divisions: &list[int], separate: bool = false) -> list[Geometry] or string {
    out: list[Geometry]
    if divisions.len == 0 {
        return ok out
    }
    for n in &divisions {
        if n < 1 || n > 1024 {
            return fail "model.reduce_carving: проверьте размер сетки и шаг"
        }
    }
    study := measure_carving(g, separate, divisions.len > 1)?
    for n in &divisions {
        out.push(reduced(g, n, &study)?)
    }
    return ok out
}

// Opt in for opaque generated props. Pack the useful scales with the
// source. They are owned by one root, like automatic LODs. A protected
// opening, moving seam or cutout sheet should supply its own proxy.
pub fun append_carving(builder: *MeshBuilder, g: &Geometry, middle, far: int, importance: f32 = 1, separate: bool = true) -> void or string {
    if middle <= far || middle > 1024 || far < 1 || !(importance > 0 && importance <= 1024) {
        return fail "model.append_carving: неверный шаг или вес"
    }
    if g.indices.len < 144 * 3 {
        return append(*builder, g.vertices, g.indices, lods: false)
    }
    scales := carving_scales(g, {middle, far}, separate)?
    first := builder.pieces.len
    append_piece(*builder, g.vertices, g.indices)?
    levels: int[2] = {-1, -1}
    limit := g.indices.len
    for i, scale in &scales {
        if scale.indices.len < 6 || scale.indices.len * 5 >= limit * 4 {
            continue
        }
        next := builder.pieces.len
        switch append_piece(*builder, scale.vertices, scale.indices) {
        case ok:
            levels[i] = next
            limit = scale.indices.len
        case fail:
            continue
        }
    }
    builder.pieces[first].importance = importance
    builder.roots.push(first)
    builder.lods.push(levels)
    return ok
}

// keep_largest opts into separate shells and limits the area cutoff to
// the largest connected shell. Useful for open frames or sparse details
// whose single main component would otherwise be filtered out entirely.
pub fun reduce_carving(g: &Geometry, divisions: int, separate: bool = false, keep_largest: bool = false) -> Geometry or string {
    if divisions < 1 || divisions > 1024 {
        return fail "model.reduce_carving: проверьте размер сетки и шаг"
    }
    study := measure_carving(g, separate || keep_largest, false)?
    return reduced(g, divisions, &study, keep_largest)
}

// For opaque, flat-colour or palette meshes. Sharp normals, paint chip
// coordinates and occlusion still come from each original surface. Area
// weighting keeps a thin decorative trim from pulling an entire roof
// towards its edge. A tiny part may disappear; never use for fitted ends.
file fun reduced(g: &Geometry, divisions: int, study: &CarvingStudy, keep_largest: bool = false) -> Geometry or string {
    side := study.span / f32(divisions)
    if !(side > 0 && side < 3.4e38) {
        return ok Geometry{}
    }
    groups: map[u64, int]
    knots: list[Knot]
    cells: list[int]
    groups.reserve(math.min(32768, g.vertices.len))
    cells.reserve(g.vertices.len)
    joined := &study.joined
    cuts: list[vec3]
    cuts.reserve(joined.bounds.len)
    largest := f32(0)
    for bounds in &joined.bounds {
        largest = math.max(largest, bounds.area)
        d := bounds.hi - bounds.lo
        cuts.push({axis_count(d.x, side), axis_count(d.y, side), axis_count(d.z, side)})
    }
    cutoff := side * side * 1.14
    if keep_largest {
        // Allow equal pieces on opposite sides to survive rounding.
        cutoff = math.min(cutoff, largest * 0.999)
    }
    for i, v in &g.vertices {
        key: u64
        if joined.piece.len > 0 {
            piece := joined.piece[i]
            bounds := &joined.bounds[piece]
            if bounds.area < cutoff {
                cells.push(-1)
                continue
            }
            p, d := v.pos - bounds.lo, bounds.hi - bounds.lo
            n := cuts[piece]
            key = cell_axis(p.x, d.x, n.x) | (cell_axis(p.y, d.y, n.y) << 11) | (cell_axis(p.z, d.z, n.z) << 22) | (u64(piece) << 33)
        } else {
            p := (v.pos - study.origin) / side
            key = u64(p.x + 0.5) | (u64(p.y + 0.5) << 11) | (u64(p.z + 0.5) << 22)
        }
        k := groups.get(key) or knots.len
        if k == knots.len {
            groups[key] = k
            knots.push({})
        }
        cells.push(k)
    }
    used: map[u64, int]
    kept: list[Facet]
    used.reserve(math.min(32768, g.indices.len / 3))
    for t in 0..g.indices.len / 3 {
        i := t * 3
        x, y, z := int(g.indices[i]), int(g.indices[i + 1]), int(g.indices[i + 2])
        a, b, c := cells[x], cells[y], cells[z]
        if a < 0 || b < 0 || c < 0 || a == b || a == c || b == c {
            continue
        }
        u, v, w := g.vertices[x].pos, g.vertices[y].pos, g.vertices[z].pos
        area := study.areas.len > 0 ? study.areas[t] : math.length(math.cross(v - u, w - u))
        if !(area > 0 && area < 3.4e38) {
            continue
        }
        knots[a].sum += u * area
        knots[b].sum += v * area
        knots[c].sum += w * area
        knots[a].weight += area
        knots[b].weight += area
        knots[c].weight += area
        key := facet_id(u64(a), u64(b), u64(c))
        if old := used.get(key) {
            if kept[old].area < area {
                kept[old] = {start: i, area: area}
            }
        } else {
            used[key] = kept.len
            kept.push({start: i, area: area})
        }
    }
    out: Geometry
    remap: list[int]
    remap.reserve(cells.len)
    for _ in 0..cells.len {
        remap.push(-1)
    }
    out.indices.reserve(kept.len * 3)
    out.vertices.reserve(math.min(g.vertices.len, kept.len * 3))
    for f in &kept {
        for j in f.start..f.start + 3 {
            original := int(g.indices[j])
            if remap[original] < 0 {
                v := g.vertices[original]
                k := knots[cells[original]]
                v.pos = k.sum / k.weight
                if !finite(v.pos) {
                    return fail "model.reduce_carving: переполнение координаты"
                }
                remap[original] = out.vertices.len
                out.vertices.push(v)
            }
            out.indices.push(u32(remap[original]))
        }
    }
    return ok out
}
