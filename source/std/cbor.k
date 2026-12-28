// RFC 8949 CBOR data model, definite lengths only. Tags, undefined, simple
// values other than false/true/null, and indefinite lengths are rejected.
// canonical=true uses core deterministic encoding: shortest arguments/floats,
// a single NaN (f97e00), and bytewise lexicographic encoded map-key order.
package cbor

import "std:binary"
import "std:math"
import "std:sort"
import "std:strings"

pub struct Unsigned {
    pub value: u64
}

// CBOR negative integer -1-value. This preserves -18446744073709551616,
// which cannot be represented by an i64. No integer passes through float.
pub struct Negative {
    pub value: u64
}

pub struct Bytes {
    pub value: string
}

pub struct Text {
    pub value: string
}

pub struct Array {
    pub items: list[Value]
}

pub struct Entry {
    pub key: Value
    pub value: Value
}

pub struct Map {
    pub items: list[Entry]
}

pub struct Bool {
    pub value: bool
}

pub struct Null {}

// Half/single precision input is widened exactly. NaN payloads/width are not
// part of this model; deterministic encoding normalizes every NaN to f97e00.
pub struct Float {
    pub value: f64
}

pub union Value {
    Unsigned,
    Negative,
    Bytes,
    Text,
    Array,
    Map,
    Bool,
    Null,
    Float
}

struct Limits {
    max_depth: int
    max_items: int
    max_bytes: int
    count: int
    canonical: bool
}

struct Cursor {
    at: int
    limits: Limits
}

struct Encoded_Key {
    wire: string
    index: int
}

fun limits(max_depth, max_items, max_bytes: int, canonical: bool) -> Limits or string {
    if max_depth <= 0 || max_depth > 256 || max_items <= 0 || max_bytes <= 0 {
        return fail "cbor: invalid limits"
    }
    return ok Limits{max_depth: max_depth, max_items: max_items, max_bytes: max_bytes, canonical: canonical}
}

fun room(out: &string, amount: int, bound: int) -> void or string {
    if amount < 0 || amount > bound - out.len {
        return fail "cbor: max_bytes exceeded"
    }
    return ok
}

fun head(out: *string, major: int, value: u64, bound: int) -> void or string {
    width := value < 24 ? 0 : (value <= 255 ? 1 : (value <= 65535 ? 2 : (value <= 4294967295 ? 4 : 8)))
    room(out, 1 + width, bound)?
    extra := width == 0 ? int(value) : (width == 1 ? 24 : (width == 2 ? 25 : (width == 4 ? 26 : 27)))
    out.push(u8(major * 32 + extra))
    if width == 1 {
        binary.write_u8(*out, u8(value))
    }
    if width == 2 {
        binary.write_u16_be(*out, u16(value))
    }
    if width == 4 {
        binary.write_u32_be(*out, u32(value))
    }
    if width == 8 {
        binary.write_u64_be(*out, value)
    }
    return ok
}

fun half(value: f64) -> int {
    bits := math.bits(value)
    sign := int(bits >> 63) * 32768
    exponent := int((bits >> 52) & 2047)
    fraction := bits & 0x000fffffffffffff
    if exponent == 2047 {
        return fraction == 0 ? sign + 0x7c00 : 0x7e00
    }
    if exponent == 0 {
        return fraction == 0 ? sign : -1
    }
    power := exponent - 1023
    if power >= -14 && power <= 15 {
        if (fraction & 0x000003ffffffffff) != 0 {
            return -1
        }
        return sign + (power + 15) * 1024 + int(fraction >> 42)
    }
    if power >= -24 && power < -14 {
        mantissa := (u64(1) << 52) | fraction
        shift := 28 - power
        if (mantissa & ((u64(1) << u64(shift)) - 1)) != 0 {
            return -1
        }
        return sign + int(mantissa >> u64(shift))
    }
    return -1
}

fun from_half(value: u16) -> f64 {
    sign := u32(value & 0x8000) << 16
    exponent := int((value >> 10) & 31)
    fraction := u32(value & 1023)
    if exponent == 31 {
        return f64(math.from_bits(sign | 0x7f800000 | (fraction << 13)))
    }
    if exponent == 0 {
        if fraction == 0 {
            return f64(math.from_bits(sign))
        }
        exponent = -14
        for (fraction & 1024) == 0 {
            fraction <<= 1
            exponent -= 1
        }
        return f64(math.from_bits(sign | (u32(exponent + 127) << 23) | ((fraction & 1023) << 13)))
    }
    return f64(math.from_bits(sign | (u32(exponent + 112) << 23) | (fraction << 13)))
}

