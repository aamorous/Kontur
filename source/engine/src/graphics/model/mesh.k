package model

import "std:math"
import "engine:internal/gfx"

// Pack a loaded assembly once. All its mesh handles share two immutable GPU
// buffers instead of consuming two resource-pool entries per CAD part.
pub struct MeshBuilder {
    vertices: list[PackedVertex]
    indices: list[u8]
    pieces: list[MeshData]
    roots: list[int]
    lods: list[int[2]]
    aspects: list[AspectPlan]
}

file fun validate_vertices(vertices: &list[Vertex]) -> void or string {
    // Validate before changing the builder, so a failed append is atomic.
    for v in &vertices {
        if !finite(v.pos) || !finite(v.normal) || !(math.abs(v.uv.x) <= 65504 && math.abs(v.uv.y) <= 65504) {
            return fail "model.mesh: координаты должны быть конечными; UV помещаться в f16"
        }
    }
    return ok
}

file fun pack_vertices(builder: *MeshBuilder, vertices: &list[Vertex], piece: *MeshData) {
    builder.vertices.reserve(builder.vertices.len + vertices.len)
    for v in &vertices {
        n := normalized(v.normal)
        builder.vertices.push({pos: v.pos, normal: {packed_normal(n.x), packed_normal(n.y), packed_normal(n.z), packed_occlusion(v.occlusion)}, uv: {f16(v.uv.x), f16(v.uv.y)}})
        piece.lo = {math.min(piece.lo.x, v.pos.x), math.min(piece.lo.y, v.pos.y), math.min(piece.lo.z, v.pos.z)}
        piece.hi = {math.max(piece.hi.x, v.pos.x), math.max(piece.hi.y, v.pos.y), math.max(piece.hi.z, v.pos.z)}
    }
    center := (piece.lo + piece.hi) / 2
    radius_squared := f32(0)
    for v in &vertices {
        distance := v.pos - center
        radius_squared = math.max(radius_squared, math.dot(distance, distance))
    }
    piece.radius = math.sqrt(radius_squared)
}

// A heightfield patch can reuse the topology of the first patch. Copy
// offsets rather than appending identical indices for every grid. Own
// vertex data, local bounds, and an independently releasable root handle.
pub fun append_variant(builder: *MeshBuilder, source: int, vertices: &list[Vertex]) -> void or string {
    if source < 0 || source >= builder.roots.len {
        return fail "model.append_variant: неизвестная сетка"
    }
    piece := builder.pieces[builder.roots[source]]
    if vertices.len != int(piece.vertex_count) {
        return fail "model.append_variant: неверное число вершин"
    }
    if builder.vertices.len + vertices.len > 214748364 {
        return fail "model.append_variant: сетка больше 4 ГБ"
    }
    validate_vertices(vertices)?
    piece.vertex_offset = u32(builder.vertices.len * size_of(PackedVertex))
    piece.lo = vertices[0].pos
    piece.hi = piece.lo
    pack_vertices(*builder, vertices, *piece)
    builder.roots.push(builder.pieces.len)
    builder.lods.push({-1, -1})
    builder.pieces.push(piece)
    return ok
}

