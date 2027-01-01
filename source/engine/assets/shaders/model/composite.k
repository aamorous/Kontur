// The sky and the scene composite use the same fullscreen geometry.
@shader
struct Vertex {
    pos: vec2
    uv: vec2
}

@shader
struct Pixel {
    pos: position vec4
    uv: vec2
}

struct Background {
    top: vec4
    bottom: vec4
    params: vec4
    destination: vec4
    grade: vec4
    ray_right: vec4
    ray_up: vec4
    ray_forward: vec4
    source: vec4
    weather: vec4
    ink: vec4
    sky_effects: vec4
    skirt: vec4
    terrain: vec4
}

struct Sky {
    top: vec4
    bottom: vec4
    grade: vec4
    ray_right: vec4
    ray_up: vec4
    ray_forward: vec4
    source: vec4
    weather: vec4
    sky_effects: vec4
    skirt: vec4
    terrain: vec4
}

@vertex
fun project(v: Vertex) -> Pixel {
    // The optional depth-tested sky uses LEQUAL at the far plane.
    return Pixel{pos: vec4{v.pos, 1, 1}, uv: v.uv}
}

// A linear transform commutes with alpha blending, including transparent and
// emissive surfaces. Keep the neutral path exactly equal to the original.
fun grade_color(rgb: vec3, grade: vec2) -> vec3 {
    if grade.x == 0.0 && grade.y == 0.0 {
        return rgb
    }
    luminance := dot(rgb, vec3{0.2126, 0.7152, 0.0722})
    return mix(rgb, vec3{luminance}, grade.x) * (1.0 - grade.y)
}

// Equal-area projection of a stationary upper hemisphere. Stars don't
// follow cloud parallax. No polar singularity, extra texture or draw.
fun moonlight(background: Sky, ray: vec3) -> vec3 {
    moon := -background.source.xyz
    angle := length(ray - moon)
    disc := 1.0 - smoothstep(0.0077, 0.0104, angle)
    halo := 1.0 / (1.0 + 700.0 * angle * angle)
    light := (vec3{0.86, 0.85, 0.81} * disc + vec3{0.18, 0.22, 0.29} * halo) * smoothstep(-0.012, 0.047, moon.y)
    sector := ray.xz * inversesqrt(max(1.0, 1.0 + ray.y)) * 107.0
    cell := floor(sector)
    rnd := fract(cell.xyx * vec3{0.1031, 0.11369, 0.13787})
    rnd += dot(rnd, rnd.yzx + 19.19)
    rnd = fract((rnd.xxy + rnd.yzz) * rnd.zyx)
    offset := fract(sector) - (0.23 + 0.54 * rnd.xy)
    star := smoothstep(0.949, 1.0, rnd.z) * (1.0 - smoothstep(0.01, 0.217, length(offset)))
    return light + vec3{0.47, 0.51, 0.60} * star * smoothstep(0.035, 0.30, ray.y)
}

// Optional bands in the two free channels of the cloud sheet. Each ray
// intersects concentric rings in world space. Unlike the cloud field,
// these shift with the camera altitude and stay fixed as the wind turns.
fun skyline_coord(background: Sky, dir: vec3, eye: vec3, radius: f32) -> vec2 {
    along := dot(eye.xz, dir.xz)
    travel := sqrt(max(0.0, radius * radius + along * along - dot(eye.xz, eye.xz))) - along
    intercept := eye + dir * travel
    azimuth := atan(intercept.z, intercept.x + 0.000001) * 0.159154943 + 0.5
    rise := intercept.y / radius
    v := (rise + 0.079) * 2.5
    if background.terrain.w > 0.0 {
        // Rational projection is linear near eye level but retains the
        // basin below a summit and high rock faces on the approach.
        v = 0.5 + 0.619 * rise / (0.26 + abs(rise))
    }
    return vec2{azimuth, clamp(v, 0.003, 0.997)}
}

// Use the base level on the longitude seam. Bias toward the base on
// older devices that cannot choose an explicit fragment mip level.
fun skyline_sample(clouds: texture2D, cloud_sampler: sampler, legacy: bool, uv: vec2) -> vec4 {
    if legacy {
        return sample_bias(clouds, cloud_sampler, uv, -12.0)
    }
    return sample_lod(clouds, cloud_sampler, uv, 0.0)
}

