// std:binary — checked binary numbers in raw byte strings.
// Offsets and widths count bytes. Reads reject invalid ranges before indexing;
// writers append the exact wire representation, including NUL and bytes >=128.
package binary

import "std:math"

fun read_unsigned(data: &string, at: int, width: int, little: bool) -> u64 or string {
    // Subtraction avoids overflow in at + width for untrusted offsets.
    if at < 0 || at > data.len || width > data.len - at {
        return fail "binary: read is outside the byte string"
    }
    value: u64
    for i in 0..width {
        shift := little ? i * 8 : (width - i - 1) * 8
        value |= u64(data[at + i]) << u64(shift)
    }
    return ok value
}

@safe extern fun k_String_push_uint(out: *string, value: u64, width: int, little: bool)

@inline
fun write_unsigned(out: *string, value: u64, width: int, little: bool) {
    k_String_push_uint(*out, value, width, little)
}

pub fun read_u8(data: &string, at: int) -> u8 or string {
    return ok u8(read_unsigned(data, at, 1, true)?)
}

pub fun write_u8(out: *string, value: u8) {
    out.push(value)
}

pub fun read_u16_le(data: &string, at: int) -> u16 or string {
    return ok u16(read_unsigned(data, at, 2, true)?)
}

pub fun write_u16_le(out: *string, value: u16) {
    write_unsigned(*out, u64(value), 2, true)
}

pub fun read_u32_le(data: &string, at: int) -> u32 or string {
    return ok u32(read_unsigned(data, at, 4, true)?)
}

pub fun write_u32_le(out: *string, value: u32) {
    write_unsigned(*out, u64(value), 4, true)
}

pub fun read_u64_le(data: &string, at: int) -> u64 or string {
    return ok u64(read_unsigned(data, at, 8, true)?)
}

pub fun write_u64_le(out: *string, value: u64) {
    write_unsigned(*out, u64(value), 8, true)
}

pub fun read_i32_le(data: &string, at: int) -> i32 or string {
    return ok (read_u32_le(data, at)?) as i32
}

pub fun write_i32_le(out: *string, value: i32) {
    write_u32_le(*out, value as u32)
}

pub fun read_f32_le(data: &string, at: int) -> f32 or string {
    return ok math.from_bits(read_u32_le(data, at)?)
}

pub fun write_f32_le(out: *string, value: f32) {
    write_u32_le(*out, math.bits(value))
}

pub fun read_f64_le(data: &string, at: int) -> f64 or string {
    return ok math.from_bits(read_u64_le(data, at)?)
}

pub fun write_f64_le(out: *string, value: f64) {
    write_u64_le(*out, math.bits(value))
}

pub fun read_u16_be(data: &string, at: int) -> u16 or string {
    return ok u16(read_unsigned(data, at, 2, false)?)
}

pub fun write_u16_be(out: *string, value: u16) {
    write_unsigned(*out, u64(value), 2, false)
}

pub fun read_u32_be(data: &string, at: int) -> u32 or string {
    return ok u32(read_unsigned(data, at, 4, false)?)
}

pub fun write_u32_be(out: *string, value: u32) {
    write_unsigned(*out, u64(value), 4, false)
}

pub fun read_u64_be(data: &string, at: int) -> u64 or string {
    return ok u64(read_unsigned(data, at, 8, false)?)
}

pub fun write_u64_be(out: *string, value: u64) {
    write_unsigned(*out, u64(value), 8, false)
}

pub fun read_i32_be(data: &string, at: int) -> i32 or string {
    return ok (read_u32_be(data, at)?) as i32
}

pub fun write_i32_be(out: *string, value: i32) {
    write_u32_be(*out, value as u32)
}

pub fun read_f32_be(data: &string, at: int) -> f32 or string {
    return ok math.from_bits(read_u32_be(data, at)?)
}

pub fun write_f32_be(out: *string, value: f32) {
    write_u32_be(*out, math.bits(value))
}

