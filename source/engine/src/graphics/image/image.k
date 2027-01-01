package image

import "std:os"
import "assets"
import "system"
import "engine:internal/render"
import kimg "./native.h"

// The native allocation has a single owner. clone is forbidden by @drop;
// upload borrows it synchronously, and no raw view escapes this package.
pub struct Bitmap {
    pub width, height: int
    data: ptr[u8]
    bytes: u64
}

@drop
file fun release(b: *Bitmap) {
    unsafe {
        kimg.release(b.data)
    }
    b.data = {}
    b.bytes = 0
    b.width = 0
    b.height = 0
}

file fun valid(b: &Bitmap) -> bool {
    return b.data != {} && b.width > 0 && b.height > 0 && b.width <= 16384 && b.height <= 16384 && u64(b.width) * u64(b.height) * 4 == b.bytes
}

// Adopts a single malloc-compatible RGBA8 allocation without copying. On error,
// ownership stays with the caller. After success the caller must detach its old
// owner; retaining or freeing another owner of the same pointer is invalid.
pub fun adopt_rgba(width, height: int, pixels: ptr[u8], length: int) -> Bitmap or string {
    if pixels == {} || width < 1 || height < 1 || width > 16384 || height > 16384 ||
    length < 4 || u64(width) * u64(height) * 4 != u64(length) {
        return fail "image.adopt_rgba: dimensions do not match the RGBA8 allocation"
    }
    return ok {width: width, height: height, data: pixels, bytes: u64(length)}
}

pub fun decode(data: &string, max_bytes: u64 = 67108864, max_edge: int = 0) -> Bitmap or string {
    if data.len == 0 || data.len > 2147483647 || max_bytes == 0 || max_edge < 0 || max_edge > 16384 {
        return fail "image.decode: неверная длина данных, лимит памяти или размер изображения"
    }
    width, height, status: i32
    length: u64
    unsafe {
        pixels := kimg.decode(ptr[void](data), data.len, max_bytes, i32(max_edge), addr(width), addr(height), addr(length), addr(status))
        if pixels == {} {
            return fail "image.decode: {string(kimg.message(status))}"
        }
        return ok {width: int(width), height: int(height), data: pixels, bytes: length}
    }
}

pub fun load(path: &string, max_bytes: u64 = 67108864) -> Bitmap or string {
    data := assets.read(path)?
    return decode(&data, max_bytes)
}

pub fun upload(b: &Bitmap, linear: bool = true, mipmaps: bool = false) -> render.Texture or string {
    if !valid(b) {
        return fail "image.upload: размеры не соответствуют буферу RGBA8"
    }
    unsafe {
        return system.texture(b.width, b.height, b.data[0..int(b.bytes)], linear, mipmaps)
    }
}

pub fun pixel(b: &Bitmap, x, y: int) -> u8[4]? {
    if !valid(b) || x < 0 || y < 0 || x >= b.width || y >= b.height {
        return none
    }
    at := (y * b.width + x) * 4
    unsafe {
        return {b.data[at], b.data[at + 1], b.data[at + 2], b.data[at + 3]}
    }
}

// An explicit owning copy for CPU processing; ordinary loading/upload does not copy pixels.
pub fun pixels_copy(b: &Bitmap) -> list[u8] or string {
    if !valid(b) {
        return fail "image.pixels_copy: неверный Bitmap"
    }
    unsafe {
        return ok b.data[0..int(b.bytes)].clone()
    }
}
