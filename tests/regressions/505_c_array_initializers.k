// не для: web
import native "505_c_array_initializers.h"

fun tick(value: *i32) -> i32 {
    value += 1
    return value
}

@test fun c_array_literal_before_a_side_effect() {
    value: i32
    sample := native.KonturArraySample{values: {1, 2, 3}, tag: tick(*value)}
    assert(sample.values[0] == 1 && sample.values[1] == 2 && sample.values[2] == 3)
    assert(sample.tag == 1 && value == 1)
}

@test fun c_array_literal_evaluates_members_once() {
    value: i32
    sample := native.KonturArraySample{values: {value, tick(*value), value}, tag: tick(*value)}
    assert(sample.values[0] == 0 && sample.values[1] == 1 && sample.values[2] == 1)
    assert(sample.tag == 2 && value == 2)
}

@test fun c_array_literal_preserves_named_field_order() {
    value: i32
    sample := native.KonturArraySample{tag: tick(*value), values: {value, tick(*value), value}}
    assert(sample.values[0] == 1 && sample.values[1] == 2 && sample.values[2] == 2)
    assert(sample.tag == 1 && value == 2)
}

@test fun c_array_literal_zero_fills_omitted_members() {
    value: i32
    sample := native.KonturArraySample{values: {tick(*value)}, tag: tick(*value)}
    assert(sample.values[0] == 1 && sample.values[1] == 0 && sample.values[2] == 0)
    assert(sample.tag == 2 && value == 2)
}

@test fun c_array_literal_without_side_effects_still_works() {
    sample := native.KonturArraySample{values: {1, 2, 3}, tag: 4}
    assert(sample.values[0] == 1 && sample.values[1] == 2 && sample.values[2] == 3)
    assert(sample.tag == 4)
}