fun append_piece(builder: *MeshBuilder, vertices: &list[Vertex], indices: &list[u32]) -> void or string {
    if vertices.len == 0 || indices.len < 3 || indices.len % 3 != 0 {
        return fail "model.mesh: нужны полные треугольники"
    }
    if builder.vertices.len + vertices.len > 214748364 || indices.len > 1073741823 {
        return fail "model.mesh: сетка больше 4 ГБ"
    }
    validate_vertices(vertices)?
    for index in &indices {
        if u64(index) >= u64(vertices.len) {
            return fail "model.mesh: индекс вне вершин"
        }
    }
    // Keep every vertex; promote to u32 before 0xffff becomes a vertex index.
    // WebGL2 always treats that u16 value as primitive restart.
    size := vertices.len <= 65535 ? 2 : 4
    padding := (size - builder.indices.len % size) % size
    if builder.indices.len + padding + indices.len * size > 4294967295 {
        return fail "model.mesh: индексы больше 4 ГБ"
    }
    piece: MeshData = {vertices: gfx.empty_buffer(), indices: gfx.empty_buffer(), vertex_offset: u32(builder.vertices.len * size_of(PackedVertex)), index_offset: u32(builder.indices.len + padding), index_size: u32(size), count: u32(indices.len), vertex_count: u32(vertices.len),
        lo: {3.402823466e38, 3.402823466e38, 3.402823466e38}, hi: {-3.402823466e38, -3.402823466e38, -3.402823466e38}}
    builder.indices.reserve(builder.indices.len + padding + indices.len * size)
    pack_vertices(*builder, vertices, *piece)
    for i in 0..padding {
        builder.indices.push(0)
    }
    for index in &indices {
        for byte in 0..size {
            builder.indices.push(u8((index >> u32(byte * 8)) & 255))
        }
    }
    builder.pieces.push(piece)
    return ok
}

// Build optional LOD copies into the same immutable GPU buffers. Callers
// supplying their own patch resolution can preserve every boundary vertex.
pub fun append(builder: *MeshBuilder, vertices: &list[Vertex], indices: &list[u32], lods: bool = true, palette_tiles: int = 0, articulated: bool = false) -> void or string {
    if palette_tiles < 0 || palette_tiles > 4096 {
        return fail "model.append: размер палитры от 0 до 4096"
    }
    first := builder.pieces.len
    append_piece(*builder, vertices, indices)?
    levels: int[2] = {-1, -1}
    triangles := indices.len / 3
    // Small articulated objects are split at every joint. A swatch is
    // constant over an entire face, so these meshes can use wider cells
    // without smearing the colours across sleeves, hair and armour.
    if lods && triangles >= (articulated ? 216 : 600) {
        lo, hi := builder.pieces[first].lo, builder.pieces[first].hi
        grids: f32[2] = {32, 12}
        if articulated {
            grids = {16, 7}
        }
        for level in 0..2 {
            budget := triangles * (articulated ? 72 : 60) / 100
            reduced := cluster(vertices, indices, lo, hi, grids[level], palette_tiles, articulated, limit: budget)
            if reduced.indices.len < 3 {
                continue
            }
            levels[level] = builder.pieces.len
            switch result_status in append_piece(*builder, reduced.vertices, reduced.indices) {
            case fail:

                // LOD is optional; its budget/precision must not reject a valid source.
                levels[level] = -1
                continue

            case ok:
            }

            triangles = reduced.indices.len / 3
        }
    }
    builder.roots.push(first)
    builder.lods.push(levels)
    return ok
}

// Store ordered opaque detail as two optional prefixes. All three levels
// share the full geometry's bounds and buffers. Counts are in triangles.
pub fun append_prefix(builder: *MeshBuilder, vertices: &list[Vertex], indices: &list[u32], middle, far: int, importance: f32 = 1, directional: bool = false) -> void or string {
    if far <= 0 || middle < far || middle > indices.len / 3 || !(importance > 0 && importance <= 1024) {
        return fail "model.append_prefix: неверный диапазон или вес"
    }
    root := builder.pieces.len
    append_piece(*builder, vertices, indices)?
    prefix_levels(*builder, root, indices.len / 3, middle, far, importance)
    if directional {
        aspect_indices(*builder, vertices, indices)
    }
    return ok
}

file fun prefix_levels(builder: *MeshBuilder, root, total, middle, far: int, importance: f32) {
    builder.pieces[root].importance = importance
    levels: int[2] = {-1, -1}
    previous := total
    for i, length in &int[2] {
        middle, far
    } {
        if length < previous {
            reduced := builder.pieces[root]
            reduced.count = u32(length * 3)
            reduced.range = true
            levels[i] = builder.pieces.len
            builder.pieces.push(reduced)
            previous = length
        }
    }
    builder.roots.push(root)
    builder.lods.push(levels)
}

