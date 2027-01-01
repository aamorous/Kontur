package meshfmt

import "std:json"
import "std:math"

fun sample_rest() -> Skin {
    p := morph_sample()
    p.colors = {{0.12, 0.42, 0.9, 1}, {0.1, 0, 0.04, 1}, {1, 1, 1, 0.5}}
    a := math.identity4()
    b := math.identity4()
    a.w = {-0.2, -1, 0, 1}
    b.w = {-0.2, -1.5, 0, 1}
    weights := blended_sample().skins[0].influences.clone()
    return Skin{parts: {p}, joints: {{name: "Root", inverse_bind: a}, {name: "Elbow", inverse_bind: b}}, influences: weights}
}

@test fun rest_skin_preserves_colors_and_local_matrices() -> void or string {
    source := sample_rest()
    bytes := write_skin_glb(&source, {-1, 0})?
    actual := read_skin_glb(&bytes)?
    assert(actual.parts.len == 1 && actual.joints.len == 2)
    assert(actual.joints[1].name == "Elbow" && actual.joints[1].inverse_bind == source.joints[1].inverse_bind)
    for i, p in &source.parts[0].colors {
        assert(p == actual.parts[0].colors[i])
        assert(source.influences[0][i] == actual.influences[0][i])
    }
    js, _ := gltf_chunks(&bytes)?
    doc: GDoc
    json.decode(js, *doc)?
    assert(doc.nodes[0].children[0] == 1)
    assert(math.abs(doc.nodes[1].matrix[13] - 0.5) < 0.00001)
    ordinary := read_gltf(write_glb(source.parts, glb_no_turn)?, "tint.glb")?
    assert(ordinary[0].colors[2] == source.parts[0].colors[2])
    return ok
}

@test fun compact_rest_skin_round_trip_with_odd_index_counts() -> void or string {
    source := sample_rest()
    source.joints.push({name: "Wrist", inverse_bind: math.identity4()})
    source.joints.push({name: "Hand", inverse_bind: math.identity4()})
    source.influences[0][0] = {joints: {0, 1, 2, 3}, weights: {0.19, 0.26, 0.32, 0.23}}
    source.influences[0][1] = {joints: {1, 3, 0, 0}, weights: {0.33333334, 0.6666667, 0, 0}}
    second := source.parts[0].clone()
    weights := source.influences[0].clone()
    source.parts.push(second)
    source.influences.push(weights)
    bytes := write_skin_glb(&source, {-1, 0, 1, 2}, compact: true)?
    js, _ := gltf_chunks(&bytes)?
    doc: GDoc
    json.decode(js, *doc)?
    for v in &doc.bufferViews {
        assert(v.byteOffset % 4 == 0)
    }
    actual := read_skin_glb(&bytes)?
    assert(actual.parts.len == 2 && actual.joints.len == 4)
    for k, part in &actual.parts {
        assert(part.idx.len == 3 && part.colors.len == 3)
        for i, color in &part.colors {
            inf := &actual.influences[k][i]
            original := &source.influences[k][i]
            sum := 0
            for j in 0..4 {
                assert(math.abs(color[j] - source.parts[k].colors[i][j]) <= 0.5 / 255 + 0.000001)
                assert(math.abs(inf.weights[j] - original.weights[j]) < 0.000016)
                assert(inf.weights[j] == 0 || inf.joints[j] == original.joints[j])
                sum += int(inf.weights[j] * 65535 + 0.5)
            }
            assert(sum == 65535)
        }
    }
    return ok
}

@test fun rest_skin_rejects_cycles_missing_weights_and_bad_colors() {
    for n in 0..5 {
        source := sample_rest()
        parents: list[int] = {-1, 0}
        switch n {
        case 0:
            parents[1] = 1
        case 1:
            parents.clear()
        case 2:
            source.influences.clear()
        case 3:
            source.parts[0].colors[1].x = 1.1
        case 4:
            source.joints[0].inverse_bind.x = {}
        }
        switch write_skin_glb(&source, &parents) {
        case ok:
            assert(false)
        case fail:
        }
    }
}