fun write_float(out: *string, value: f64, canonical: bool, bound: int) -> void or string {
    if canonical {
        small := half(value)
        if small >= 0 {
            room(out, 3, bound)?
            out.push(u8(0xf9))
            binary.write_u16_be(*out, u16(small))
            return ok
        }
        // Avoid narrowing overflow; comparison after widening checks exactness,
        // including signed zero. Every f32 value is exactly representable in f64.
        if value >= -3.4028234663852886e38 && value <= 3.4028234663852886e38 {
            single := f32(value)
            if math.bits(f64(single)) == math.bits(value) {
                room(out, 5, bound)?
                out.push(u8(0xfa))
                binary.write_f32_be(*out, single)
                return ok
            }
        }
    }
    room(out, 9, bound)?
    out.push(u8(0xfb))
    binary.write_f64_be(*out, value)
    return ok
}

fun write_value(value: &Value, out: *string, bounds: *Limits, depth: int) -> void or string {
    if bounds.count >= bounds.max_items {
        return fail "cbor: max_items exceeded"
    }
    bounds.count += 1
    switch item in value {
    case Unsigned:
        head(*out, 0, item.value, bounds.max_bytes)?
    case Negative:
        head(*out, 1, item.value, bounds.max_bytes)?
    case Bytes:
        head(*out, 2, u64(item.value.len), bounds.max_bytes)?
        room(out, item.value.len, bounds.max_bytes)?
        out.push(item.value)
    case Text:
        if !strings.valid_utf8(item.value) {
            return fail "cbor: text is not valid UTF-8"
        }
        head(*out, 3, u64(item.value.len), bounds.max_bytes)?
        room(out, item.value.len, bounds.max_bytes)?
        out.push(item.value)
    case Array:
        if depth >= bounds.max_depth {
            return fail "cbor: max_depth exceeded"
        }
        if item.items.len > bounds.max_items - bounds.count {
            return fail "cbor: max_items exceeded"
        }
        head(*out, 4, u64(item.items.len), bounds.max_bytes)?
        for child in &item.items {
            write_value(child, *out, *bounds, depth + 1)?
        }
    case Map:
        if depth >= bounds.max_depth {
            return fail "cbor: max_depth exceeded"
        }
        if item.items.len > (bounds.max_items - bounds.count) / 2 {
            return fail "cbor: max_items exceeded"
        }
        head(*out, 5, u64(item.items.len), bounds.max_bytes)?
        if bounds.canonical {
            keys: list[Encoded_Key]
            bytes := 0
            for i, entry in &item.items {
                wire: string
                write_value(entry.key, *wire, *bounds, depth + 1)?
                if wire.len > bounds.max_bytes - out.len - bytes {
                    return fail "cbor: max_bytes exceeded"
                }
                bytes += wire.len
                keys.push(Encoded_Key{wire: wire, index: i})
            }
            sort.by(*keys, fun(a, b: &Encoded_Key) -> bool {
                return a.wire < b.wire
            })
            for i in 1..keys.len {
                if keys[i - 1].wire == keys[i].wire {
                    return fail "cbor: duplicate deterministic map key"
                }
            }
            for key in &keys {
                room(out, key.wire.len, bounds.max_bytes)?
                out.push(key.wire)
                write_value(item.items[key.index].value, *out, *bounds, depth + 1)?
            }
        } else {
            for entry in &item.items {
                write_value(entry.key, *out, *bounds, depth + 1)?
                write_value(entry.value, *out, *bounds, depth + 1)?
            }
        }
    case Bool:
        room(out, 1, bounds.max_bytes)?
        out.push(item.value ? u8(0xf5) : u8(0xf4))
    case Null:
        room(out, 1, bounds.max_bytes)?
        out.push(u8(0xf6))
    case Float:
        write_float(*out, item.value, bounds.canonical, bounds.max_bytes)?
    }
    return ok
}

pub fun encode(value: &Value, canonical: bool = false, max_depth: int = 128, max_items: int = 1048576, max_bytes: int = 16777216) -> string or string {
    bounds := limits(max_depth, max_items, max_bytes, canonical)?
    out: string
    write_value(value, *out, *bounds, 0)?
    return ok out
}

fun argument(data: &string, cursor: *Cursor, extra: int) -> u64 or string {
    if extra < 24 {
        return ok u64(extra)
    }
    if extra >= 28 {
        return fail "cbor: reserved or indefinite length argument"
    }
    width := extra == 24 ? 1 : (extra == 25 ? 2 : (extra == 26 ? 4 : 8))
    if width > data.len - cursor.at {
        return fail "cbor: truncated argument"
    }
    value: u64
    if width == 1 {
        value = u64(binary.read_u8(data, cursor.at)?)
    }
    if width == 2 {
        value = u64(binary.read_u16_be(data, cursor.at)?)
    }
    if width == 4 {
        value = u64(binary.read_u32_be(data, cursor.at)?)
    }
    if width == 8 {
        value = binary.read_u64_be(data, cursor.at)?
    }
    cursor.at += width
    if cursor.limits.canonical && ((width == 1 && value < 24) || (width == 2 && value <= 255) || (width == 4 && value <= 65535) || (width == 8 && value <= 4294967295)) {
        return fail "cbor: non-shortest argument"
    }
    return ok value
}

