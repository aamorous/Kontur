package meshfmt

import "std:binary"

fun u32le(data: &string, at: int) -> u32 {
    switch result_value in binary.read_u32_le(data, at) {
    case ok:
        value := result_value
        return value
    case fail:
        reason := result_value
        panic(reason)
    }
}

fun f32le(data: &string, at: int) -> f32 {
    switch result_value_1 in binary.read_f32_le(data, at) {
    case ok:
        value := result_value_1
        return value
    case fail:
        reason := result_value_1
        panic(reason)
    }
}

fun put_u32(out: *string, value: u32) {
    binary.write_u32_le(*out, value)
}

fun put_f32(out: *string, value: f32) {
    binary.write_f32_le(*out, value)
}

fun put_vec3(out: *string, value: &vec3) {
    put_f32(*out, value.x)
    put_f32(*out, value.y)
    put_f32(*out, value.z)
}
