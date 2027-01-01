// Build-time packing for immutable, indexed triangle lists. Keep the GPU
// resource handles out of the wire format. All offsets are derived on load.
package model

import "std:binary"
import "std:iter"
import "std:math"
import "std:zip"
import "engine:internal/gfx"

const mesh_magic: u32 = 0x31424d4b // KMB1

struct MeshAsset {
    magic, triangles: u32
    lo, hi: vec3
    radius: f32
    vertices: list[PackedVertex]
    indices: list[u8]
    boxes, nodes: list[gfx.MeshletBounds]
}

// Predict a small FIFO post-transform cache. An independent window of at
// most 64 faces bounds offline work even for highly connected geometry.
fun face_order(stamp: *list[int], ids: &list[u32], first, faces: int, greedy: bool, order: *int[64]) -> int {
    for k in first..first + faces * 3 {
        stamp[int(ids[k])] = 0
    }
    used: bool[64]
    time := 16
    for j in 0..faces {
        pick := j
        if greedy {
            best := -1
            for f in 0..faces {
                if used[f] {
                    continue
                }
                hits := 0
                for c in 0..3 {
                    if stamp[int(ids[first + f * 3 + c])] > time - 16 {
                        hits += 1
                    }
                }
                if hits > best {
                    best = hits
                    pick = f
                    if hits == 3 {
                        break
                    }
                }
            }
        }
        used[pick] = true
        at := first + pick * 3
        order[j] = at
        for c in 0..3 {
            v := int(ids[at + c])
            if stamp[v] <= time - 16 {
                time += 1
                stamp[v] = time
            }
        }
    }
    return time - 16
}

// For explicitly reorderable, opaque geometry only. Keep winding, the
// set of faces and the exact membership of every visibility group.
fun ordered_faces(ids: &list[u32], count, step: int) -> list[u32] {
    stamp := iter.filled(count, 0)
    out: list[u32]
    out.reserve(ids.len)
    first := 0
    for first < ids.len {
        span := math.min(64 * 3, math.min(step - first % step, ids.len - first))
        n := span / 3
        order: int[64]
        before := face_order(*stamp, ids, first, n, false, *order)
        after := face_order(*stamp, ids, first, n, true, *order)
        for j in 0..n {
            at := after < before ? order[j] : first + 3 * j
            for c in 0..3 {
                out.push(ids[at + c])
            }
        }
        first += span
    }
    return out
}

// Reorder the vertex buffer by first use. Equal positions with different
// UVs or normals are distinct vertices. Preserve the unused tail as well.
file fun pack_order(asset: *MeshAsset, vertices: &list[PackedVertex], ids: &list[u32], width: int) {
    remap := iter.filled(vertices.len, -1)
    asset.vertices.reserve(vertices.len)
    for i, index in &ids {
        old := int(index)
        if remap[old] < 0 {
            remap[old] = asset.vertices.len
            asset.vertices.push(vertices[old])
        }
        id := remap[old]
        for k in 0..width {
            asset.indices[i * width + k] = u8((id >> (8 * k)) & 255)
        }
    }
    for i, v in &vertices {
        if remap[i] < 0 {
            asset.vertices.push(v)
        }
    }
}

fun mesh_bytes(asset: &MeshAsset) -> string {
    data := binary.encode(asset)
    sum := u32(zip.crc32(&data))
    binary.write_u32_le(*data, sum)
    return data
}

// Run from build.k. No host byte order, pool handles or platform padding.
pub fun bake_meshlets(vertices: &list[Vertex], indices: &list[u32], triangles: int = 128, reorder: bool = false) -> string or string {
    if triangles < 16 || triangles > 1024 || indices.len > triangles * 3 * 65535 {
        return fail "model.bake_meshlets: неверный размер или число групп"
    }
    builder: MeshBuilder
    append(*builder, vertices, indices, lods: false)?
    piece := builder.pieces[0]
    step := triangles * 3
    plan: Meshlets
    if indices.len > step {
        plan.boxes = meshlet_bounds(vertices, indices, step)
        meshlet_tree(*plan)
        if plan.boxes.len == 0 || plan.boxes.len >= 32 && plan.depth == 0 {
            return fail "model.bake_meshlets: переполнение границ"
        }
    }
    if !(piece.radius >= 0 && piece.radius <= 3.402823466e38) {
        return fail "model.bake_meshlets: переполнение радиуса"
    }
    asset := MeshAsset{magic: mesh_magic, triangles: u32(triangles), lo: piece.lo, hi: piece.hi, radius: piece.radius,
        indices: builder.indices.take(), boxes: plan.boxes.take(), nodes: plan.nodes.take()}
    if reorder {
        ids := ordered_faces(indices, vertices.len, step)
        pack_order(*asset, builder.vertices, &ids, int(piece.index_size))
    } else {
        pack_order(*asset, builder.vertices, indices, int(piece.index_size))
    }
    return ok mesh_bytes(&asset)
}

