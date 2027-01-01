package meshfmt

import "std:math"

@test fun skin_packed_weights_and_interleaved_colors() -> void or string {
    for width in 1..3 {
        component := width == 1 ? 5121 : 5123
        doc: GDoc
        stride := 4 + 8 * width
        doc.bufferViews.push({byteLength: stride * 2, byteStride: stride})
        doc.accessors.push({bufferView: 0, type: "VEC4", count: 2, componentType: 5121})
        doc.accessors.push({bufferView: 0, byteOffset: 4, type: "VEC4", count: 2, componentType: component, normalized: true})
        doc.accessors.push({bufferView: 0, byteOffset: 4 + 4 * width, type: "VEC3", count: 2, componentType: component, normalized: true})
        bytes: string
        for i in 0..2 {
            for joint in 0..4 {
                bytes.push(u8(joint))
            }
            for value in &int[8] {
                64, 191, 0, 0, i * 255, 127, 0, 19
            } {
                for _ in 0..width {
                    bytes.push(u8(value))
                }
            }
        }
        buffers: list[string]
        buffers.push(bytes)
        p: GPrimitive
        p.attributes["JOINTS_0"] = 0
        p.attributes["WEIGHTS_0"] = 1
        influences := skin_influences(&doc, &buffers, &p, 2, 4)?
        assert(influences.len == 2 && influences[1].joints[1] == 1)
        assert(math.abs(influences[0].weights.x - f32(64) / 255) < 0.00001)
        assert(math.abs(influences[1].weights.y - f32(191) / 255) < 0.00001)
        rgb := vertex_colors(&doc, &buffers, 2, 2)?
        assert(rgb[0].x == 0 && rgb[1].x == 1 && rgb[1].w == 1)
        doc.accessors[2].type = "VEC4"
        rgba := vertex_colors(&doc, &buffers, 2, 2)?
        assert(math.abs(rgba[1].w - f32(19) / 255) < 0.00001)
        doc.accessors[1].normalized = false
        switch skin_influences(&doc, &buffers, &p, 2, 4) {
        case ok:
            assert(false)
        case fail:
        }
        doc.accessors[2].normalized = false
        switch vertex_colors(&doc, &buffers, 2, 2) {
        case ok:
            assert(false)
        case fail:
        }
    }
    return ok
}