// Simplified fans, strips and leaf cards may use different triangles but
// still refer to the original vertices. Keep the full bounds and one owner.
pub fun append_index_lods(builder: *MeshBuilder, vertices: &list[Vertex], indices, middle, far: &list[u32], importance: f32 = 1) -> void or string {
    if indices.len % 3 != 0 || middle.len % 3 != 0 || far.len % 3 != 0 || far.len < 3 ||
    far.len > middle.len || middle.len > indices.len || !(importance > 0 && importance <= 1024) {
        return fail "model.append_index_lods: неверные уровни"
    }
    all: list[u32]
    all.reserve(indices.len + middle.len + far.len)
    for n in &indices {
        all.push(n)
    }
    if middle.len < indices.len {
        for n in &middle {
            all.push(n)
        }
    }
    if far.len < middle.len {
        for n in &far {
            all.push(n)
        }
    }
    root := builder.pieces.len
    append_piece(*builder, vertices, &all)?
    builder.pieces[root].count = u32(indices.len)
    builder.pieces[root].importance = importance
    levels: int[2] = {-1, -1}
    first, last := indices.len, indices.len
    for i, length in &int[2] {
        middle.len, far.len
    } {
        if length < last {
            reduced := builder.pieces[root]
            reduced.index_offset += u32(first) * reduced.index_size
            reduced.count = u32(length)
            reduced.range = true
            levels[i] = builder.pieces.len
            builder.pieces.push(reduced)
            first += length
            last = length
        }
    }
    builder.roots.push(root)
    builder.lods.push(levels)
    return ok
}

file fun reverse_piece(builder: *MeshBuilder, piece: MeshData) -> MeshData {
    stride := int(piece.index_size)
    start := int(piece.index_offset)
    padding := (stride - builder.indices.len % stride) % stride
    for _ in 0..padding {
        builder.indices.push(0)
    }
    piece.index_offset = u32(builder.indices.len)
    for i in 0..int(piece.count) / 3 {
        for v in &int[3] {
            0, 2, 1
        } {
            at := start + (i * 3 + v) * stride
            for k in 0..stride {
                b := builder.indices[at + k]
                builder.indices.push(b)
            }
        }
    }
    return piece
}

file fun is_prefix(part, whole: &MeshData) -> bool = part.range && part.index_offset == whole.index_offset &&
part.vertex_offset == whole.vertex_offset && part.index_size == whole.index_size && part.count <= whole.count

// A reflection along one axis reverses winding. Reuse the vertex stream
// and bounds, flip only the triangle indices. The caller supplies the
// negative scale to draw. Prefixes share the reflected range. Levels
// with their own index order need a reflected copy of that order too.
pub fun append_reversed(builder: *MeshBuilder, source: int) -> void or string {
    if source < 0 || source >= builder.roots.len {
        return fail "model.append_reversed: неизвестная сетка"
    }
    original := builder.pieces[builder.roots[source]]
    end := builder.indices.len
    for index in &int[3] {
        builder.roots[source], builder.lods[source][0], builder.lods[source][1]
    } {
        if index < 0 {
            continue
        }
        piece := builder.pieces[index]
        if index != builder.roots[source] && is_prefix(piece, original) {
            continue
        }
        stride := int(piece.index_size)
        end += (stride - end % stride) % stride + int(piece.count) * stride
    }
    if end > 4294967295 {
        return fail "model.append_reversed: индексы больше 4 ГБ"
    }
    builder.indices.reserve(end)
    piece := reverse_piece(*builder, original)
    levels: int[2] = {-1, -1}
    root := builder.pieces.len
    builder.pieces.push(piece)
    for i in 0..2 {
        index := builder.lods[source][i]
        if index >= 0 {
            part := builder.pieces[index]
            if is_prefix(part, original) {
                part.index_offset = piece.index_offset
            } else {
                part = reverse_piece(*builder, part)
            }
            levels[i] = builder.pieces.len
            builder.pieces.push(part)
        }
    }
    builder.roots.push(root)
    builder.lods.push(levels)
    return ok
}

