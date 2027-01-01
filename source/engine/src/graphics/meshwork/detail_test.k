package meshwork

import "std:math"

@test fun lowering_tessellation_keeps_caps_matched_and_retains_the_same_palette() {
    for detail in &{
        f32(0), f32(0.24), f32(0.44), f32(0.65), f32(1)
    } {
        f := Form{detail: detail}
        count := segments(&f, 24)
        assert(count >= 4 && count <= 24)
        if detail == 0 || detail == 1 {
            assert(count == 24)
        }
        cone(*f, {0, 0, 0}, {0, 1, 0}, 1, 0.5, 0xe2ddee, 24)
        assert(f.indices.len == count * 12)
        for v in &f.vertices {
            assert(v.uv == f.vertices[0].uv)
            assert(math.abs(math.length(v.pos.xz) - (1 - 0.5 * v.pos.y)) < 0.00001 || math.length(v.pos.xz) == 0)
        }
        ellipsoid(*f, {}, {1, 2, 3}, 0x275132, 90, 22, 10)
        torus(*f, {}, {0, 1, 0}, 1, 0.1, 0xcba456, 32, 7)
        for i in &f.indices {
            assert(int(i) < f.vertices.len)
        }
        for v in &f.vertices {
            assert(math.abs(math.length(v.normal) - 1) < 0.001)
        }
        assert(f.keys.len == 3)
    }
}

@test fun palette_is_a_snapshot_in_material_order() {
    form: Form
    first := material(*form, 0xaabcde, 255)
    _ = material(*form, 0xfee187, 0)
    assert(material(*form, 0xaabcde, 255) == first)
    swatches := palette(&form)
    assert(swatches.len == 2 && swatches[0] == 0xffaabcde && swatches[1] == 0xfee187)
    swatches[0] = 0
    assert(form.keys[0] == 0xffaabcde)
}
