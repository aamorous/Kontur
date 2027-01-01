// All variants share the same atlas addressing and SDF edge convention.
// Constant arguments select the sampler path and text blend at build time.
@shader
struct Vertex {
    pos: vec2
    uv: vec2
    color: vec4
}

struct EffectBlock {
    view: vec4
    parameters: vec4
    color: vec4
    region: vec4
    texel: vec4
}

@shader
struct Pixel {
    pos: position vec4
    uv: highp vec2
    color: mediump vec4
    pixel: highp vec2
}

@vertex
fun project(v: Vertex, camera: uniform EffectBlock) -> Pixel {
    x := 2.0 * v.pos.x / camera.view.x - 1.0
    y := 1.0 - 2.0 * v.pos.y / camera.view.y
    point := v.pos * camera.texel.zw / camera.view.xy
    return Pixel{pos: vec4{x, y, 0, 1}, uv: v.uv, color: v.color, pixel: point}
}

fun pixel_at(camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool, uv: vec2) -> mediump vec4 {
    // Only sample inside this glyph or sprite, even on a rotated/empty region.
    lo := min(camera.region.xy, camera.region.zw) + camera.texel.xy * 0.5
    hi := max(lo, max(camera.region.xy, camera.region.zw) - camera.texel.xy * 0.5)
    c := sample(atlas, linear_sampler, clamp(uv, lo, hi))
    if sdf {
        w := max(fwidth(c.r), 0.0001) * 0.7
        return vec4{1, 1, 1, smoothstep(0.49803922 - w, 0.49803922 + w, c.r)}
    }
    return c
}

fun picture_px(camera: EffectBlock) -> vec2 {
    return camera.texel.xy * camera.parameters.z
}

fun smooth_at(camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool, linear: bool, uv: vec2) -> vec4 {
    if linear {
        return pixel_at(camera, atlas, linear_sampler, sdf, uv)
    }
    p := uv / camera.texel.xy - 0.5
    f := fract(p)
    b := (floor(p) + 0.5) * camera.texel.xy
    tl := pixel_at(camera, atlas, linear_sampler, sdf, b)
    tr := pixel_at(camera, atlas, linear_sampler, sdf, b + vec2{camera.texel.x, 0})
    bl := pixel_at(camera, atlas, linear_sampler, sdf, b + vec2{0, camera.texel.y})
    br := pixel_at(camera, atlas, linear_sampler, sdf, b + camera.texel.xy)
    return mix(mix(tl, tr, f.x), mix(bl, br, f.x), f.y)
}

// Each effect computes an unpremultiplied colour. Multiplication uses white
// as its identity, while additive lighting uses black.
fun multiply_glyph(c: mediump vec4) -> mediump vec4 {
    return vec4{mix(vec3{1}, c.rgb, c.a), 0}
}

fun light_glyph(c: mediump vec4) -> mediump vec4 {
    return vec4{c.rgb * c.a, 0}
}

fun blur(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool, linear: bool) -> mediump vec4 {
    amount := camera.parameters.x
    if amount <= 0.0 {
        return pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    }
    spacing := picture_px(camera) * (0.5 + 2.5 * amount)
    sum := vec4{0}
    total := 0.0
    for y in -2..3 {
        row := 3.0 - abs(f32(y))
        // Each row sums [1, 2, 3, 2, 1]. Accumulate once per row so
        // normalisation keeps the original division and rounding.
        total += row * 9.0
        for x in -2..3 {
            weight := (3.0 - abs(f32(x))) * row
            at := p.uv + vec2{f32(x), f32(y)} * spacing
            sum += smooth_at(camera, atlas, linear_sampler, sdf, linear, at) * weight
        }
    }
    // At full strength the original pixel contributes nothing.
    blurred := sum / total * p.color
    if amount >= 0.25 {
        return blurred
    }
    c: mediump vec4 = pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    return mix(c, blurred, smoothstep(0.0, 0.25, amount))
}

fun dissolve(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    c: mediump vec4 = pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    flat_fill := abs(camera.region.z - camera.region.x) < camera.texel.x * 0.5
    cell := flat_fill ? floor(p.pixel / 3.0) : floor(p.uv / picture_px(camera))
    noise := fract(sin(dot(cell, vec2{12.9898, 78.233})) * 43758.5453)
    amount := camera.parameters.x
    if noise < amount {
        return vec4{0}
    }
    if noise < amount + 0.08 && amount > 0.0 {
        color: mediump vec4 = camera.color
        c.rgb = color.rgb
    }
    return c
}