// Declare a second view of an existing triangle range while the packed
// stream is still on the CPU. Unlike submesh() this can recompute tight
// bounds for a small spatial region. No duplicate vertex/index data.
pub fun append_range(builder: *MeshBuilder, source, first, count: int, middle: int = 0, far: int = 0, importance: f32 = 1) -> void or string {
    if source < 0 || source >= builder.roots.len {
        return fail "model.append_range: неизвестная сетка"
    }
    piece := builder.pieces[builder.roots[source]]
    if first < 0 || count <= 0 || first > int(piece.count) / 3 || count > int(piece.count) / 3 - first {
        return fail "model.append_range: треугольники вне сетки"
    }
    if (middle != 0 || far != 0) && (far <= 0 || middle < far || middle > count || !(importance > 0 && importance <= 1024)) {
        return fail "model.append_range: неверные уровни"
    }
    piece.index_offset += u32(first * 3) * piece.index_size
    piece.count = u32(count * 3)
    piece.range = true
    stride := int(piece.index_size)
    start := int(piece.vertex_offset) / size_of(PackedVertex)
    lo, hi := piece.hi, piece.lo
    for j in 0..count * 3 {
        at := int(piece.index_offset) + j * stride
        i := int(builder.indices[at]) + int(builder.indices[at + 1]) * 256
        if stride == 4 {
            i += int(builder.indices[at + 2]) * 65536 + int(builder.indices[at + 3]) * 16777216
        }
        p := builder.vertices[start + i].pos
        lo = {math.min(lo.x, p.x), math.min(lo.y, p.y), math.min(lo.z, p.z)}
        hi = {math.max(hi.x, p.x), math.max(hi.y, p.y), math.max(hi.z, p.z)}
    }
    piece.lo = lo
    piece.hi = hi
    piece.radius = math.length(hi - lo) * 0.5
    root := builder.pieces.len
    builder.pieces.push(piece)
    if far > 0 {
        prefix_levels(*builder, root, count, middle, far, importance)
    } else {
        builder.roots.push(root)
        builder.lods.push({-1, -1})
    }
    return ok
}

pub fun upload(r: *Renderer, builder: &MeshBuilder) -> list[Mesh] or string {
    if builder.pieces.len == 0 {
        return fail "model.upload: нет сеток"
    }
    vertices := gfx.buffer(r.gpu, gfx.Stream.Vertex, builder.vertices)?
    switch result_value in gfx.buffer(r.gpu, gfx.Stream.Index, builder.indices) {
    case fail:
        failure := result_value

        _ = gfx.free_buffer(r.gpu, vertices)
        return fail failure

    case ok:
        indices := result_value

        allocation := r.allocations.add({vertices: vertices, indices: indices, references: builder.pieces.len})
        out: list[Mesh]
        out.reserve(builder.pieces.len)
        for source in &builder.pieces {
            piece := source
            piece.vertices = vertices
            piece.indices = indices
            piece.allocation = allocation
            r.serial += 1
            piece.key = r.serial
            out.push(Mesh(r.meshes.add(piece)))
        }
        roots: list[Mesh]
        roots.reserve(builder.roots.len)
        for i, root in &builder.roots {
            previous := out[root]
            weight := builder.pieces[root].importance
            for level in 0..2 {
                child := builder.lods[i][level]
                if child >= 0 {
                    r.meshes[out[root]].lod[level] = out[child]
                    if weight > 0 {
                        _ = proxy(*r, previous, out[child], weight)
                        previous = out[child]
                        weight = math.min(f32(1024), weight * 2)
                    }
                }
            }
            roots.push(out[root])
        }
        for plan in &builder.aspects {
            table: Aspects
            for j, k in &plan.children {
                if k > 0 {
                    table.child[j] = out[k]
                }
            }
            r.meshes[out[plan.source]].aspects = r.aspects.add(table)
        }
        return ok roots
    }
}

