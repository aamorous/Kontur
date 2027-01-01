package meshfmt

import "std:json"
import "std:strings"

fun morph_sample() -> Part = {
    name: "Brow", color: {1, 1, 1, 1}, pos: {{0, 0, 0}, {1, 0, 0}, {0, 1, 0}},
    nrm: {{0, 0, 1}, {0, 0, 1}, {0, 0, 1}}, idx: {0, 1, 2}
}

fun morph_clip() -> RigidClip {
    delta := MorphPart{positions: {{0, 0.3, 0}, {}, {}}, normals: {{}, {}, {}}}
    return {seconds: {0, 0.125, 0.25}, tracks: {{
        name: "Face", count: 1, translations: {{}, {}, {}}, rotations: {{0, 0, 0, 1}, {0, 0, 0, 1}, {0, 0, 0, 1}},
        targets: {{name: "Lift", parts: {delta.clone()}, weights: {0, 1, 0}},
            {
                name: "Look", parts: {delta}, weights: {0.25, 0.5, 0.75}
        }}
    }}}
}

struct MorphOutput {
    meshes: list[OMorphMesh]
    animations: list[OMotion]
}

@test fun weights_are_interleaved_in_frame_order_even_with_a_stationary_joint() -> void or string {
    clip := morph_clip()
    clip.tracks[0].count = 2
    for target in *clip.tracks[0].targets {
        extra := target.parts[0].clone()
        target.parts.push(extra)
    }
    result := write_animated_glb({morph_sample(), morph_sample()}, &clip)?
    js, bin := gltf_chunks(&result)?
    doc: GDoc
    json.decode(js, *doc)?
    out: MorphOutput
    json.decode(js, *out)?
    assert(out.meshes.len == 1 && out.meshes[0].primitives.len == 2)
    for p in &out.meshes[0].primitives {
        assert(p.targets.len == 2)
        assert((p.targets[0].get("NORMAL") or -1) >= 0)
        assert((p.targets[1].get("POSITION") or -1) >= 0)
    }
    assert(out.meshes[0].weights[1] == 0.25 && out.meshes[0].extras.targetNames[1] == "Look")
    assert(out.animations.len == 1 && out.animations[0].channels.len == 1)
    assert(out.animations[0].channels[0].target.path == "weights")
    ai := out.animations[0].samplers[0].output
    assert(doc.accessors[ai].type == "SCALAR" && doc.accessors[ai].count == 6)
    index := doc.accessors[ai].bufferView or -1
    assert(index >= 0)
    offset := doc.bufferViews[index].byteOffset
    for i, w in &f32[6] {
        0, 0.25, 1, 0.5, 0, 0.75
    } {
        assert(f32le(bin, offset + i * 4) == w)
    }
    return ok
}

@test fun morph_and_rigid_nodes_can_reference_the_same_base_geometry() -> void or string {
    clip := morph_clip()
    plain := clip.tracks[0].clone()
    plain.targets.clear()
    clip.tracks.push(plain.clone())
    clip.tracks.push(plain)
    bytes := write_animated_glb({morph_sample()}, &clip)?
    js, _ := gltf_chunks(&bytes)?
    doc: GDoc
    json.decode(js, *doc)?
    assert(doc.meshes.len == 2 && doc.nodes.len == 3)
    assert((doc.nodes[2].mesh or -1) == 1)
    assert((doc.nodes[0].mesh or -1) == 0)
    loaded := read_gltf(&bytes, "test.glb")?
    assert(loaded.len == 3)
    return ok
}

@test fun inconsistent_morph_channels_are_rejected_before_serialization() {
    for i in 0..7 {
        clip := morph_clip()
        part := morph_sample()
        switch i {
        case 0:
            clip.tracks[0].targets[0].parts.clear()
        case 1:
            clip.tracks[0].targets[1].weights.clear()
        case 2:
            clip.tracks[0].targets[0].parts[0].normals.push({})
        case 3:
            clip.tracks[0].targets[0].parts[0].positions.clear()
        case 4:
            clip.tracks[0].targets[1].name = "Lift"
        case 5:
            clip.tracks[0].targets[1].name = ""
        case 6:
            part.nrm.clear()
        }
        switch result in write_animated_glb({part}, &clip) {
        case ok:
            assert(false)
        case fail:
            assert(strings.contains(&result, "GLB:"))
        }
    }
}
