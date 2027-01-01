// RGBA8 levels use the graphics APIs' floor-halving rule in both axes.
package texmip

import "std:math"

// Zero indicates invalid dimensions. Includes the 1x1 tail for mipmapped textures.
pub fun byte_count(width, height: int, mipmaps: bool = true) -> int {
    if width < 1 || height < 1 || width > 16384 || height > 16384 {
        return 0
    }
    w := width
    h := height
    total := w * h * 4
    for mipmaps && (w > 1 || h > 1) {
        w = math.max(1, w / 2)
        h = math.max(1, h / 2)
        total += w * h * 4
    }
    return total
}

// Average straight-alpha RGBA in premultiplied space. Fully transparent
// neighbours must not tint a visible edge, even for the smallest mip.
fun filtered_box(p: &list[u8], base, stride, x0, y0, x1, y1: int) -> u8[4] {
    r, g, b, alpha: int
    for y in y0..y1 {
        at := base + (y * stride + x0) * 4
        for x in x0..x1 {
            a := int(p[at + 3])
            r += int(p[at]) * a
            g += int(p[at + 1]) * a
            b += int(p[at + 2]) * a
            alpha += a
            at += 4
        }
    }
    if alpha == 0 {
        return {}
    }
    count := (x1 - x0) * (y1 - y0)
    return {u8((r + alpha / 2) / alpha), u8((g + alpha / 2) / alpha), u8((b + alpha / 2) / alpha), u8((alpha + count / 2) / count)}
}

// A 2x2 box is the common case. Equal nonzero alpha cancels, so opaque
// textures need neither variable-size loops nor three integer divisions.
file fun even_level(p: *list[u8], start, width, height: int) {
    for y in 0..height / 2 {
        a := start + y * width * 8
        b := a + width * 4
        for x in 0..width / 2 {
            aa := int(p[a + 3])
            ab := int(p[a + 7])
            ba := int(p[b + 3])
            bb := int(p[b + 7])
            alpha := aa + ab + ba + bb
            if aa == ab && aa == ba && aa == bb && aa != 0 {
                for c in 0..3 {
                    sum := int(p[a + c]) + int(p[a + c + 4]) + int(p[b + c]) + int(p[b + c + 4])
                    p.push(u8((sum + 2) / 4))
                }
            } else if alpha == 0 {
                p.push(0)
                p.push(0)
                p.push(0)
            } else {
                for c in 0..3 {
                    sum := int(p[a + c]) * aa + int(p[a + c + 4]) * ab + int(p[b + c]) * ba + int(p[b + c + 4]) * bb
                    p.push(u8((sum + alpha / 2) / alpha))
                }
            }
            p.push(u8((alpha + 2) / 4))
            a += 8
            b += 8
        }
    }
}

// Append one level to a buffer ending with a width x height source image.
// The last column and row of an odd image participate in filtering too.
pub fun append_level(pixels: *list[u8], width, height: int) -> void or string {
    size := byte_count(width, height, false)
    if size == 0 || size > pixels.len || size == 4 {
        return fail "texmip: missing source pixels or already at the last level"
    }
    w := math.max(1, width / 2)
    h := math.max(1, height / 2)
    start := pixels.len - size
    pixels.reserve(pixels.len + w * h * 4)
    if width % 2 == 0 && height % 2 == 0 {
        even_level(*pixels, start, width, height)
        return ok
    }
    for y in 0..h {
        y0 := y * height / h
        y1 := (y + 1) * height / h
        for x in 0..w {
            color := filtered_box(pixels, start, width, x * width / w, y0, (x + 1) * width / w, y1)
            for c in 0..4 {
                pixels.push(color[c])
            }
        }
    }
    return ok
}

pub fun append_chain(pixels: *list[u8], width, height: int) -> void or string {
    size := byte_count(width, height)
    if size == 0 || pixels.len != width * height * 4 {
        return fail "texmip: expected one RGBA8 image"
    }
    pixels.reserve(size)
    w := width
    h := height
    for w > 1 || h > 1 {
        append_level(*pixels, w, h)?
        w = math.max(1, w / 2)
        h = math.max(1, h / 2)
    }
    return ok
}