fun skyline_color(
    background: Sky, clouds: texture2D, cloud_sampler: sampler, legacy: bool,
    ray: vec3, sky: vec3, celestial: vec3, forward: f32, air: f32
) -> vec3 {
    intensity := background.sky_effects.z
    if background.terrain.w >= 32.0 && ray.y < -0.76 {
        return mix(sky, background.skirt.rgb, background.skirt.a)
    }
    if intensity <= 0.0 || abs(ray.y) > 0.76 {
        return sky
    }
    eye := vec3{background.ray_right.w, background.sky_effects.w, background.ray_up.w}
    if background.terrain.w > 0.0 {
        eye = background.terrain.xyz
    }
    dir := ray / max(length(ray.xz), 0.0001)
    local_uv := skyline_coord(background, dir, eye, 1.0)
    if background.terrain.w >= 32.0 {
        local_uv.y = max(local_uv.y, 1.5 / background.terrain.w)
    }
    front := skyline_sample(clouds, cloud_sampler, legacy, local_uv).b
    back := skyline_sample(clouds, cloud_sampler, legacy, skyline_coord(background, dir, eye, 2.61)).a
    terrain := max(front, back)
    amount := terrain * intensity
    amount *= 1.0 - 0.67 * air - 0.42 * pow(forward, 24.0)
    far_color := background.bottom.rgb * vec3{0.515, 0.641, 0.819}
    near_color := background.bottom.rgb * vec3{0.438, 0.571, 0.684}
    if background.terrain.w > 0.0 {
        // In a measured panorama the front channel includes land below
        // the viewer. Preserve differences in woodland and exposure there.
        basin := smoothstep(-0.01, 0.26, -ray.y)
        far_color = background.bottom.rgb * vec3{0.571, 0.658, 0.732}
        near_color = background.bottom.rgb * mix(vec3{0.411, 0.516, 0.553}, vec3{0.339, 0.416, 0.345}, basin)
    }
    band := mix(far_color, near_color, smoothstep(0.22, 0.65, front))
    backdrop := sky
    if background.terrain.w >= 32.0 {
        // The measured bands encode *contrast*, not transmittance.
        // A misty ridge still blocks the solar disc, moon and stars.
        // Use the existing filtered edge and keep the diffuse sunset.
        backdrop -= celestial * smoothstep(0.0, 0.04, terrain)
    }
    view_color := mix(backdrop, band, clamp(amount, 0.0, 1.0))
    // Blend at the surveyed end of the local mesh. The first blue row
    // travels with the inner panorama, using its existing azimuth.
    if background.terrain.w >= 32.0 && background.skirt.a > 0.0 {
        edge := vec2{local_uv.x, 0.5 / background.terrain.w}
        code := skyline_sample(clouds, cloud_sampler, legacy, edge).b
        start := 1.6 * (code - 0.5)
        foot := 1.0 - smoothstep(start - 0.014, start + 0.047, ray.y)
        view_color = mix(view_color, background.skirt.rgb, foot * background.skirt.a)
    }
    return view_color
}

