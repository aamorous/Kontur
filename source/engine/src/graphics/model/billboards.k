package model

import "std:math"

fun radius_code(half_width, radius_limit: f32) -> f32 {
    return math.clamp(math.floor(126 * (half_width / radius_limit) + 0.5), f32(1), f32(126)) / 127
}

// Instance a unit card with exactly the width it will have once baked
// into a batch with other cards. The return value is a half-width.
pub fun axial_half_width(half_width, radius_limit: f32) -> f32 {
    if !(radius_limit > 0 && radius_limit < 1.0e30 && half_width > 0 && half_width <= radius_limit) {
        return 0
    }
    return radius_code(half_width, radius_limit) * (radius_limit * (127.0 / 126))
}

// A stand of axial cutouts shares a mesh, a material and the view basis.
// Store the signed half-width in the packed X normal and a top/bottom
// marker in Y. Using an exact SNORM step here lets the shader undo the
// conservative, diagonal bounds without moving the centre of a sprite.
// lo is the lower-left UV, hi the upper-right. Reverse U for a mirror.
pub fun axial_card(g: *Geometry, foot: vec3, height, half_width, radius_limit: f32, lo, hi: vec2, occlusion: vec2 = {}) -> void or string {
    if !(radius_limit > 0 && radius_limit < 1.0e30 && half_width > 0 && half_width <= radius_limit && height > 0 && height < 1.0e30) {
        return fail "model.axial_card: проверьте высоту, полуширину и предел радиуса"
    }
    start := u32(g.vertices.len)
    x := radius_code(half_width, radius_limit)
    y := math.sqrt(1 - x * x)
    extent := x * (radius_limit * (127.0 / 126)) * 1.35
    for row in 0..2 {
        for side in 0..2 {
            sign := f32(2 * side - 1)
            pos := foot + vec3{sign * extent, f32(row) * height, sign * extent}
            uv := vec2{side == 0 ? lo.x : hi.x, row == 0 ? lo.y : hi.y}
            g.vertices.push({pos: pos, normal: {sign * x, row == 0 ? -y : y, 0}, uv: uv, occlusion: row == 0 ? occlusion.x : occlusion.y})
        }
    }
    for index in &{
        start, start + 1, start + 3, start, start + 3, start + 2
    } {
        g.indices.push(index)
    }
    return ok
}

// A tapered cutout occupies a single triangle. The profile must fit the
// triangle as well as its atlas rectangle. At the base allow 19% extra
// width for a spire, 75% for a broad canopy. Invert for a narrow trunk.
// At 1.375 heights the tip extends beyond the chart. surface.k
// uses the same factors, clipping samples outside the original rectangle.
// X remains exact after SNORM quantization. The signs of Y and Z encode
// the tip and direction. Their magnitude ordering identifies the width.
pub fun axial_triangle(g: *Geometry, foot: vec3, height, half_width, radius_limit: f32, lo, hi: vec2,
    occlusion: vec2 = {}, wide: bool = false, inverted: bool = false) -> void or string {
    if !(radius_limit > 0 && radius_limit < 1.0e30 && half_width > 0 && half_width <= radius_limit && height > 0 && height < 1.0e30) {
        return fail "model.axial_triangle: проверьте высоту, полуширину и предел радиуса"
    }
    x := radius_code(half_width, radius_limit)
    q := math.sqrt(1 - x * x)
    y, z := wide ? q * 0.6 : q * 0.8, wide ? q * 0.8 : q * 0.6
    width := wide ? f32(1.75) : 1.1875
    edge := x * (radius_limit * (127.0 / 126)) * 1.35 * width
    for i in 0..3 {
        tip := i == 2
        sign := i == 0 ? f32(-1) : 1
        h := tip ? f32(1.375) : 0
        v := inverted ? 1 - h : h
        u := tip ? f32(0.5) : 0.5 + sign * width * 0.5
        d := tip ? f32(0) : sign * edge
        g.indices.push(u32(g.vertices.len))
        g.vertices.push({
            pos: foot + vec3{d, v * height, d},
            normal: {sign * x, tip ? y : -y, inverted ? -z : z},
            uv: lo + (hi - lo) * vec2{u, v},
            occlusion: math.saturate(occlusion.x + (occlusion.y - occlusion.x) * v)
        })
    }
    return ok
}

// An axial card follows camera azimuth. Near the zenith, lean just the
// ends away from each other so an overhead view still shows a footprint.
// sqrt(1 + 0.88^2) < 1.35, including for reflected views and submeshes.
fun axial_instance(axis: vec3, radius: f32) -> vec4 {
    horizontal := math.length(axis.xz)
    right := horizontal < 0.00001 ? vec2{1, 0} : vec2{-axis.z, axis.x} / horizontal
    lean := 0.88 * math.smoothstep(f32(0.54), 0.997, math.abs(axis.y))
    return {right.x, right.y, radius * (127.0 / 126), axis.y > 0 ? -lean : lean}
}
