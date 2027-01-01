// A skin can share the exact animated transforms of the rigid parts it
// joins. Its primitives occupy a contiguous range starting at "first".
package meshfmt

import "std:json"
import "std:math"

pub struct SkinBinding {
    pub name: string
    pub first: int
    pub tracks: list[int]
    pub inverse_bind: list[mat4]
    pub influences: list[list[Influence]]
}

struct OSkin {
    joints: list[int]
    skeleton, inverseBindMatrices: int
}

struct OSkinNode {
    name: string
    skin, mesh: int
}

struct OJointRoot {
    name: string
    children: list[int]
}

struct OBindNode {
    name: string
    matrix: f32[16]
    children: list[int] `json:"children,omitempty"`
}

// Rest pose in glTF metres. Joint indices refer to the supplied list.
// Roots have parent -1. A parent precedes all its children, so validating
// the ordering also excludes cycles without walking untrusted graphs.
pub fun write_skin_glb(skin: &Skin, parents: &list[int], read: &(fun(&string) -> string or string)? = none, generator: &string = "Kontur", compact: bool = false) -> string or string {
    count := skin.joints.len
    if count == 0 || count > 65536 || parents.len != count || skin.parts.len != skin.influences.len {
        return fail "GLB: неверный размер скелета или набора весов"
    }
    for i, parent in &parents {
        if parent < -1 || parent >= i {
            return fail "GLB: родитель должен предшествовать кости"
        }
    }
    return write_glb_data(skin.parts, glb_no_turn, read, generator, {}, skin: skin, parents: parents, compact: compact)
}

fun bind_rest_skin(doc: *ODoc, bin: *string, roots: *GScene, skins: *list[OSkin], skin: &Skin, parents: &list[int], originals: &list[OPrimitive], compact: bool) -> void or string {
    count := skin.joints.len
    children: list[list[int]]
    matrices: list[mat4]
    binding := OSkin{skeleton: count}
    for _ in 0..(count + 1) {
        children.push({})
    }
    for i, parent in &parents {
        children[parent < 0 ? count : parent].push(i)
        matrices.push(skin.joints[i].inverse_bind)
        binding.joints.push(i)
    }
    binding.inverseBindMatrices = write_inverses(*doc, *bin, &matrices)?
    for i, joint in &skin.joints {
        world := math.inverse(joint.inverse_bind) or return fail "GLB: вырожденная матрица привязки"
        parent := parents[i]
        local := parent < 0 ? world : matrices[parent] * world
        bone := OBindNode{name: joint.name.clone()}
        for j in 0..16 {
            value := local[j / 4][j % 4]
            if !(math.abs(value) <= 3.402823466e38) {
                return fail "GLB: недопустимое преобразование кости"
            }
            bone.matrix[j] = value
        }
        bone.children = children[i].take()
        doc.nodes.push({text: json.encode(bone)})
    }
    roots.nodes.push(count)
    doc.nodes.push({text: json.encode(OJointRoot{name: "Rig", children: children[count].take()})})
    mesh: OMesh
    for i, entries in &skin.influences {
        p := originals[i].clone()
        write_influences(*doc, *bin, *p, entries, count, compact)?
        mesh.primitives.push(p)
    }
    roots.nodes.push(doc.nodes.len)
    doc.nodes.push({text: json.encode(OSkinNode{name: "Body", skin: 0, mesh: 0})})
    doc.meshes.push({text: json.encode(mesh)})
    skins.push(binding)
    return ok
}

file fun write_inverses(doc: *ODoc, bin: *string, matrices: &list[mat4]) -> int or string {
    offset := bin.len
    accessor := OAccessor{bufferView: doc.bufferViews.len, componentType: 5126, count: matrices.len, type: "MAT4"}
    for m in &matrices {
        for col in 0..4 {
            if m[col][3] != (col == 3 ? 1 : 0) {
                return fail "GLB: неверная последняя строка обратной матрицы"
            }
            for row in 0..4 {
                x := m[col][row]
                if !(math.abs(x) <= 3.402823466e38) {
                    return fail "GLB: недопустимое значение обратной матрицы"
                }
                k := col * 4 + row
                if accessor.min.len <= k {
                    accessor.min.push(f64(x))
                    accessor.max.push(f64(x))
                } else {
                    accessor.min[k] = math.min(accessor.min[k], f64(x))
                    accessor.max[k] = math.max(accessor.max[k], f64(x))
                }
                put_f32(*bin, x)
            }
        }
    }
    glb_buffer_view(*doc, offset, bin.len - offset)
    doc.accessors.push(accessor)
    return ok doc.accessors.len - 1
}