fun environment_sky(
    background: Sky, clouds: texture2D, cloud_sampler: sampler, legacy: bool,
    uv: vec2, gradient_y: f32, covered: bool
) -> vec3 {
    if background.ray_forward.w < 0.5 {
        paper := mix(background.top.rgb, background.bottom.rgb, gradient_y)
        u := background.ray_forward.x + (uv.x - 0.5) * background.ray_forward.y
        if background.ray_forward.w < 0.0 {
            tc := background.ray_right.xy + vec2{u, gradient_y} * background.ray_right.zw
            plate := sample(clouds, cloud_sampler, tc).rgb
            paper = mix(paper, plate, -background.ray_forward.w)
        }
        if background.ray_forward.z > 0.0 {
            p := vec3{u, gradient_y, 1.0}
            a := vec2{dot(p, background.ray_up.xyz), dot(p, background.source.xyz)}
            b := vec2{dot(p, background.weather.xyz), dot(p, background.sky_effects.xyz)}
            d := min(a, b)
            edge := background.source.w > 0.5 ? 1.0 - 0.5 * length(a - b) : min(d.x, d.y)
            spread := background.ray_up.w
            paper *= 1.0 - background.ray_forward.z * smoothstep(-spread, spread, edge)
        }
        return paper
    }
    ray := normalize(background.ray_forward.xyz + (2.0 * uv.x - 1.0) * background.ray_right.xyz + (1.0 - 2.0 * uv.y) * background.ray_up.xyz)
    altitude := max(ray.y, 0.0)
    // Intersect a distant layer in direction space. The eye offset is in
    // cloud-layer heights. Translation vanishes toward the horizon.
    layer := normalize(ray + vec3{background.ray_right.w, 0.0, background.ray_up.w} * altitude)
    xz := vec2{dot(layer.xz, background.weather.zw), dot(layer.xz, vec2{-background.weather.w, background.weather.z})}
    sheet := vec2{atan(xz.y, xz.x + 0.000001) * 0.159154943 + 0.5, acos(clamp(layer.y, 0.0, 1.0)) * 0.636619772}
    cloud := sample(clouds, cloud_sampler, sheet).rg
    // Keep the implicit texture derivatives in uniform control flow on WebGPU.
    // An opaque foreground only needs the coordinates and sample above.
    if covered {
        return vec3{0.0}
    }
    zenith := sqrt(smoothstep(-0.025, 0.88, ray.y))
    sky := mix(background.bottom.rgb, background.top.rgb, zenith)
    sun := background.source.xyz
    day := background.source.w
    rain := background.weather.x
    twilight := background.weather.y
    cosine := clamp(dot(ray, sun), -1.0, 1.0)
    forward := max(cosine, 0.0)
    clear := 1.0 - rain
    air := pow(forward, 3.0) * (1.0 - zenith * 0.72) * twilight * clear
    sky = mix(sky, vec3{1.0, 0.62, 0.34}, air * 0.69)

    visible := smoothstep(-0.015, 0.13, ray.y)
    coverage := mix(cloud.r, 0.68 + 0.32 * cloud.r, rain) * visible
    source_visible := smoothstep(-0.012, 0.04, sun.y) * clear
    solar_color := mix(vec3{1.0, 0.93, 0.79}, vec3{1.0, 0.65, 0.36}, twilight)
    halo := pow(forward, 28.0) * 0.22 + pow(forward, 360.0) * 0.31
    disc := smoothstep(0.99992, 0.999975, cosine)
    sky += solar_color * source_visible * (halo + disc)
    celestial := solar_color * source_visible * disc

    if background.sky_effects.x > 0.0 {
        lunar := moonlight(background, ray) * visible * clear * background.sky_effects.x
        sky += lunar
        celestial += lunar
    }
    cloud_base := mix(vec3{0.032, 0.043, 0.077}, mix(vec3{0.44, 0.51, 0.62}, vec3{0.31, 0.34, 0.41}, rain), day)
    cloud_top := mix(vec3{0.082, 0.098, 0.147}, mix(vec3{0.99, 0.98, 0.93}, vec3{0.66, 0.70, 0.76}, rain), day)
    cloud_top = mix(cloud_top, mix(vec3{0.67, 0.54, 0.56}, vec3{1.0, 0.72, 0.46}, forward), twilight * clear * 0.84)
    cloud_light := mix(cloud_base, cloud_top, clamp(cloud.g * 1.16 + 0.05, 0.0, 1.0))
    cloud_light += vec3{0.39, 0.41, 0.52} * (background.ray_forward.w - 1.0)
    haze := background.sky_effects.y
    belt := haze * (1.0 - smoothstep(0.044, 0.14 + 0.25 * haze, ray.y))
    // Fade to the same cool ground haze below the mountains, retaining
    // brighter skylight behind the crest and through the passes.
    if background.sky_effects.z > 0.0 {
        clear_air := smoothstep(-0.028, 0.184, ray.y) * background.sky_effects.z
        sky += background.bottom.rgb * vec3{0.47, 0.34, 0.31} * clear_air * (1.0 - zenith)
    }
    air_color := mix(mix(sky, cloud_light, coverage), background.bottom.rgb, belt)
    // Subtract only the light that made it through both layers.
    celestial *= (1.0 - coverage) * (1.0 - belt)
    distant := skyline_color(background, clouds, cloud_sampler, legacy, ray, air_color, celestial, forward, air)
    // A fully fogged river, hillside or treeline should merge into the same
    // air even when the foot of the sky is darker than the backlit peaks.
    // Keep the transition in ray space for mirrors and cropped views.
    if background.skirt.a > 0.0 && background.sky_effects.z == 0.0 {
        // From inside a layer, extinction also affects the sky behind
        // the terrain. Oblique rays travel farther than vertical rays.
        // Keep the first few degrees identical to fully fogged geometry.
        climb := smoothstep(0.06, 0.83, ray.y)
        depth := background.sky_effects.w
        column := depth / max(depth + climb * (1.0 - depth), 0.0001)
        distant = mix(distant, background.skirt.rgb, column * background.skirt.a)
    } else if background.skirt.a > 0.0 && background.terrain.w < 32.0 {
        slope := ray.y + clamp(background.sky_effects.w * 0.53, -0.035, 0.14)
        if background.terrain.w > 0.0 {
            slope = ray.y + clamp(background.sky_effects.w * 3.48, 0.0, 0.718)
        }
        foot := 1.0 - smoothstep(0.011, 0.078, slope)
        distant = mix(distant, background.skirt.rgb, foot * background.skirt.a)
    }
    return distant
}