// A triangle range shares its original buffers (selection/LOD ranges need no
// GPU re-upload). Each handle independently retains that allocation.
pub fun submesh(r: *Renderer, original: &Mesh, first, count: int) -> Mesh or string {
    if !r.meshes.has(original) {
        return fail "model.submesh: устаревшая или чужая ручка"
    }
    piece := r.meshes[original]
    piece.lod = {}
    piece.aspects = {}
    piece.meshlets = {}
    piece.fallback = {}
    piece.importance = 0
    if first < 0 || count <= 0 || first > int(piece.count) / 3 || count > int(piece.count) / 3 - first {
        return fail "model.submesh: треугольники вне сетки"
    }
    piece.index_offset += u32(first * 3) * piece.index_size
    piece.count = u32(count * 3)
    piece.range = true
    if piece.material != {} {
        variant := r.surfaces.materials[piece.material].clone()
        variant.snapshot = 0
        r.surfaces.programs[variant.program].references += 1
        piece.material = r.surfaces.materials.add(variant)
    }
    r.allocations[piece.allocation].references += 1
    r.serial += 1
    piece.key = r.serial
    parent := original
    child := Mesh(r.meshes.add(piece))
    if piece.dynamic {
        r.meshes[parent].next_dynamic = child
    }
    return ok child
}

// Stable topology for interactive deformation: one mutable vertex allocation,
// one immutable index buffer, and no automatically generated LOD meshes.
pub fun dynamic_mesh(r: *Renderer, vertices: &list[Vertex], indices: &list[u32]) -> Mesh or string {
    builder: MeshBuilder
    append_piece(*builder, vertices, indices)?
    vertex_buffer := gfx.dynamic_buffer(r.gpu, builder.vertices)?
    switch result_value_1 in gfx.buffer(r.gpu, gfx.Stream.Index, builder.indices) {
    case fail:
        failure := result_value_1
        _ = gfx.free_buffer(r.gpu, vertex_buffer)
        return fail failure
    case ok:
        index_buffer := result_value_1
        allocation := r.allocations.add({vertices: vertex_buffer, indices: index_buffer, references: 1})
        piece := builder.pieces[0]
        piece.vertices = vertex_buffer
        piece.indices = index_buffer
        piece.allocation = allocation
        piece.dynamic = true
        r.serial += 1
        piece.key = r.serial
        r.dynamic_vertices.reserve(vertices.len)
        root := Mesh(r.meshes.add(piece))
        r.meshes[root].next_dynamic = root
        return ok root
    }
}

// Index-only LODs for skinning. A cell always names an existing bind
// vertex, including its UV, weights and normal. Its position is updated
// by exactly the same pose as the detailed mesh. The optional groups
// partition touching limbs that will move in different directions.
fun skin_order(vertices: &list[Vertex], indices: &list[u32], step: f32, groups: &list[int]) -> list[u32] {
    cells: map[u64, int]
    representatives: list[u32]
    distances: list[f32]
    address: list[int]
    address.reserve(vertices.len)
    for i, v in &vertices {
        q := v.pos / step
        rounded := vec3{math.round(q.x), math.round(q.y), math.round(q.z)}
        if math.max(math.abs(rounded.x), math.max(math.abs(rounded.y), math.abs(rounded.z))) > 32767 {
            return {}
        }
        limb := groups.len == 0 ? 0 : groups[i]
        key := u64(int(rounded.x) + 32768) | u64(int(rounded.y) + 32768) << 16 | u64(int(rounded.z) + 32768) << 32 | u64(limb) << 48
        slot := cells.get(key) or representatives.len
        d := math.dot(rounded - q, rounded - q)
        if slot == representatives.len {
            representatives.push(u32(i))
            distances.push(d)
            cells[key] = slot
        } else if d < distances[slot] {
            representatives[slot] = u32(i)
            distances[slot] = d
        }
        address.push(slot)
    }
    order: list[u32]
    for t in 0..indices.len / 3 {
        a := representatives[address[indices[3 * t]]]
        b := representatives[address[indices[3 * t + 1]]]
        c := representatives[address[indices[3 * t + 2]]]
        if a != b && a != c && b != c {
            order.push(a)
            order.push(b)
            order.push(c)
        }
    }
    return order
}

