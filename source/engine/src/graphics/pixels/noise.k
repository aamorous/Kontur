package pixels

import "std:math"
import "std:rand"

pub struct Noise {
    perm: u8[512]
    ready: bool
}

pub fun noise_seed(seed: u32 = 0) -> Noise {
    n: Noise
    for i in 0..256 {
        n.perm[i] = u8(i)
    }
    r := seed *% u32(2654435761) +% u32(0x9e3779b9)
    i := 255
    for i > 0 {
        r ^= r << 13
        r ^= r >> 17
        r ^= r << 5
        j := int(r % u32(i + 1))
        n.perm[i], n.perm[j] = n.perm[j], n.perm[i]
        i -= 1
    }
    for j in 0..256 {
        n.perm[256 + j] = n.perm[j]
    }
    n.ready = true
    return n
}

file fun fade(t: f32) -> f32 {
    return t * t * t * (t * (t * 6 - 15) + 10)
}

file fun grad(hash: u8, x, y: f32) -> f32 {
    switch hash & 7 {
    case 0:
        return x + y
    case 1:
        return -x + y
    case 2:
        return x - y
    case 3:
        return -x - y
    case 4:
        return x
    case 5:
        return -x
    case 6:
        return y
    default:
        return -y
    }
}

pub fun noise(n: *Noise, x, y: f32) -> f32 {
    if !n.ready {
        n = noise_seed()
    }
    if !(x >= -1e10 && x <= 1e10 && y >= -1e10 && y <= 1e10) {
        return 0.5
    }
    fx, fy := math.floor(x), math.floor(y)
    xi, yi := int(fx) & 255, int(fy) & 255
    xf, yf := x - fx, y - fy
    u, v := fade(xf), fade(yf)
    aa, ab := n.perm[int(n.perm[xi]) + yi], n.perm[int(n.perm[xi]) + yi + 1]
    ba, bb := n.perm[int(n.perm[xi + 1]) + yi], n.perm[int(n.perm[xi + 1]) + yi + 1]
    x1 := grad(aa, xf, yf) + (grad(ba, xf - 1, yf) - grad(aa, xf, yf)) * u
    x2 := grad(ab, xf, yf - 1) + (grad(bb, xf - 1, yf - 1) - grad(ab, xf, yf - 1)) * u
    return math.clamp((x1 + (x2 - x1) * v) * 0.5 + 0.5, f32(0), f32(1))
}

pub fun noise_layers(n: *Noise, x, y: f32, octaves: int = 4) -> f32 {
    sum, amp, frequency, total: f32 = 0, 1, 1, 0
    for i in 0..math.clamp(octaves, 1, 32) {
        sum += noise(*n, x * frequency, y * frequency) * amp
        total += amp
        amp *= 0.5
        frequency *= 2
    }
    return sum / total
}

pub fun clouds(n: *Noise, w, h: int, x, y: f32 = 0, scale: f32 = 1) -> Image or string {
    if !(x >= -1e8 && x <= 1e8 && y >= -1e8 && y <= 1e8 && scale >= 0 && scale <= 1e8) {
        return fail "pixels.clouds: неверные координаты или масштаб"
    }
    image := make(w, h)?
    for py in 0..image.h {
        for px in 0..image.w {
            v := noise_layers(*n, x + f32(px) / f32(image.w) * scale, y + f32(py) / f32(image.h) * scale)
            put(*image, px, py, rgba({v, v, v, 1}))
        }
    }
    return ok image
}

pub fun white_noise(rng: *rand.Rand, w, h: int, white: f32 = 0.5) -> Image or string {
    if !(white >= 0 && white <= 1) {
        return fail "pixels.white_noise: доля от 0 до 1"
    }
    image := make(w, h)?
    for y in 0..image.h {
        for x in 0..image.w {
            value := rand.float(*rng) < f64(white) ? u8(255) : u8(0)
            put(*image, x, y, {value, value, value, 255})
        }
    }
    return ok image
}

pub fun cells(rng: *rand.Rand, w, h, tile_size: int) -> Image or string {
    image := make(w, h)?
    tile := math.clamp(tile_size, 1, 16384)
    tx, ty := (image.w + tile - 1) / tile, (image.h + tile - 1) / tile
    seeds: list[vec2]
    seeds.reserve(tx * ty)
    for i in 0..tx * ty {
        seeds.push({f32(i % tx * tile) + f32(rand.float(*rng)) * f32(tile), f32(i / tx * tile) + f32(rand.float(*rng)) * f32(tile)})
    }
    for y in 0..image.h {
        for x in 0..image.w {
            cx, cy := x / tile, y / tile
            nearest := f32(3e38)
            for j in math.max(cy - 1, 0)..math.min(cy + 2, ty) {
                for i in math.max(cx - 1, 0)..math.min(cx + 2, tx) {
                    d := seeds[j * tx + i] - vec2{f32(x), f32(y)}
                    nearest = math.min(nearest, math.sqrt(d.x * d.x + d.y * d.y))
                }
            }
            value := math.min(nearest / f32(tile), f32(1))
            put(*image, x, y, rgba({value, value, value, 1}))
        }
    }
    return ok image
}