// Eight taps over a small, resolution-independent aperture. Reject the
// clear colour so partially covered pixels do not halo on sky silhouettes.
fun halo_tap(atlas: texture2D, linear_sampler: sampler, uv: vec2) -> vec3 {
    s := sample(atlas, linear_sampler, clamp(uv, vec2{0.001}, vec2{0.999}))
    hot := dot(s.rgb, vec3{0.30, 0.59, 0.11})
    return s.rgb * (s.a * smoothstep(0.64, 1.0, hot))
}

fun halo_cross(atlas: texture2D, linear_sampler: sampler, uv: vec2, a: vec2, b: vec2) -> vec3 {
    light := halo_tap(atlas, linear_sampler, uv + a)
    light += halo_tap(atlas, linear_sampler, uv - a)
    light += halo_tap(atlas, linear_sampler, uv + b)
    light += halo_tap(atlas, linear_sampler, uv - b)
    return light
}

// Mobile FXAA. Work on premultiplied colour, including coverage at
// silhouettes. Reject a wide sample that strays beyond the local range.
fun edge_luma(background: Background, v: vec4) -> f32 {
    return dot(v.rgb, vec3{0.299, 0.587, 0.114}) + (1.0 - v.a) * (background.ink.x > 0.0 ? 0.0 : 0.37)
}

fun read_scene(atlas: texture2D, linear_sampler: sampler, legacy: bool, p: vec2) -> vec4 {
    uv := clamp(p, vec2{0.0}, vec2{1.0})
    if legacy {
        return sample(atlas, linear_sampler, uv)
    }
    // FXAA and ink skip taps on flat areas. The render target has only
    // level zero. Read it explicitly in nonuniform control flow.
    return sample_lod(atlas, linear_sampler, uv, 0.0)
}

fun antialias(background: Background, atlas: texture2D, linear_sampler: sampler, legacy: bool, c: vec4, uv: vec2, px: vec2) -> vec4 {
    sub := px * 0.67
    a := edge_luma(background, read_scene(atlas, linear_sampler, legacy, uv - sub))
    b := edge_luma(background, read_scene(atlas, linear_sampler, legacy, uv + vec2{sub.x, -sub.y}))
    d := edge_luma(background, read_scene(atlas, linear_sampler, legacy, uv + vec2{-sub.x, sub.y}))
    e := edge_luma(background, read_scene(atlas, linear_sampler, legacy, uv + sub))
    m := edge_luma(background, c)
    lo := min(m, min(min(a, b), min(d, e)))
    hi := max(m, max(max(a, b), max(d, e)))
    span := hi - lo
    if span < max(0.036, hi * 0.103) {
        return c
    }

    along := vec2{d + e - a - b, a + d - b - e}
    bias := max((a + b + d + e) * 0.027, 0.0156)
    along = clamp(along / (min(abs(along.x), abs(along.y)) + bias), vec2{-5.0}, vec2{5.0}) * px
    inner := read_scene(atlas, linear_sampler, legacy, uv + along * 0.166667)
    inner += read_scene(atlas, linear_sampler, legacy, uv - along * 0.166667)
    narrow := 0.5 * inner
    outer := read_scene(atlas, linear_sampler, legacy, uv + along * 0.5)
    outer += read_scene(atlas, linear_sampler, legacy, uv - along * 0.5)
    wide := 0.5 * narrow + 0.25 * outer
    k := edge_luma(background, wide)
    filtered := (k < lo || k > hi) ? narrow : wide
    edge := smoothstep(0.035, 0.13, span)
    return mix(c, filtered, edge * (-background.params.w))
}