file fun skin_inputs(vertices: &list[Vertex], indices: &list[u32], step: f32, groups: &list[int], importance: f32) -> void or string {
    if !(step > 0 && step < 1e20 && importance > 0 && importance <= 512) || groups.len != 0 && groups.len != vertices.len {
        return fail "model.skinned_mesh: неверный шаг, вес или список костей"
    }
    for group in &groups {
        if group < 0 || group >= 65536 {
            return fail "model.skinned_mesh: неверный номер кости"
        }
    }
    for i in &indices {
        if int(i) >= vertices.len {
            return fail "model.skinned_mesh: индекс вне вершин"
        }
    }
    if indices.len % 3 != 0 {
        return fail "model.skinned_mesh: неполная тройка индексов"
    }
    return ok
}

// Build a smaller set of bone weights for a distant pose. The first
// list maps each surviving vertex to the bind mesh, the second indexes
// the compact list. An empty pair means that this piece disappeared at
// the selected spacing. No second rig or extra buffers for nearby poses.
pub fun skin_lod(vertices: &list[Vertex], indices: &list[u32], step: f32, groups: &list[int] = {}) -> (list[u32], list[u32]) or string {
    skin_inputs(vertices, indices, step, groups, 1)?
    validate_vertices(vertices)?
    order := skin_order(vertices, indices, step, groups)
    remap: list[u32]
    remap.reserve(vertices.len)
    for i in 0..vertices.len {
        remap.push(0)
    }
    sources: list[u32]
    for index in *order {
        if remap[index] == 0 {
            sources.push(index)
            remap[index] = u32(sources.len)
        }
        index = remap[index] - 1
    }
    return ok {sources, order}
}

// A single dynamic buffer, one upload per pose and a single owned
// handle. First-person subranges remain relative to the original order.
pub fun skinned_mesh(r: *Renderer, vertices: &list[Vertex], indices: &list[u32], step: f32, groups: &list[int] = {}, importance: f32 = 1, shadow_step: f32 = 0) -> Mesh or string {
    skin_inputs(vertices, indices, step, groups, importance)?
    if !(shadow_step >= 0 && shadow_step < 1e20) {
        return fail "model.skinned_mesh: неверный шаг тени"
    }
    if indices.len < 3 * 124 {
        return dynamic_mesh(*r, vertices, indices)
    }
    validate_vertices(vertices)?
    end := indices.len / 3
    order := indices.clone()
    limits: int[3]
    for i in 0..3 {
        if i == 2 && shadow_step <= step * 1.93 {
            break
        }
        grid := i == 2 ? shadow_step : step * (i == 0 ? f32(1) : f32(1.93))
        low := skin_order(vertices, indices, grid, groups)
        if low.len >= 12 && low.len * 5 < end * 12 {
            for index in &low {
                order.push(index)
            }
            end = low.len / 3
        }
        limits[i] = order.len / 3
    }
    return skin_ranges(*r, vertices, indices.len / 3, order.take(), limits, importance)
}

// Authored, pose-checked levels can share one dynamic stream, just like
// generated levels. The optional last range is for the shadow pass only.
// Keep the original triangle order at the front for first-person subsets.
pub fun skinned_index_lods(r: *Renderer, vertices: &list[Vertex], indices, middle, far: &list[u32], shadow: &list[u32] = {}, importance: f32 = 1) -> Mesh or string {
    if indices.len % 3 != 0 || middle.len % 3 != 0 || far.len % 3 != 0 || shadow.len % 3 != 0 ||
    far.len < 3 || far.len >= middle.len || middle.len >= indices.len || shadow.len >= far.len || !(importance > 0 && importance <= 512) {
        return fail "model.skinned_index_lods: неверные уровни"
    }
    order := indices.clone()
    order.reserve(indices.len + middle.len + far.len + shadow.len)
    for id in &middle {
        order.push(id)
    }
    limits: int[3]
    limits[0] = order.len / 3
    for id in &far {
        order.push(id)
    }
    limits[1] = order.len / 3
    for id in &shadow {
        order.push(id)
    }
    limits[2] = order.len / 3
    return skin_ranges(*r, vertices, indices.len / 3, order.take(), limits, importance)
}

