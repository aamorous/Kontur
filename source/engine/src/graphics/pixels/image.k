// Owned RGBA8, top-to-bottom rows. CPU operations never use frame temp memory.
package pixels

import "std:math"

pub struct Image {
    pub w, h: int
    pub pixels: list[u8]
}

pub fun valid(image: &Image) -> bool {
    return image.w > 0 && image.h > 0 && image.w <= 16384 && image.h <= 16384 && image.pixels.len == image.w * image.h * 4
}

pub fun make(w, h: int, color: &vec4 = {}, max_bytes: int = 67108864) -> Image or string {
    // As in Odin, nonpositive dimensions become one. Check before multiplying.
    width, height := math.max(w, 1), math.max(h, 1)
    if width > 16384 || height > 16384 || max_bytes < 4 || width > max_bytes / 4 / height {
        return fail "pixels.make: неверные размеры или превышен лимит памяти"
    }
    image: Image = {w: width, h: height}
    image.pixels.reserve(width * height * 4)
    bytes := rgba(color)
    for i in 0..width * height {
        for c in 0..4 {
            image.pixels.push(bytes[c])
        }
    }
    return ok image
}

file fun channel(c: f32) -> u8 {
    return !(c > 0) ? u8(0) : c >= 1 ? u8(255) : u8(c * 255 + 0.5)
}

fun rgba(color: &vec4) -> u8[4] {
    return {
        channel(color.x), channel(color.y), channel(color.z), channel(color.w)
    }
}

fun put(image: *Image, x, y: int, color: u8[4]) {
    at := (y * image.w + x) * 4
    for c in 0..4 {
        image.pixels[at + c] = color[c]
    }
}

pub fun set(image: *Image, x, y: int, color: &vec4) {
    if !valid(image) || x < 0 || y < 0 || x >= image.w || y >= image.h {
        return
    }
    put(*image, x, y, rgba(color))
}

pub fun get(image: &Image, x, y: int) -> vec4 {
    if !valid(image) || x < 0 || y < 0 || x >= image.w || y >= image.h {
        return {}
    }
    at := (y * image.w + x) * 4
    return {
        f32(image.pixels[at]) / 255, f32(image.pixels[at + 1]) / 255, f32(image.pixels[at + 2]) / 255, f32(image.pixels[at + 3]) / 255
    }
}

pub fun fill(image: *Image, x, y, w, h: int, color: &vec4) {
    if !valid(image) || w <= 0 || h <= 0 || x >= image.w || y >= image.h {
        return
    }
    // Clip negative origins before adding widths; no signed overflow even for MIN/MAX.
    left, top, width, height := x, y, w, h
    if left < 0 {
        if left <= -width {
            return
        }
        width += left
        left = 0
    }
    if top < 0 {
        if top <= -height {
            return
        }
        height += top
        top = 0
    }
    right, bottom := left + math.min(width, image.w - left), top + math.min(height, image.h - top)
    bytes := rgba(color)
    for yy in top..bottom {
        for xx in left..right {
            put(*image, xx, yy, bytes)
        }
    }
}

fun mix(a, b: &vec4, t: f32) -> vec4 {
    return a + (b - a) * math.clamp(t, f32(0), f32(1))
}

pub fun gradient(w, h: int, from, to: &vec4, degrees: f32 = 90) -> Image or string {
    if !(degrees >= -1e10 && degrees <= 1e10) {
        return fail "pixels.gradient: неверный угол"
    }
    image := make(w, h)?
    angle := degrees * 0.017453292519943295
    dx, dy := math.cos(angle), math.sin(angle)
    span := math.abs(dx) * f32(image.w - 1) + math.abs(dy) * f32(image.h - 1)
    lo := math.min(f32(0), dx * f32(image.w - 1)) + math.min(f32(0), dy * f32(image.h - 1))
    for y in 0..image.h {
        for x in 0..image.w {
            t := span > 0 ? (f32(x) * dx + f32(y) * dy - lo) / span : f32(0)
            put(*image, x, y, rgba(mix(from, to, t)))
        }
    }
    return ok image
}

pub fun gradient_radial(w, h: int, inner, outer: &vec4, density: f32 = 0) -> Image or string {
    return radial(w, h, inner, outer, density, false)
}

pub fun gradient_box(w, h: int, inner, outer: &vec4, density: f32 = 0) -> Image or string {
    return radial(w, h, inner, outer, density, true)
}

file fun radial(w, h: int, inner, outer: &vec4, density: f32, square: bool) -> Image or string {
    if !(density >= 0 && density <= 1) {
        return fail "pixels.gradient: плотность от 0 до 1"
    }
    image := make(w, h)?
    radius := f32(math.min(image.w, image.h)) / 2
    for y in 0..image.h {
        for x in 0..image.w {
            dx, dy := f32(x) + 0.5 - f32(image.w) / 2, f32(y) + 0.5 - f32(image.h) / 2
            distance := square ? math.max(math.abs(dx) / (f32(image.w) / 2), math.abs(dy) / (f32(image.h) / 2)) : math.sqrt(dx * dx + dy * dy) / radius
            put(*image, x, y, rgba(mix(inner, outer, (distance - density) / math.max(1 - density, f32(0.0001)))))
        }
    }
    return ok image
}

pub fun checkerboard(w, h, cell_w, cell_h: int, a, b: &vec4) -> Image or string {
    image := make(w, h)?
    cw, ch := math.max(cell_w, 1), math.max(cell_h, 1)
    first, second := rgba(a), rgba(b)
    for y in 0..image.h {
        for x in 0..image.w {
            put(*image, x, y, (x / cw + y / ch) % 2 == 0 ? first : second)
        }
    }
    return ok image
}