// Paint only boundaries of tagged geometry. An illustrated surface writes
// a patch value below 0.60. The sky and ordinary opaque surfaces have 1.0.
// Thin seams use colour contrast as a secondary cue. A broad outer stroke
// also reaches the pixels on the far side of a silhouette.
fun ink_edges(
    background: Background, atlas: texture2D, linear_sampler: sampler, legacy: bool,
    c: vec4, filtered: vec3, uv: vec2, px: vec2
) -> vec3 {
    d := px * background.ink.x
    x := read_scene(atlas, linear_sampler, legacy, uv - vec2{d.x, 0.0})
    y := read_scene(atlas, linear_sampler, legacy, uv + vec2{d.x, 0.0})
    z := read_scene(atlas, linear_sampler, legacy, uv - vec2{0.0, d.y})
    w := read_scene(atlas, linear_sampler, legacy, uv + vec2{0.0, d.y})
    base := min(c.a, min(min(x.a, y.a), min(z.a, w.a)))
    if base > 0.961 {
        return filtered
    }
    tip := max(c.a, max(max(x.a, y.a), max(z.a, w.a)))
    rim := smoothstep(0.635, 0.993, tip) * (1.0 - smoothstep(0.47, 0.951, base))
    diff := max(max(abs(x - c), abs(y - c)), max(abs(z - c), abs(w - c)))
    chroma := max(diff.r, max(diff.g, diff.b))
    hard := smoothstep(0.091, 0.241, diff.a)
    join := smoothstep(0.12, 0.4, chroma) * smoothstep(0.015, 0.118, diff.a)
    inner := max(hard * 0.76, join) * background.ink.y
    // In close-ups estimate how much of a round nib is on each side
    // of the edge. Max-only dilation turns every oblique line into steps.
    // Skip the corner taps for narrow game strokes and untagged pixels.
    if background.ink.x >= 1.0 && background.params.w < 0.0 {
        corner := d * 0.785
        a := read_scene(atlas, linear_sampler, legacy, uv - corner)
        b := read_scene(atlas, linear_sampler, legacy, uv + corner)
        e := read_scene(atlas, linear_sampler, legacy, uv + vec2{corner.x, -corner.y})
        f := read_scene(atlas, linear_sampler, legacy, uv + vec2{-corner.x, corner.y})
        axial := smoothstep(vec4{0.51}, vec4{0.973}, vec4{x.a, y.a, z.a, w.a})
        slant := smoothstep(vec4{0.51}, vec4{0.973}, vec4{a.a, b.a, e.a, f.a})
        avg := (dot(axial, vec4{1.0}) + dot(slant, vec4{0.78}) + smoothstep(0.51, 0.973, c.a) * 2.0) * (1.0 / 9.12)
        nib := smoothstep(0.016, 0.299, min(avg, 1.0 - avg))
        rim = mix(rim, nib, 0.879)
        gradient := dot(abs(vec4{x.a, y.a, z.a, w.a} - c.a), vec4{0.14}) + dot(abs(vec4{a.a, b.a, e.a, f.a} - c.a), vec4{0.11})
        inner *= 0.394 + 0.606 * smoothstep(0.013, 0.073, gradient)
    }
    press := max(0.94 * rim, inner)
    pen := vec3{0.086, 0.068, 0.123} + 0.143 * filtered
    return mix(filtered, min(pen, filtered * 0.58), press)
}

fun sky_settings(background: Background) -> Sky {
    return Sky{
        top: background.top,
        bottom: background.bottom,
        grade: background.grade,
        ray_right: background.ray_right,
        ray_up: background.ray_up,
        ray_forward: background.ray_forward,
        source: background.source,
        weather: background.weather,
        sky_effects: background.sky_effects,
        skirt: background.skirt,
        terrain: background.terrain
    }
}

