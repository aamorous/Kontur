// Rigid tracks and optional blended surfaces. Positions and translations are metres
// in glTF Y-up. Tracks may reuse the same contiguous range of material parts.
package meshfmt

import "std:json"
import "std:math"

pub struct RigidTrack {
    pub name: string
    pub first, count: int
    pub extras: map[string, string]
    pub translations: list[vec3]
    pub rotations: list[vec4] // glTF order XYZW
    pub targets: list[MorphTarget]
}

pub struct RigidClip {
    pub name: string
    pub seconds: list[f32]
    pub tracks: list[RigidTrack]
    pub skins: list[SkinBinding]
}

struct OMotionNode {
    name: string
    mesh: int
    translation: f32[3]
    rotation: f32[4]
    extras: map[string, string]
}

struct OMotionTarget {
    node: int
    path: string
}

struct OMotionChannel {
    sampler: int
    target: OMotionTarget
}

struct OMotionSampler {
    input, output: int
    interpolation: string
}

struct OMotion {
    name: string
    channels: list[OMotionChannel]
    samplers: list[OMotionSampler]
}

fun glb_no_turn(v: &vec3) -> vec3 = v

pub fun write_animated_glb(parts: &list[Part], clip: &RigidClip, read: &(fun(&string) -> string or string)? = none, generator: &string = "Kontur") -> string or string {
    if clip.tracks.len == 0 || clip.seconds.len < 2 {
        return fail "GLB: нет дорожек или ключевых кадров"
    }
    return write_glb_data(parts, glb_no_turn, read, generator, clip)
}

fun motion_samples(doc: *ODoc, bin: *string, samples: &list[vec4], width: int) -> int {
    offset := bin.len
    lo, hi := samples[0], samples[0]
    for sample in &samples {
        for k in 0..width {
            lo[k] = math.min(lo[k], sample[k])
            hi[k] = math.max(hi[k], sample[k])
            put_f32(*bin, sample[k])
        }
    }
    accessor: OAccessor = {bufferView: doc.bufferViews.len, componentType: 5126, count: samples.len,
        type: width == 1 ? "SCALAR" : width == 3 ? "VEC3" : "VEC4"}
    for k in 0..width {
        accessor.min.push(f64(lo[k]))
        accessor.max.push(f64(hi[k]))
    }
    glb_buffer_view(*doc, offset, bin.len - offset)
    doc.accessors.push(accessor)
    return doc.accessors.len - 1
}

fun motion_channel(animation: *OMotion, node, input, output: int, path: string) {
    animation.channels.push({sampler: animation.samplers.len, target: {node: node, path: path}})
    animation.samplers.push({input: input, output: output, interpolation: "LINEAR"})
}

fun glb_motion(doc: *ODoc, bin: *string, roots: *GScene, clip: &RigidClip, originals: &list[OPrimitive]) -> string or string {
    times: list[vec4]
    previous := f32(-1)
    for t in &clip.seconds {
        if !(t >= 0 && t > previous && t <= 3.402823466e38) {
            return fail "GLB: время ключевых кадров должно возрастать"
        }
        times.push({t, 0, 0, 0})
        previous = t
    }
    input_index := motion_samples(*doc, *bin, &times, 1)
    animation: OMotion = {name: clip.name.clone()}
    by_range: map[string, int]
    for i, track in &clip.tracks {
        if track.first < 0 || track.count < 1 || track.first > originals.len - track.count ||
        track.rotations.len != clip.seconds.len || track.translations.len != clip.seconds.len {
            return fail "GLB: набор сеток или длина дорожки не совпадает с кадрами"
        }
        mesh_index := doc.meshes.len
        if track.targets.len > 0 {
            morph_mesh(*doc, *bin, *animation, i, input_index, track, originals)?
        } else {
            key := "{track.first}:{track.count}"
            if prior := by_range.get(key) {
                mesh_index = prior
            } else {
                by_range[key] = mesh_index
                mesh: OMesh
                for j in track.first..track.first + track.count {
                    mesh.primitives.push(originals[j].clone())
                }
                doc.meshes.push({text: json.encode(mesh)})
            }
        }
        translations, rotations: list[vec4]
        moves, turns := false, false
        for k, position in &track.translations {
            if !finite(position) {
                return fail "GLB: недопустимое положение детали"
            }
            translations.push({position.x, position.y, position.z, 0})
            q := track.rotations[k]
            length := math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
            if !(length > 1e-12 && length <= 3.402823466e38) {
                return fail "GLB: недопустимый поворот детали"
            }
            q = q / length
            if k > 0 {
                before := rotations[k - 1]
                if before.x * q.x + before.y * q.y + before.z * q.z + before.w * q.w < 0 {
                    q = -q
                }
                moves = moves || position != track.translations[0]
                turns = turns || q != rotations[0]
            }
            rotations.push(q)
        }
        p, r := translations[0], rotations[0]
        doc.nodes.push({text: json.encode(OMotionNode{name: track.name.clone(), mesh: mesh_index,
            translation: {p.x, p.y, p.z}, rotation: {r.x, r.y, r.z, r.w}, extras: track.extras.clone()})})
        roots.nodes.push(i)
        if moves {
            motion_channel(*animation, i, input_index, motion_samples(*doc, *bin, &translations, 3), "translation")
        }
        if turns {
            motion_channel(*animation, i, input_index, motion_samples(*doc, *bin, &rotations, 4), "rotation")
        }
    }
    if animation.channels.len == 0 {
        return fail "GLB: в выбранном движении все детали неподвижны"
    }
    return ok json.encode(animation)
}