fun read_value(data: &string, cursor: *Cursor, depth: int) -> Value or string {
    if cursor.at >= data.len {
        return fail "cbor: truncated value"
    }
    if cursor.limits.count >= cursor.limits.max_items {
        return fail "cbor: max_items exceeded"
    }
    cursor.limits.count += 1
    start := cursor.at
    initial := int(data[cursor.at])
    cursor.at += 1
    major, extra := initial >> 5, initial & 31
    if major == 6 {
        return fail "cbor: semantic tags are not supported"
    }
    if major == 7 {
        if extra == 20 || extra == 21 {
            return ok Bool{value: extra == 21}
        }
        if extra == 22 {
            return ok Null{}
        }
        if extra < 25 || extra > 27 {
            return fail "cbor: unsupported simple or indefinite value"
        }
        width := extra == 25 ? 2 : (extra == 26 ? 4 : 8)
        if width > data.len - cursor.at {
            return fail "cbor: truncated float"
        }
        value: f64
        if width == 2 {
            value = from_half(binary.read_u16_be(data, cursor.at)?)
        }
        if width == 4 {
            value = f64(binary.read_f32_be(data, cursor.at)?)
        }
        if width == 8 {
            value = binary.read_f64_be(data, cursor.at)?
        }
        cursor.at += width
        if cursor.limits.canonical {
            wire: string
            write_float(*wire, value, true, 9)?
            unsafe {
                if wire != data[start..cursor.at] {
                    return fail "cbor: non-shortest or noncanonical float"
                }
            }
        }
        return ok Float{value: value}
    }
    number := argument(data, *cursor, extra)?
    if major == 0 {
        return ok Unsigned{value: number}
    }
    if major == 1 {
        return ok Negative{value: number}
    }
    if major == 2 || major == 3 {
        if number > u64(data.len - cursor.at) {
            return fail "cbor: truncated byte or text string"
        }
        end := cursor.at + int(number)
        value: string
        unsafe {
            value = data[cursor.at..end].clone()
        }
        cursor.at = end
        if major == 2 {
            return ok Bytes{value: value}
        }
        if !strings.valid_utf8(&value) {
            return fail "cbor: text is not valid UTF-8"
        }
        return ok Text{value: value}
    }
    if depth >= cursor.limits.max_depth {
        return fail "cbor: max_depth exceeded"
    }
    remaining := cursor.limits.max_items - cursor.limits.count
    if major == 4 {
        if number > u64(remaining) {
            return fail "cbor: max_items exceeded"
        }
        if number > u64(data.len - cursor.at) {
            return fail "cbor: truncated array"
        }
        items: list[Value]
        for _ in 0..int(number) {
            items.push(read_value(data, *cursor, depth + 1)?)
        }
        return ok Array{items: items}
    }
    if major == 5 {
        if number > u64(remaining / 2) {
            return fail "cbor: max_items exceeded"
        }
        if number > u64((data.len - cursor.at) / 2) {
            return fail "cbor: truncated map"
        }
        items: list[Entry]
        previous: string
        for i in 0..int(number) {
            key_start := cursor.at
            key := read_value(data, *cursor, depth + 1)?
            if cursor.limits.canonical {
                wire: string
                unsafe {
                    wire = data[key_start..cursor.at].clone()
                }
                if i > 0 && previous >= wire {
                    return fail "cbor: unordered or duplicate deterministic map key"
                }
                previous = wire.take()
            }
            value := read_value(data, *cursor, depth + 1)?
            items.push(Entry{key: key, value: value})
        }
        return ok Map{items: items}
    }
    return fail "cbor: unknown major type"
}

// A complete single CBOR item is required. Use an outer array for a sequence;
// trailing bytes, truncation, and unsupported data-model variants are errors.
pub fun decode(data: &string, canonical: bool = false, max_depth: int = 128, max_items: int = 1048576, max_bytes: int = 16777216) -> Value or string {
    bounds := limits(max_depth, max_items, max_bytes, canonical)?
    if data.len > max_bytes {
        return fail "cbor: max_bytes exceeded"
    }
    cursor := Cursor{limits: bounds}
    value := read_value(data, *cursor, 0)?
    if cursor.at != data.len {
        return fail "cbor: trailing bytes after value"
    }
    return ok value
}

// Convenient i64 conversion; the explicit union still covers the full CBOR
// range when this conversion reports an integer outside i64.
pub fun integer(value: int) -> Value {
    if value >= 0 {
        return Unsigned{value: u64(value)}
    }
    return Negative{value: u64(-(value + 1))}
}

pub fun as_integer(value: &Value) -> int or string {
    switch item in value {
    case Unsigned:
        if item.value > 9223372036854775807 {
            return fail "cbor: integer outside i64"
        }
        return ok int(item.value)
    case Negative:
        if item.value > 9223372036854775807 {
            return fail "cbor: integer outside i64"
        }
        return ok -int(item.value) - 1
    default:
        return fail "cbor: expected integer"
    }
}