pub fun read_f64_be(data: &string, at: int) -> f64 or string {
    return ok math.from_bits(read_u64_be(data, at)?)
}

pub fun write_f64_be(out: *string, value: f64) {
    write_u64_be(*out, math.bits(value))
}

// Private primitives for compiler-generated, schema-specific encoders and
// decoders. Storage uses fixed floats. RPC and typed TCP use compact floats.
struct ValueReader {
    at: int
    budget: int
}

@safe extern fun k_String_push_field(out: *string, value: u64, width: int, little: bool, prefix: int)

@inline
fun write_fixed(out: *string, value: u64, width: int) {
    k_String_push_uint(*out, value, width, true)
}

@inline
fun read_fixed(data: &string, reader: *ValueReader, width: int, value: *u64) -> bool {
    if width > data.len - reader.at {
        return false
    }
    result: u64
    unsafe {
        bytes := ptr[u8](data) + reader.at
        for i in 0..width {
            result |= u64(bytes[i]) << u64(8 * i)
        }
    }
    reader.at += width
    value = result
    return true
}

// f32/f64 compact fields. ZigZag tags 0..127 encode small exact integers,
// 128 is negative zero, and 128+n is an n-byte IEEE payload with low zero
// bytes omitted. The original bits also carry infinities and NaN payloads.
@inline
fun write_float(out: *string, bits: u64, width: int, number: f64) {
    // Every short integer tag and negative zero have a zero low byte
    // in both IEEE formats. Otherwise the full payload is unavoidable.
    if (bits & 255) != 0 {
        k_String_push_field(*out, bits, width, true, 128 + width)
        return
    }
    if bits == (u64(1) << u64(8 * width - 1)) {
        out.push(u8(128))
        return
    }
    if number >= -64 && number < 64 {
        whole := int(number)
        if f64(whole) == number {
            tag := whole < 0 ? -2 * whole - 1 : 2 * whole
            out.push(u8(tag))
            return
        }
    }
    payload := bits >> 8
    count := width - 1
    if count > 4 && (payload & 0xffffffff) == 0 {
        payload >>= 32
        count -= 4
    }
    if count > 2 && (payload & 65535) == 0 {
        payload >>= 16
        count -= 2
    }
    if count > 1 && (payload & 255) == 0 {
        payload >>= 8
        count -= 1
    }
    k_String_push_field(*out, payload, count, true, 128 + count)
}

@inline
fun read_float(data: &string, reader: *ValueReader, width: int, bits: *u64) -> bool {
    if reader.at >= data.len {
        return false
    }
    tag := int(data[reader.at])
    reader.at += 1
    if tag < 128 {
        whole := (tag >> 1) ^ -(tag & 1)
        bits = width == 8 ? math.bits(f64(whole)) : u64(math.bits(f32(whole)))
        return true
    }
    if tag == 128 {
        bits = u64(1) << u64(8 * width - 1)
        return true
    }
    // Use the schema's constant width for a full payload.
    if tag == 128 + width {
        return read_fixed(data, *reader, width, *bits) && (bits & 255) != 0
    }
    count := tag - 128
    payload: u64
    if count > width || !read_fixed(data, *reader, count, *payload) || (payload & 255) == 0 {
        return false
    }
    bits = payload << u64(8 * (width - count))
    return true
}

@inline
fun write_varuint(out: *string, value: u64) {
    rest := value
    for rest >= 128 {
        out.push(u8((rest & 127) | 128))
        rest >>= 7
    }
    out.push(u8(rest))
}

@inline
fun read_varuint(data: &string, reader: *ValueReader, value: *u64) -> bool {
    if reader.at >= data.len {
        return false
    }
    first := data[reader.at]
    reader.at += 1
    if first < 128 {
        value = u64(first)
        return true
    }
    return read_varuint_tail(data, *reader, *value, first)
}