file fun checked_box(box: &gfx.MeshletBounds) -> bool {
    return box.center.w == 1 && box.extent.w == 0 && finite(box.center.xyz) && finite(box.extent.xyz) &&
        box.extent.x >= 0 && box.extent.y >= 0 && box.extent.z >= 0
}

// The checksum catches damaged project assets. It never substitutes for
// validating sizes, bounds, indices and traversal offsets before GPU upload.
fun read_mesh_asset(data: &string, max_bytes: int) -> MeshAsset or string {
    if data.len < 44 || data.len > max_bytes || binary.read_u32_le(data, 0)? != mesh_magic {
        return fail "model.load_meshlets: размер или версия файла"
    }
    end := data.len - 4
    checksum := binary.read_u32_le(data, end)?
    if u32(zip.crc32(data[..end])) != checksum {
        return fail "model.load_meshlets: повреждён ресурс"
    }
    asset: MeshAsset
    binary.decode(data[..end], *asset, max_alloc: end)?
    if asset.triangles < 16 || asset.triangles > 1024 || asset.vertices.len < 1 ||
        asset.vertices.len > 214748364 || !finite(asset.lo) || !finite(asset.hi) || !(asset.radius >= 0 && asset.radius <= 3.402823466e38) {
        return fail "model.load_meshlets: неверный заголовок"
    }
    width := asset.vertices.len <= 65535 ? 2 : 4
    count := asset.indices.len / width
    step := 3 * int(asset.triangles)
    if count < 3 || count > step * 65535 || asset.indices.len % (width * 3) != 0 ||
        asset.boxes.len != (count <= step ? 0 : (count + step - 1) / step) {
        return fail "model.load_meshlets: неверное число треугольников или групп"
    }
    for v in &asset.vertices {
        for axis in 0..3 {
            if !(v.pos[axis] >= asset.lo[axis] && v.pos[axis] <= asset.hi[axis]) {
                return fail "model.load_meshlets: вершина вне границ"
            }
        }
        if !(math.abs(f32(v.uv[0])) <= 65504 && math.abs(f32(v.uv[1])) <= 65504) {
            return fail "model.load_meshlets: неверные координаты текстуры"
        }
    }
    for i in 0..count {
        p := width * i
        index := int(asset.indices[p]) + (int(asset.indices[p + 1]) << 8)
        if width == 4 {
            index += (int(asset.indices[p + 2]) << 16) + (int(asset.indices[p + 3]) << 24)
        }
        if index >= asset.vertices.len {
            return fail "model.load_meshlets: индекс вне вершин"
        }
    }
    for b in &asset.boxes {
        if !checked_box(b) {
            return fail "model.load_meshlets: неверные границы группы"
        }
    }
    for b in &asset.nodes {
        if !checked_box(b) {
            return fail "model.load_meshlets: неверные границы узла"
        }
    }
    return ok asset.take()
}

// Restore just the small directory. Tree construction and vertex packing
// are deliberately absent from the upload path.
file fun restore_tree(asset: *MeshAsset) -> Meshlets or string {
    plan := Meshlets{step: 3 * int(asset.triangles)}
    level := asset.boxes.len
    total := 0
    if level >= 32 {
        for level > 1 {
            if plan.depth >= plan.offsets.len {
                return fail "model.load_meshlets: превышена глубина дерева"
            }
            plan.offsets[plan.depth] = total
            plan.depth += 1
            level = (level + 7) / 8
            total += level
        }
    }
    if total != asset.nodes.len {
        return fail "model.load_meshlets: неверное число узлов"
    }
    plan.boxes = asset.boxes.take()
    plan.nodes = asset.nodes.take()
    return ok plan.take()
}

pub fun load_meshlets(r: *Renderer, data: &string, gpu: bool = true, max_bytes: int = 134217728) -> Mesh or string {
    asset := read_mesh_asset(data, max_bytes)?
    plan := restore_tree(*asset)?
    width := asset.vertices.len <= 65535 ? 2 : 4
    piece := MeshData{vertices: gfx.empty_buffer(), indices: gfx.empty_buffer(), index_size: u32(width),
        count: u32(asset.indices.len / width), vertex_count: u32(asset.vertices.len), lo: asset.lo, hi: asset.hi, radius: asset.radius}
    builder := MeshBuilder{vertices: asset.vertices.take(), indices: asset.indices.take()}
    builder.pieces.push(piece)
    builder.roots.push(0)
    builder.lods.push({-1, -1})
    return upload_meshlets(*r, &builder, plan.take(), gpu)
}