fun flash(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    c: mediump vec4 = pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    amount: mediump f32 = camera.parameters.x
    color: mediump vec4 = camera.color
    c.rgb = mix(c.rgb, color.rgb, amount)
    return c
}

fun grade(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    c: mediump vec4 = pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    amount := camera.parameters.x
    dx := vec2{camera.texel.x, 0}
    dy := vec2{0, camera.texel.y}
    neighbors := pixel_at(camera, atlas, linear_sampler, sdf, p.uv + dx).rgb
    neighbors += pixel_at(camera, atlas, linear_sampler, sdf, p.uv - dx).rgb
    neighbors += pixel_at(camera, atlas, linear_sampler, sdf, p.uv + dy).rgb
    neighbors += pixel_at(camera, atlas, linear_sampler, sdf, p.uv - dy).rgb
    rgb := c.rgb + (c.rgb - neighbors * 0.25 * p.color.rgb) * 0.55
    luma := dot(rgb, vec3{0.3, 0.59, 0.11})
    rgb = mix(vec3{luma}, rgb, 1.0 - 0.22 * amount)
    rgb += vec3{-0.04, -0.016, 0.047} * (1.0 - min(luma / 0.55, 1.0)) * amount
    return vec4{clamp(rgb, 0.0, 1.0), c.a}
}

fun gray(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    c: mediump vec4 = pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    amount: mediump f32 = camera.parameters.x
    g := dot(c.rgb, vec3{0.299, 0.587, 0.114})
    c.rgb = mix(c.rgb, vec3{g}, amount)
    return c
}

fun outline(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    c: mediump vec4 = pixel_at(camera, atlas, linear_sampler, sdf, p.uv) * p.color
    px := picture_px(camera)
    dx := vec2{px.x, 0}
    dy := vec2{0, px.y}
    right := pixel_at(camera, atlas, linear_sampler, sdf, p.uv + dx).a
    left := pixel_at(camera, atlas, linear_sampler, sdf, p.uv - dx).a
    down := pixel_at(camera, atlas, linear_sampler, sdf, p.uv + dy).a
    up := pixel_at(camera, atlas, linear_sampler, sdf, p.uv - dy).a
    a := max(max(right, left), max(down, up))
    mask := (1.0 - step(0.5, c.a)) * step(0.5, a)
    color: mediump vec4 = camera.color
    return mix(c, vec4{color.rgb, camera.parameters.x * p.color.a}, mask)
}

fun sharp(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    px := p.uv / camera.texel.xy
    s := 1.0 / max(fwidth(px), vec2{0.0001})
    d := fract(px) - 0.5
    edge := max(0.5 - 0.5 / s, vec2{0})
    f := (d - clamp(d, -edge, edge)) * s + 0.5
    return pixel_at(camera, atlas, linear_sampler, sdf, (floor(px) + f) * camera.texel.xy) * p.color
}

fun sway(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    local_uv := (p.uv - camera.region.xy) / max(camera.region.zw - camera.region.xy, camera.texel.xy)
    up := 1.0 - local_uv.y
    color: mediump vec4 = camera.color
    gust := 0.5 + 0.5 * sin(camera.parameters.y * 0.8 - color.g * 6.2831853)
    t := camera.parameters.y + color.r * 40.0
    swing := sin(t * 1.7) * 0.6 + sin(t * 3.1 + 2.0) * 0.25
    dx := (0.5 + swing) * (0.4 + 0.6 * gust * gust) * up * up * camera.parameters.x * 2.0
    uv := p.uv - vec2{floor(dx + 0.5) * camera.texel.x, 0}
    return pixel_at(camera, atlas, linear_sampler, sdf, uv) * p.color
}

fun wave(p: Pixel, camera: EffectBlock, atlas: texture2D, linear_sampler: sampler, sdf: bool) -> mediump vec4 {
    px := picture_px(camera)
    uv := p.uv
    uv.x += sin(uv.y / px.y * 0.35 + camera.parameters.y * 3.0) * px.x * 1.5 * camera.parameters.x
    return pixel_at(camera, atlas, linear_sampler, sdf, uv) * p.color
}

@fragment
fun blur_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return blur(p, camera, atlas, linear_sampler, false, false)
}

@fragment
fun blur_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return blur(p, camera, atlas, linear_sampler, false, false)
}

@fragment
fun blur_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return blur(p, camera, atlas, linear_sampler, true, false)
}

@fragment
fun blur_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(blur(p, camera, atlas, linear_sampler, true, false))
}