// The continuation bit of first is set. A zero final group would be a
// non-minimal encoding. Only one payload bit fits in the tenth group.
fun read_varuint_tail(data: &string, reader: *ValueReader, value: *u64, first: u8) -> bool {
    result := u64(first & 127)
    for i in 1..10 {
        if reader.at >= data.len {
            return false
        }
        byte := data[reader.at]
        reader.at += 1
        if i == 9 && byte > 1 {
            return false
        }
        result |= u64(byte & 127) << u64(7 * i)
        if byte < 128 {
            if byte == 0 {
                return false
            }
            value = result
            return true
        }
    }
    return false
}

@inline
fun zigzag(value: int) -> u64 {
    sign: u64 = value < 0 ? 0xffffffffffffffff : 0
    return ((value as u64) << 1) ^ sign
}

@inline
fun write_int(out: *string, value: int) {
    write_varuint(*out, zigzag(value))
}

// Each item needs at least one byte. Reserve only on the first field so
// nested lists retain geometric growth. Eight single-byte ZigZag codes fit
// one little-endian write. Leave mixed groups and the tail to the scalar path.
fun write_ints(out: *string, items: &list[int]) {
    if out.len == 0 && items.len >= 8 {
        out.reserve(items.len + 10)
    }
    write_varuint(*out, u64(items.len))
    i := 0
    for items.len - i >= 8 {
        codes: u64
        word: u64
        for j in 0..8 {
            code := zigzag(items[i + j])
            codes |= code
            word |= code << u64(8 * j)
        }
        if codes >= 128 {
            break
        }
        write_fixed(*out, word, 8)
        i += 8
    }
    for k in i..items.len {
        write_int(*out, items[k])
    }
}

@inline
fun read_int(data: &string, reader: *ValueReader, value: *int) -> bool {
    bits: u64
    if !read_varuint(data, *reader, *bits) {
        return false
    }
    value = int(bits >> 1) ^ -int(bits & 1)
    return true
}

// read_count has checked the allocation budget. The input check below
// proves both bounds while consuming the one-byte prefix. At the first
// continuation bit the scalar reader takes over, including validation.
fun read_ints(data: &string, reader: *ValueReader, items: *list[int]) -> bool {
    i := 0
    if items.len == 0 {
        return true
    }
    if items.len > data.len - reader.at {
        return false
    }
    unsafe {
        bytes := ptr[u8](data) + reader.at
        target := addr(items[0])
        for i < items.len {
            code := bytes[i]
            if code >= 128 {
                break
            }
            target[i] = int(code >> 1) ^ -int(code & 1)
            i += 1
        }
    }
    reader.at += i
    for j in i..items.len {
        if !read_int(data, *reader, *items[j]) {
            return false
        }
    }
    return true
}

@inline
fun write_block(out: *string, count: int, bytes: &string) {
    // Reserve the first large field before its variable-width length.
    // Otherwise a small prefix can double the room needed for the bytes.
    if out.len == 0 && bytes.len >= 128 {
        out.reserve(bytes.len + 10)
    }
    write_varuint(*out, u64(count))
    out.push(bytes)
}

@inline
fun write_bytes(out: *string, bytes: &string) {
    write_block(*out, bytes.len, bytes)
}

// Every element uses at least a byte. Check the available input and the
// estimated allocation before allocating or iterating by a received count.
@inline
fun read_count(data: &string, reader: *ValueReader, item_size: int, count: *int) -> bool {
    n: u64
    if !read_varuint(data, *reader, *n) || n > u64(data.len - reader.at) || n > u64(reader.budget / item_size) {
        return false
    }
    count = int(n)
    reader.budget -= count * item_size
    return true
}

@inline
fun read_bytes(data: &string, reader: *ValueReader, bytes: *string) -> bool {
    count: int
    if !read_count(data, *reader, 1, *count) {
        return false
    }
    if count > 0 {
        bytes = data[reader.at..reader.at + count].clone()
        reader.at += count
    }
    return true
}