file fun skin_ranges(r: *Renderer, vertices: &list[Vertex], count: int, order: list[u32], limits: int[3], importance: f32) -> Mesh or string {
    packed := dynamic_mesh(*r, vertices, &order)?
    if order.len == 3 * count {
        return ok packed
    }
    defer {
        _ = release_mesh(*r, packed)
    }
    at := count
    root := submesh(*r, packed, 0, at)?
    previous := root
    for i, limit in &limits {
        if limit > at {
            child := submesh(*r, packed, at, limit - at)?
            r.meshes[root].lod[i] = child
            if i < 2 {
                _ = proxy(*r, previous, child, importance * f32(i + 1))
                previous = child
            }
            at = limit
        }
    }
    return ok root
}

// Non-owning shadow alternative. The caller retains the source handle.
pub fun silhouette(r: &Renderer, mesh: &Mesh, middle: bool = false, shadow_only: bool = false) -> Mesh {
    if !r.lods_off && r.meshes.has(mesh) {
        return mesh_at(r, r.meshes[mesh], mesh, shadow_only ? 3 : middle ? 1 : 2)
    }
    return mesh
}

// first is a vertex index. Validate and pack the complete range before writing,
// so invalid input cannot partially alter GPU data or mesh bounds. The renderer
// keeps reusable packing storage; warm updates allocate no temporary vertex list.
pub fun update_vertices(r: *Renderer, mesh: &Mesh, first: int, vertices: &list[Vertex], pose_bounds: bool = false) -> void or string {
    if !r.meshes.has(mesh) {
        return fail "model.update_vertices: stale or foreign mesh"
    }
    piece := r.meshes[mesh]
    if !piece.dynamic || first < 0 || first > int(piece.vertex_count) || vertices.len > int(piece.vertex_count) - first {
        return fail "model.update_vertices: invalid dynamic mesh/range; update between frames"
    }
    for v in &vertices {
        if !finite(v.pos) || !finite(v.normal) || !(math.abs(v.uv.x) <= 65504 && math.abs(v.uv.y) <= 65504) {
            return fail "model.update_vertices: coordinates must be finite; UV must fit f16"
        }
    }
    if vertices.len == 0 {
        return ok
    }
    r.dynamic_vertices.clear()
    lo, hi := piece.lo, piece.hi
    // Only complete poses can shed the envelope of the bind pose. Keep
    // accumulated bounds for partial writes and by default for compatibility.
    if pose_bounds && first == 0 && vertices.len == int(piece.vertex_count) {
        lo, hi = vertices[0].pos, vertices[0].pos
    }
    for v in &vertices {
        n := normalized(v.normal)
        r.dynamic_vertices.push({pos: v.pos, normal: {packed_normal(n.x), packed_normal(n.y), packed_normal(n.z), packed_occlusion(v.occlusion)}, uv: {f16(v.uv.x), f16(v.uv.y)}})
        lo = {math.min(lo.x, v.pos.x), math.min(lo.y, v.pos.y), math.min(lo.z, v.pos.z)}
        hi = {math.max(hi.x, v.pos.x), math.max(hi.y, v.pos.y), math.max(hi.z, v.pos.z)}
    }
    gfx.write_buffer(r.gpu, piece.vertices, piece.vertex_offset + u32(first * size_of(PackedVertex)), r.dynamic_vertices)?
    if lo == piece.lo && hi == piece.hi {
        return ok
    }
    radius := math.length(hi - lo) * 0.5
    // A raised wrist or a fallen body should not cause a scan of every
    // static wall, grass tuft and rock in the scene on each upload.
    alias := mesh
    for {
        r.meshes[alias].lo = lo
        r.meshes[alias].hi = hi
        r.meshes[alias].radius = radius
        alias = r.meshes[alias].next_dynamic
        if alias == mesh {
            break
        }
    }
    return ok
}