file fun write_influences(doc: *ODoc, bin: *string, primitive: *OPrimitive, entries: &list[Influence], joint_count: int, compact: bool = false) -> void or string {
    index := primitive.attributes.get("POSITION") or return fail "GLB: у сетки нет позиций"
    if entries.len == 0 || entries.len != doc.accessors[index].count {
        return fail "GLB: набор весов не соответствует вершинам"
    }
    bytes := compact && joint_count <= 256
    joints := OAccessor{bufferView: doc.bufferViews.len, componentType: bytes ? 5121 : 5123, count: entries.len, type: "VEC4"}
    weights := OAccessor{bufferView: doc.bufferViews.len + 1, componentType: compact ? 5123 : 5126, count: entries.len, type: "VEC4", normalized: compact}
    for i in 0..4 {
        joints.min.push(65535)
        joints.max.push(0)
        weights.min.push(compact ? 65535 : 1)
        weights.max.push(0)
    }
    offset := bin.len
    for entry in &entries {
        sum := f32(0)
        for i in 0..4 {
            j, w := entry.joints[i], entry.weights[i]
            if int(j) >= joint_count || !(w >= 0 && w <= 1) {
                return fail "GLB: неверный индекс или вес кости"
            }
            if w > 0 {
                for k in 0..i {
                    if entry.joints[k] == j && entry.weights[k] > 0 {
                        return fail "GLB: повтор кости в весах вершины"
                    }
                }
            }
            used := w > 0 ? j : u16(0)
            if bytes {
                bin.push(u8(used))
            } else {
                put_short(*bin, int(used))
            }
            joints.min[i] = math.min(joints.min[i], f64(used))
            joints.max[i] = math.max(joints.max[i], f64(used))
            sum += w
        }
        if math.abs(sum - 1) > 0.0000002 {
            return fail "GLB: веса вершины должны давать единицу"
        }
    }
    glb_buffer_view(*doc, offset, bin.len - offset, 34962)
    offset = bin.len
    for entry in &entries {
        // Round cumulative boundaries so the four UNORM16 weights sum to
        // precisely 65535 even when three bones contribute equally.
        total, previous := f64(0), 0
        for i in 0..4 {
            value := f64(entry.weights[i])
            if compact {
                total += value
                end := math.clamp(int(total * 65535 + 0.5), previous, 65535)
                put_short(*bin, end - previous)
                value = f64(end - previous)
                previous = end
            } else {
                put_f32(*bin, entry.weights[i])
            }
            weights.min[i] = math.min(weights.min[i], value)
            weights.max[i] = math.max(weights.max[i], value)
        }
    }
    glb_buffer_view(*doc, offset, bin.len - offset, 34962)
    primitive.attributes["JOINTS_0"] = doc.accessors.len
    doc.accessors.push(joints)
    primitive.attributes["WEIGHTS_0"] = doc.accessors.len
    doc.accessors.push(weights)
    return ok
}

fun put_short(data: *string, v: int) {
    data.push(u8(v & 255))
    data.push(u8((v >> 8) & 255))
}

fun packed_colors(doc: *ODoc, bin: *string, colors: &list[vec4]) -> int {
    a := OAccessor{bufferView: doc.bufferViews.len, componentType: 5121, normalized: true, count: colors.len, type: "VEC4", min: {255, 255, 255, 255}, max: {0, 0, 0, 0}}
    offset := bin.len
    for c in &colors {
        for k in 0..4 {
            v := u8(c[k] * 255 + 0.5)
            bin.push(v)
            a.min[k] = math.min(a.min[k], f64(v))
            a.max[k] = math.max(a.max[k], f64(v))
        }
    }
    glb_buffer_view(*doc, offset, bin.len - offset, 34962)
    doc.accessors.push(a)
    return doc.accessors.len - 1
}

fun bind_motion_skins(doc: *ODoc, bin: *string, roots: *GScene, skins: *list[OSkin], clip: &RigidClip, originals: &list[OPrimitive]) -> void or string {
    // Skin joints need a common ancestor. Keep the skinned node at scene
    // level so it never inherits the transform of an individual bone.
    root := doc.nodes.len
    doc.nodes.push({text: json.encode(OJointRoot{name: "Rig", children: roots.nodes.take()})})
    roots.nodes.push(root)
    for skin in &clip.skins {
        count := skin.tracks.len
        if count == 0 || count > 65536 || count != skin.inverse_bind.len || skin.influences.len == 0 ||
        skin.first < 0 || skin.first > originals.len - skin.influences.len {
            return fail "GLB: неверный набор матриц или сеток оболочки"
        }
        seen: map[int, bool]
        for i in &skin.tracks {
            if i < 0 || i >= clip.tracks.len || (seen.get(i) or false) {
                return fail "GLB: отсутствующая или повторная кость оболочки"
            }
            seen[i] = true
        }
        mesh: OMesh
        for i, entries in &skin.influences {
            p := originals[skin.first + i].clone()
            write_influences(*doc, *bin, *p, entries, count)?
            mesh.primitives.push(p)
        }
        inverse := write_inverses(*doc, *bin, skin.inverse_bind)?
        node := OSkinNode{name: skin.name.clone(), skin: skins.len, mesh: doc.meshes.len}
        skins.push({skeleton: root, joints: skin.tracks.clone(), inverseBindMatrices: inverse})
        roots.nodes.push(doc.nodes.len)
        doc.nodes.push({text: json.encode(node)})
        doc.meshes.push({text: json.encode(mesh)})
    }
    return ok
}
