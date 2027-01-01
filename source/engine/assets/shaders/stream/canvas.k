// Canvas positions are measured in screen units. Keep the UV interpolator
// at full precision so a 4K glyph atlas never samples the adjacent texel.
@shader
struct Vertex {
    pos: vec2
    uv: vec2
    color: vec4
}

struct Camera {
    view: vec4
}

@shader
struct Pixel {
    pos: position vec4
    uv: highp vec2
    color: mediump vec4
}

@vertex
fun project(v: Vertex, camera: uniform Camera) -> Pixel {
    x := 2.0 * v.pos.x / camera.view.x - 1.0
    y := 1.0 - 2.0 * v.pos.y / camera.view.y
    return Pixel{pos: vec4{x, y, 0, 1}, uv: v.uv, color: v.color}
}

@fragment
fun texture(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return sample(atlas, linear_sampler, p.uv) * p.color
}

fun glyph_alpha(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> f32 {
    distance := sample(atlas, linear_sampler, p.uv).r
    edge := max(fwidth(distance), 0.0001) * 0.7
    // The batch quantizes amount = 0.5 to 128/255, then uses 1 - amount.
    return p.color.a * smoothstep(0.49803922 - edge, 0.49803922 + edge, distance)
}

@fragment
fun text(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return vec4{p.color.rgb, glyph_alpha(p, atlas, linear_sampler)}
}

// These blends ignore source alpha for RGB. Zero coverage must leave the
// destination unchanged, so encode coverage in the source RGB instead.
@fragment
fun text_multiply(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return vec4{mix(vec3{1}, p.color.rgb, glyph_alpha(p, atlas, linear_sampler)), 0}
}

@fragment
fun text_light(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    return vec4{p.color.rgb * glyph_alpha(p, atlas, linear_sampler), 0}
}
