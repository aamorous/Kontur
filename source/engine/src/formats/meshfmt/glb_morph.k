// Additive blend shapes on a moving glTF node. Each material of a mesh
// shares the ordered target names, rest weights and animation sampler.
package meshfmt

import "std:json"

// Vectors are deltas in mesh-local space. Normals may be omitted when
// only positions move. One set of deltas per primitive, in track order.
pub struct MorphPart {
    pub positions, normals: list[vec3]
}

pub struct MorphTarget {
    pub name: string
    pub parts: list[MorphPart]
    pub weights: list[f32] // one per timestamp in the containing clip
}

struct OMorphPrimitive {
    attributes: map[string, int]
    indices, material: int
    targets: list[map[string, int]]
}

struct OMorphNames {
    targetNames: list[string]
}

struct OMorphMesh {
    primitives: list[OMorphPrimitive]
    weights: list[f32]
    extras: OMorphNames
}

fun morph_mesh(doc: *ODoc, bin: *string, animation: *OMotion, node, times: int, track: &RigidTrack, originals: &list[OPrimitive]) -> void or string {
    mesh: OMorphMesh
    keys := track.translations.len
    names: map[string, bool]
    for target in &track.targets {
        if target.parts.len != track.count || target.weights.len != keys {
            return fail "GLB: число частей или ключей формы не совпадает с дорожкой"
        }
        if target.name == "" || (names.get(target.name) or false) {
            return fail "GLB: имя формы должно быть непустым и уникальным"
        }
        names[target.name.clone()] = true
        mesh.extras.targetNames.push(target.name.clone())
        mesh.weights.push(target.weights[0])
    }
    for j in 0..track.count {
        original := &originals[track.first + j]
        index := original.attributes.get("POSITION") or return fail "GLB: у сетки нет позиций"
        count := doc.accessors[index].count
        p := OMorphPrimitive{attributes: original.attributes.clone(), indices: original.indices, material: original.material}
        for target in &track.targets {
            part := &target.parts[j]
            if part.positions.len != count {
                return fail "GLB: число вершин формы не совпадает с сеткой"
            }
            attrs: map[string, int]
            attrs["POSITION"] = write_vectors(*doc, *bin, part.positions, glb_no_turn)?
            if part.normals.len > 0 {
                if part.normals.len != count || (original.attributes.get("NORMAL") or -1) < 0 {
                    return fail "GLB: у формы и сетки должны совпадать нормали"
                }
                attrs["NORMAL"] = write_vectors(*doc, *bin, part.normals, glb_no_turn)?
            }
            p.targets.push(attrs)
        }
        mesh.primitives.push(p)
    }
    // glTF interleaves the weights by frame in a single SCALAR accessor.
    samples: list[vec4]
    for i in 0..keys {
        for target in &track.targets {
            w := target.weights[i]
            if !(w >= -3.402823466e38 && w <= 3.402823466e38) {
                return fail "GLB: недопустимый вес формы"
            }
            samples.push({w, 0, 0, 0})
        }
    }
    motion_channel(*animation, node, times, motion_samples(*doc, *bin, &samples, 1), "weights")
    doc.meshes.push({text: json.encode(mesh)})
    return ok
}
