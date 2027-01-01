package meshfmt

import "std:math"

fun blended_sample() -> RigidClip {
    clip := morph_clip()
    clip.tracks[0].targets.clear()
    clip.tracks[0].name = "Base"
    arm := clip.tracks[0].clone()
    arm.first = 1
    arm.name = "Arm"
    arm.translations[1] = {0.1, 0.25, 0}
    clip.tracks.push(arm)
    m := math.identity4()
    m[3] = vec4{0.35, -0.27, 0.6, 1}
    clip.skins.push({name: "Sleeve", first: 2, tracks: {0, 1}, inverse_bind: {math.identity4(), m},
        influences: {{{weights: {1, 0, 0, 0}}, {joints: {0, 1, 0, 0}, weights: {0.125, 0.875, 0, 0}}, {joints: {1, 0, 0, 0}, weights: {1, 0, 0, 0}}}}})
    return clip
}

@test fun animated_glb_uses_track_pivots_and_four_normalized_weights() -> void or string {
    clip := blended_sample()
    bytes := write_animated_glb({morph_sample(), morph_sample(), morph_sample()}, &clip)?
    skin := read_skin_glb(&bytes)?
    assert(skin.joints.len == 2 && skin.joints[0].name == "Base" && skin.joints[1].name == "Arm")
    assert(skin.parts.len == 1 && skin.influences.len == 1)
    assert(skin.joints[1].inverse_bind[3] == vec4{0.35, -0.27, 0.6, 1})
    for i, w in &skin.influences[0] {
        src := clip.skins[0].influences[0][i]
        assert(src.weights == w.weights && src.joints == w.joints)
    }
    full := read_gltf(&bytes, "test.glb")?
    assert(full.len == 3)
    return ok
}

@test fun invalid_skin_binding_never_produces_a_glb() {
    for i in 0..9 {
        clip := blended_sample()
        switch i {
        case 0:
            clip.skins[0].first = 3
        case 1:
            clip.skins[0].tracks[1] = 0
        case 2:
            clip.skins[0].tracks[0] = -1
        case 3:
            clip.skins[0].influences[0][1].joints[1] = 4
        case 4:
            clip.skins[0].influences[0][1].weights.x = 0.3
        case 5:
            clip.skins[0].influences[0][1].joints[1] = 0
        case 6:
            clip.skins[0].influences[0].clear()
        case 7:
            clip.skins[0].inverse_bind[0][2][3] = 0.27
        case 8:
            clip.skins[0].inverse_bind.clear()
        }
        switch write_animated_glb({morph_sample(), morph_sample(), morph_sample()}, &clip) {
        case ok:
            assert(false)
        case fail:
        }
    }
}