fun composite_color(
    frag: Pixel, background: Background,
    atlas: texture2D, linear_sampler: sampler,
    clouds: texture2D, cloud_sampler: sampler,
    legacy: bool
) -> vec4 {
    local_uv := (frag.uv - background.destination.xy) / background.destination.zw
    centered := local_uv * 2.0 - 1.0
    r2 := dot(centered, centered)
    // Map the corners exactly onto the input. No black border or out-of-range reads.
    local_uv += centered * (0.053 * background.grade.z * (r2 - 2.0))
    uv := vec2{local_uv.x, mix(local_uv.y, 1.0 - local_uv.y, background.params.x)}
    if background.params.w == 0.0 && background.params.z > 0.0 {
        size := background.params.y * vec2{1.0 / max(background.bottom.w, 0.0001), 1.0}
        pixel := uv * size
        centred := floor(pixel) + 0.5
        uv = mix(pixel, centred, background.params.z) / max(size, vec2{1.0})
    }
    color := sample(atlas, linear_sampler, uv)
    center := color
    px := vec2{background.bottom.w, 1.0} / max(1.0, background.params.y)
    if background.params.w < 0.0 {
        color = antialias(background, atlas, linear_sampler, legacy, color, uv, px)
    }
    if background.ink.x > 0.0 {
        color.rgb = ink_edges(background, atlas, linear_sampler, legacy, center, color.rgb, uv, px)
        color.a = 1.0
    }
    if background.top.w > 0.0 {
        delta := vec2{background.bottom.w, 1.0} * 0.0041
        dx := vec2{delta.x, 0.0}
        dy := vec2{0.0, delta.y}
        nearby := halo_cross(atlas, linear_sampler, uv, dx, dy)
        a := (dx + dy) * 1.84
        b := (dx - dy) * 1.84
        broad := halo_cross(atlas, linear_sampler, uv, a, b)
        color.rgb += (0.087 * nearby + 0.045 * broad) * background.top.w
    }
    sky_y := background.params.w > 0.5 ? background.params.y + (local_uv.y - 0.5) * background.params.z : local_uv.y
    sky_info := sky_settings(background)
    sky := environment_sky(sky_info, clouds, cloud_sampler, legacy, local_uv, sky_y, color.a >= 1.0)
    // The offscreen surface is already graded; only the sky is new here.
    exposure := 1.0 - background.grade.w * smoothstep(0.32, 2.05, r2)
    uncovered := grade_color(sky, background.grade.xy) * (1.0 - color.a)
    return vec4{ (color.rgb + uncovered) * exposure, 1.0}
}

@fragment
fun composite(
    p: Pixel, background: uniform Background,
    atlas: texture2D, linear_sampler: sampler,
    clouds: texture2D, cloud_sampler: sampler
) -> vec4 {
    return composite_color(p, background, atlas, linear_sampler, clouds, cloud_sampler, false)
}

@fragment
fun composite_legacy(
    p: Pixel, background: uniform Background,
    atlas: texture2D, linear_sampler: sampler,
    clouds: texture2D, cloud_sampler: sampler
) -> vec4 {
    return composite_color(p, background, atlas, linear_sampler, clouds, cloud_sampler, true)
}

// Reserve the first texture pair for the scene. Clouds use the same
// two resource slots in the direct and composited passes.
@fragment
fun sky(
    p: Pixel, background: uniform Sky,
    atlas: texture2D, linear_sampler: sampler,
    clouds: texture2D, cloud_sampler: sampler
) -> vec4 {
    rgb := environment_sky(background, clouds, cloud_sampler, false, p.uv, p.uv.y, false)
    return vec4{grade_color(rgb, background.grade.xy), 1.0}
}

@fragment
fun sky_legacy(
    p: Pixel, background: uniform Sky,
    atlas: texture2D, linear_sampler: sampler,
    clouds: texture2D, cloud_sampler: sampler
) -> vec4 {
    rgb := environment_sky(background, clouds, cloud_sampler, true, p.uv, p.uv.y, false)
    return vec4{grade_color(rgb, background.grade.xy), 1.0}
}
