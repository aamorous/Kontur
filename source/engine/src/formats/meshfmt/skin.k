package meshfmt

import "std:json"
import "std:math"

// Each entry indexes the skeleton's joint list, never the scene node table.
pub struct Influence {
    pub joints: u16[4]
    pub weights: vec4
}

pub struct Joint {
    pub name: string
    pub inverse_bind: mat4
}

pub struct Skin {
    pub joints: list[Joint]
    pub parts: list[Part]
    pub influences: list[list[Influence]]
}

struct GSkin {
    joints: list[int]
    inverseBindMatrices: int?
}

fun bind_joints(doc: &GDoc, buffers: &list[string], skin: &GSkin) -> list[Joint] or string {
    if skin.joints.len == 0 || skin.joints.len > 65536 {
        return fail "glTF: invalid skin joint count"
    }
    out: list[Joint]
    for node in &skin.joints {
        if node < 0 || node >= doc.nodes.len {
            return fail "glTF: invalid joint node"
        }
        out.push({name: doc.nodes[node].name.clone(), inverse_bind: math.identity4()})
    }
    if ai := skin.inverseBindMatrices {
        if ai < 0 || ai >= doc.accessors.len || doc.accessors[ai].componentType != 5126 || doc.accessors[ai].type != "MAT4" {
            return fail "glTF: skin requires float inverse bind matrices"
        }
        data, stride, count := accessor_data(doc, buffers, ai, 64)?
        if count < out.len {
            return fail "glTF: missing inverse bind matrix"
        }
        for i in 0..out.len {
            for col in 0..4 {
                for row in 0..4 {
                    v := f32le(data, i * stride + 16 * col + 4 * row)
                    if !(math.abs(v) <= 3.402823466e38) {
                        return fail "glTF: nonfinite inverse bind matrix"
                    }
                    out[i].inverse_bind[col][row] = v
                }
            }
        }
    }
    return ok out
}

fun skin_influences(doc: &GDoc, buffers: &list[string], p: &GPrimitive, n, joint_count: int) -> list[Influence] or string {
    ji := p.attributes.get("JOINTS_0") or -1
    wi := p.attributes.get("WEIGHTS_0") or -1
    if ji < 0 || ji >= doc.accessors.len || wi < 0 || wi >= doc.accessors.len || p.attributes.get("JOINTS_1") != none || p.attributes.get("WEIGHTS_1") != none {
        return fail "glTF: expected one joint and weight set"
    }
    size := doc.accessors[ji].componentType == 5121 ? 1 : doc.accessors[ji].componentType == 5123 ? 2 : 0
    weight_width := unit_width(doc.accessors[wi])
    if size == 0 || doc.accessors[ji].normalized || doc.accessors[ji].type != "VEC4" || doc.accessors[wi].type != "VEC4" || weight_width == 0 {
        return fail "glTF: expected u8/u16 joints and float, UNORM8 or UNORM16 weights"
    }
    ids, jstep, jc := accessor_data(doc, buffers, ji, 4 * size)?
    weights, wstep, wc := accessor_data(doc, buffers, wi, 4 * weight_width)?
    if jc != n || wc != n {
        return fail "glTF: joint/weight count differs from vertex count"
    }
    out: list[Influence]
    out.reserve(n)
    for i in 0..n {
        inf: Influence
        sum := f32(0)
        for k in 0..4 {
            j := i * jstep + k * size
            index := int(ids[j])
            if size == 2 {
                index += 256 * int(ids[j + 1])
            }
            weight := vector_value(weights, i * wstep + k * weight_width, weight_width, false)
            if index >= joint_count || !(weight >= 0 && weight <= 1) {
                return fail "glTF: invalid skin joint or weight"
            }
            inf.joints[k] = u16(index)
            inf.weights[k] = weight
            sum += weight
        }
        if sum < 0.000001 {
            return fail "glTF: empty skin weights"
        }
        inf.weights /= sum
        out.push(inf)
    }
    return ok out
}

// Read meshes in bind space. Applying the scene transform of its mesh node
// as well as the joint matrices would apply the artist's unit conversion twice.
// The static read_gltf entry point continues to bake full scene transforms.
pub fun read_skin_glb(data: &string, opaque_only: bool = false, shared_nodes: bool = false) -> Skin or string {
    js, bin := gltf_chunks(data)?
    doc: GDoc
    json.decode(js, *doc)?
    if doc.buffers.len != 1 || doc.buffers[0].uri != "" || doc.buffers[0].byteLength < 0 || doc.buffers[0].byteLength > bin.len || bin.len > 268435456 || doc.nodes.len > 100000 || doc.images.len > 4096 {
        return fail "glTF: expected a self-contained skinned GLB"
    }
    skin: int = -1
    nodes: list[int]
    for i, item in &doc.nodes {
        if index := item.skin {
            if index < 0 || index >= doc.skins.len || (skin >= 0 && (!shared_nodes || index != skin)) {
                return fail "glTF: expected one skinned mesh or a shared skeleton"
            }
            mesh := item.mesh or -1
            if mesh < 0 || mesh >= doc.meshes.len {
                return fail "glTF: missing skinned mesh"
            }
            skin = index
            nodes.push(i)
        }
    }
    if nodes.len == 0 {
        return fail "glTF: missing skinned mesh"
    }
    buffers: list[string] = {bin.clone()}
    result: Skin
    result.joints = bind_joints(&doc, &buffers, doc.skins[skin])?
    images: list[GImageSource]
    for _ in 0..doc.images.len {
        images.push({})
    }
    path: list[bool]
    for _ in 0..doc.nodes.len {
        path.push(false)
    }
    // Sculpta exports one node per part. Reuse the image cache and the
    // geometry budget for the whole skeleton. A child listed here will
    // be visited once in its own right, never through its parent.
    budget: GLoadBudget
    for node in &nodes {
        mesh := doc.nodes[node].mesh or -1
        doc.nodes[node] = {mesh: mesh}
        if opaque_only {
            for p in *doc.meshes[mesh].primitives {
                m := p.material or -1
                if m >= 0 && m < doc.materials.len && (doc.materials[m].alphaMode == "BLEND" || doc.materials[m].alphaMode == "MASK") {
                    p.mode = 0
                }
            }
        }
        visit_node(&doc, &buffers, "skin.glb", "", *result.parts, *path, node, math.identity4(), 0, *images, *budget)?
        for p in &doc.meshes[mesh].primitives {
            mode := p.mode or 4
            if mode != 4 {
                continue
            }
            part := result.influences.len
            if part >= result.parts.len || result.parts[part].texture_path != "" {
                return fail "glTF: expected embedded images and complete triangles"
            }
            result.influences.push(skin_influences(&doc, &buffers, p, result.parts[part].pos.len, result.joints.len)?)
        }
    }
    if result.parts.len == 0 {
        return fail "glTF: no skinned triangles"
    }
    return ok result
}