@fragment
fun blur_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(blur(p, camera, atlas, linear_sampler, true, false))
}

@fragment
fun blur_linear_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return blur(p, camera, atlas, linear_sampler, false, true)
}

@fragment
fun blur_linear_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return blur(p, camera, atlas, linear_sampler, false, true)
}

@fragment
fun blur_linear_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return blur(p, camera, atlas, linear_sampler, true, true)
}

@fragment
fun blur_linear_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(blur(p, camera, atlas, linear_sampler, true, true))
}

@fragment
fun blur_linear_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(blur(p, camera, atlas, linear_sampler, true, true))
}

@fragment
fun dissolve_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return dissolve(p, camera, atlas, linear_sampler, false)
}

@fragment
fun dissolve_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    c := dissolve(p, camera, atlas, linear_sampler, false)
    if c.a == 0.0 {
        c.rgb = vec3{1}
    }
    return c
}

@fragment
fun dissolve_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return dissolve(p, camera, atlas, linear_sampler, true)
}

@fragment
fun dissolve_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(dissolve(p, camera, atlas, linear_sampler, true))
}

@fragment
fun dissolve_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(dissolve(p, camera, atlas, linear_sampler, true))
}

@fragment
fun flash_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return flash(p, camera, atlas, linear_sampler, false)
}

@fragment
fun flash_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return flash(p, camera, atlas, linear_sampler, false)
}

@fragment
fun flash_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return flash(p, camera, atlas, linear_sampler, true)
}

@fragment
fun flash_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(flash(p, camera, atlas, linear_sampler, true))
}

@fragment
fun flash_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(flash(p, camera, atlas, linear_sampler, true))
}

@fragment
fun grade_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return grade(p, camera, atlas, linear_sampler, false)
}

@fragment
fun grade_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return grade(p, camera, atlas, linear_sampler, false)
}

@fragment
fun grade_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return grade(p, camera, atlas, linear_sampler, true)
}

@fragment
fun grade_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(grade(p, camera, atlas, linear_sampler, true))
}

@fragment
fun grade_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(grade(p, camera, atlas, linear_sampler, true))
}

@fragment
fun gray_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return gray(p, camera, atlas, linear_sampler, false)
}

@fragment
fun gray_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return gray(p, camera, atlas, linear_sampler, false)
}

@fragment
fun gray_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return gray(p, camera, atlas, linear_sampler, true)
}

@fragment
fun gray_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(gray(p, camera, atlas, linear_sampler, true))
}

@fragment
fun gray_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(gray(p, camera, atlas, linear_sampler, true))
}

@fragment
fun outline_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return outline(p, camera, atlas, linear_sampler, false)
}

@fragment
fun outline_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return outline(p, camera, atlas, linear_sampler, false)
}

@fragment
fun outline_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return outline(p, camera, atlas, linear_sampler, true)
}

@fragment
fun outline_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(outline(p, camera, atlas, linear_sampler, true))
}

@fragment
fun outline_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(outline(p, camera, atlas, linear_sampler, true))
}

@fragment
fun sharp_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sharp(p, camera, atlas, linear_sampler, false)
}

@fragment
fun sharp_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sharp(p, camera, atlas, linear_sampler, false)
}

@fragment
fun sharp_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sharp(p, camera, atlas, linear_sampler, true)
}

@fragment
fun sharp_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(sharp(p, camera, atlas, linear_sampler, true))
}

@fragment
fun sharp_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(sharp(p, camera, atlas, linear_sampler, true))
}

@fragment
fun sway_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sway(p, camera, atlas, linear_sampler, false)
}

@fragment
fun sway_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sway(p, camera, atlas, linear_sampler, false)
}

@fragment
fun sway_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sway(p, camera, atlas, linear_sampler, true)
}

@fragment
fun sway_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(sway(p, camera, atlas, linear_sampler, true))
}

@fragment
fun sway_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(sway(p, camera, atlas, linear_sampler, true))
}

@fragment
fun wave_texture(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return wave(p, camera, atlas, linear_sampler, false)
}

@fragment
fun wave_texture_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return wave(p, camera, atlas, linear_sampler, false)
}

@fragment
fun wave_sdf(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return wave(p, camera, atlas, linear_sampler, true)
}

@fragment
fun wave_sdf_multiply(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return multiply_glyph(wave(p, camera, atlas, linear_sampler, true))
}

@fragment
fun wave_sdf_light(p: Pixel, camera: uniform EffectBlock, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return light_glyph(wave(p, camera, atlas, linear_sampler, true))
}
