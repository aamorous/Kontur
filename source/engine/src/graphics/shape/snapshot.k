package shape

import "std:math"
import "engine:internal/render"

// A small CPU export for flat vector art such as launcher thumbnails. No GPU
// readback, active window or screen content is needed. Output is top down with
// premultiplied channels, least-significant byte first (R, G, B, A).
pub fun flat_pixels(c: &Canvas, width, height: int) -> list[u32] or string {
    if width < 1 || width > 4096 || height < 1 || height > 4096 {
        return fail "shape.flat_pixels: неверный размер"
    }
    out: list[u32]
    out.reserve(width * height)
    for i in 0..width * height {
        out.push(u32(0))
    }
    for batch in &c.batches {
        if batch.pass != none || batch.texture != (render.Texture{}) || batch.clipped ||
        batch.effect.kind != render.EffectKind.None || batch.blend != render.Blend.Alpha ||
        batch.material != render.Material.Texture {
            return fail "shape.flat_pixels: нужны однослойные цветные примитивы без текстур, эффектов и отсечения"
        }
        if batch.first < 0 || batch.count < 0 || batch.count % 3 != 0 || batch.first > c.indices.len - batch.count ||
        batch.vertex_first < 0 || batch.vertex_count < 0 || batch.vertex_first > c.vertices.len - batch.vertex_count {
            return fail "shape.flat_pixels: повреждён диапазон"
        }
        for i in 0..batch.count / 3 {
            vertices: FlatVertex[3]
            for j in 0..3 {
                local_index := int(c.indices[batch.first + i * 3 + j])
                if local_index >= batch.vertex_count {
                    return fail "shape.flat_pixels: индекс за границей пакета"
                }
                v := &c.vertices[batch.vertex_first + local_index]
                if !(math.abs(v.pos.x) < 1e6 && math.abs(v.pos.y) < 1e6) {
                    return fail "shape.flat_pixels: некорректная координата"
                }
                vertices[j] = {int(math.round(v.pos.x * 16)), int(math.round(v.pos.y * 16)), v.rgba}
            }
            flat_triangle(*out, width, height, vertices[0], vertices[1], vertices[2])
        }
    }
    return ok out
}

struct FlatVertex {
    x, y: int
    color: u32
}

// Four subpixel bits and the top-left rule make a shared edge belong to
// exactly one triangle, including translucent layers and mirrored geometry.
@inline fun flat_edge(a, b: FlatVertex, x, y: int) -> int =
(b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)

@inline fun flat_bias(a, b: FlatVertex) -> int =
b.y < a.y || b.y == a.y && b.x > a.x ? 0 : 1

@inline fun flat_channel(a, b, d, shift: u32, i, j, k, area: int) -> int {
    x := int((a >> shift) & 255)
    y := int((b >> shift) & 255)
    z := int((d >> shift) & 255)
    return x == y && x == z ? x : (i * x + j * y + k * z + area / 2) / area
}

@inline fun over_channel(src, dst, alpha: int) -> u32 =
u32((src * alpha + dst * (255 - alpha) + 127) / 255)

fun flat_triangle(out: *list[u32], w, h: int, a, second, third: FlatVertex) {
    signed := flat_edge(a, second, third.x, third.y)
    if signed == 0 {
        return
    }
    b := signed > 0 ? second : third
    d := signed > 0 ? third : second
    area := math.abs(signed)
    left := math.max(0, math.min(a.x, math.min(b.x, d.x)) / 16)
    right := math.min(w, math.max(a.x, math.max(b.x, d.x)) / 16 + 1)
    top := math.max(0, math.min(a.y, math.min(b.y, d.y)) / 16)
    bottom := math.min(h, math.max(a.y, math.max(b.y, d.y)) / 16 + 1)
    if left >= right || top >= bottom {
        return
    }
    threshold_a := flat_bias(b, d)
    threshold_b := flat_bias(d, a)
    threshold_d := flat_bias(a, b)
    solid := a.color == b.color && b.color == d.color && a.color >> 24 == 255
    for y in top..bottom {
        i := flat_edge(b, d, left * 16 + 8, y * 16 + 8)
        j := flat_edge(d, a, left * 16 + 8, y * 16 + 8)
        for x in left..right {
            k := area - i - j
            if i >= threshold_a && j >= threshold_b && k >= threshold_d {
                at := w * y + x
                if solid {
                    out[at] = a.color
                } else {
                    dst := out[at]
                    alpha := flat_channel(a.color, b.color, d.color, 24, i, j, k, area)
                    r := flat_channel(a.color, b.color, d.color, 0, i, j, k, area)
                    g := flat_channel(a.color, b.color, d.color, 8, i, j, k, area)
                    blue := flat_channel(a.color, b.color, d.color, 16, i, j, k, area)
                    out[at] = over_channel(r, int(dst & 255), alpha) |
                    (over_channel(g, int((dst >> 8) & 255), alpha) << 8) |
                    (over_channel(blue, int((dst >> 16) & 255), alpha) << 16) |
                    (over_channel(255, int(dst >> 24), alpha) << 24)
                }
            }
            i += (b.y - d.y) * 16
            j += (d.y - a.y) * 16
        }
    }
}
