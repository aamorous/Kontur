// Vertex and instance data are packed by engine:model. Normalized byte
// normals and half-precision UVs arrive here as floating-point vectors.
@shader
struct Vertex {
    pos: vec3
    normal: vec4
    uv: vec2
    m0: vec4
    m1: vec4
    m2: vec4
    n0: vec4
    n1: vec4
    n2: vec4
    uv_rect: vec4
    tint: vec4
}

struct Camera {
    v0: vec4
    v1: vec4
    v2: vec4
    v3: vec4
    sun: vec4
    light: vec4
    ambient: vec4
    shade: vec4
    eye: vec4
    fog_color: vec4
    fog: vec4
    grid: vec4
    grid_origin: vec4
    grid_x: vec4
    grid_y: vec4
    grid_z: vec4
    grid_focus: vec4
    sun0: vec4
    sun1: vec4
    sun2: vec4
    sun3: vec4
    shadow: vec4
    point_pos: vec4[8] // point lights with position in xyz and radius in w, zero disables the light
    point_col: vec4[8] // RGB color and intensity in a
    grade: vec4
    opening: vec4[3]
    opening_inward: vec4[3]
    opening_color: vec4[3]
    low_mist: vec4
    primary_sight: vec4
    secondary_sight: vec4
}

// Transformed normals can exceed half range; atlas coordinates need subtexel
// precision. Keep their interpolation/math f32 even with packed mesh UVs.
@shader
struct Pixel {
    pos: position vec4
    normal: highp vec3
    uv: highp vec2
    rect: highp vec4
    color: mediump vec4
    world: highp vec4
    material: mediump vec2
    wire: highp vec4
}

// Shadow, orthographic and reflected views carry a full matrix. In
// perspective the same forward dot product feeds clip z and w, so depth
// ordering is independent of the size of the world translation.
fun model_clip(camera: Camera, p: vec4) -> vec4 {
    w := dot(camera.v3, p)
    z := camera.eye.w > 1.5 ? w * camera.v2.x + camera.v2.w : dot(camera.v2, p)
    return vec4{dot(camera.v0, p), dot(camera.v1, p), z, w}
}

@vertex
fun project(v: Vertex, camera: uniform Camera) -> Pixel {
    result: Pixel
    origin := camera.eye.w > 1.5 ? camera.eye.xyz : vec3{0.0}
    offset := vec3{v.m0.w, v.m1.w, v.m2.w} - origin
    relative := vec3{dot(v.m0.xyz, v.pos), dot(v.m1.xyz, v.pos), dot(v.m2.xyz, v.pos)} + offset
    nr := (v.normal.xyz * 255.0 - 128.0) / 127.0
    axial := v.n2.w < -48.0
    footprint := vec2{0.0}
    tapered := axial && abs(nr.z) > 0.01
    if axial {
        // Reorient a complete batch about fixed roots. No per-tree
        // transform updates, auxiliary texture, or fragment loop.
        right := v.uv_rect.xy
        toward := vec2{-right.y, right.x}
        radius := nr.x * v.uv_rect.z
        if tapered {
            // The extended corners are relative to the original sprite,
            // not the atlas. Keep the same projected foot and top as the
            // two-triangle version, including in steep and mirrored views.
            width := abs(nr.z) > abs(nr.y) ? 1.75 : 1.1875
            tip := nr.y > 0.0
            footprint = vec2{tip ? 0.0 : sign(nr.x) * width, sign(nr.z) * (tip ? 1.75 : -1.0)}
            relative.xz += ((right - vec2{1.35}) * footprint.x - toward * (footprint.y * v.uv_rect.w)) * abs(radius)
            bend := right * footprint.x
            nr = vec3{bend.x, 1.0, bend.y}
        } else {
            relative.xz += (right - vec2{1.35}) * radius - toward * (sign(nr.y) * abs(radius) * v.uv_rect.w)
            bend := right * (sign(nr.x) * (nr.y > 0.0 ? 0.68 : 1.31))
            nr = normalize(vec3{bend.x, 1.0, bend.y})
        }
    }
    if v.n2.w >= 2048.0 {
        // Common path for the colour, reflection and shadow passes.
        // The shift is along the unpitched axis. Recover the slope by
        // pairing M's Z column with the Y column of the normal basis.
        up := vec3{v.m0.y, v.m1.y, v.m2.y}
        along := vec3{v.m0.z, v.m1.z, v.m2.z}
        rise := dot(along, vec3{v.n0.y, v.n1.y, v.n2.y})
        skew := v.uv_rect.y + v.uv_rect.z * v.pos.z
        relative += (along - rise * up) * (v.pos.x * skew)
        // Inverse transpose of (x, y + rise*z, z + x*(a + b*z)).
        nr.z = (nr.z - rise * nr.y) / max(0.0001, 1.0 + v.uv_rect.z * v.pos.x)
        nr.x -= skew * nr.z
    }
    world := vec4{relative + origin, 1.0}
    foliage := v.n2.w >= 384.0 && v.n2.w < 392.0
    if foliage && (v.uv.x < 0.0 || v.uv.y < 0.0) {
        // Advect gusts in world space so independent patches agree at
        // their edges. All passes, including the cutout shadow map, share
        // the displaced positions. Root vertices never take this branch.
        t := v.uv_rect.z
        weight := v.uv.y < 0.0 ? 1.0 : 0.45
        phase := vec2{dot(world.xz, vec2{0.684, 0.292}), dot(world.xz, vec2{1.686, -0.784})}
        bend := sin(phase + vec2{0.43, -0.56} * world.y - vec2{1.927, 3.291} * t)
        along := 0.21 + 0.49 * bend.x + 0.19 * bend.y
        side := 0.146 * bend.y - 0.109 * bend.x
        wind := v.uv_rect.xy * weight
        drift := wind * along + vec2{-wind.y, wind.x} * side
        world.xz += drift
        relative.xz += drift
    }
    result.pos = model_clip(camera, vec4{relative, 1.0})
    result.normal = axial ? nr : vec3{dot(v.n0.xyz, nr), dot(v.n1.xyz, nr), dot(v.n2.xyz, nr)}
    result.uv = v.uv
    // Decode at the three vertices. Interpolating the packed mask (up to
    // 120) together with a unit coordinate loses the latter on mobile GPUs.
    // A negative cell size requests anisotropic filtering. Wire meshes
    // carry a positive cell size and always keep their own edge mask.
    result.wire = vec4{1.0, 1.0, 1.0, v.n2.w >= 0.0 && mod(v.n2.w, 1024.0) >= 512.0 ? -1.0 : 0.0}
    if v.n2.w >= 1024.0 && v.n2.w < 2048.0 {
        // Static surfaces do not carry an edit overlay. Reuse its interpolator
        // for chart UV and derive the repeating material coordinate per vertex.
        a := abs(result.normal)
        result.wire.xyz = vec3{v.uv, -2.0}
        result.uv = a.y >= max(a.x, a.z) ? world.xz : vec2{a.x > a.z ? world.z : world.x, -world.y}
    }
    if camera.grid.w < -0.5 && v.uv.x < -4.0 {
        mask := floor(-v.uv.x / 16.0)
        level := floor(v.uv.y / 8.0)
        a := v.uv.x + 16.0 * mask + 8.0
        b := v.uv.y - step(2.0, v.uv.y) * (level * 8.0 + 4.0)
        edges := mod(floor(vec3{mask, mask / 2.0, mask / 4.0}), vec3{2.0})
        result.wire = vec4{mix(vec3{1.0}, vec3{a, b, 1.0 - a - b}, edges), exp2(level)}
    }
    layout_bits := mod(v.n2.w, 32.0)
    result.material = vec2{v.n1.w, axial ? 7.0 : mod(v.n2.w, 512.0)}
    result.rect = axial ? vec4{0.0, 0.0, 1.0, 1.0} : v.uv_rect
    // A woven solid has no albedo texture. Keep its grain attached to the
    // moving object and use the two in-plane axes of each laminate face.
    if result.material.y >= 64.0 && result.material.y < 128.0 && v.uv_rect.w < 0.0 {
        side := abs(nr)
        plane := side.y >= max(side.x, side.z) ? v.pos.xz : vec2{side.x > side.z ? v.pos.z : v.pos.x, v.pos.y}
        result.uv = plane * -v.uv_rect.w
    }
    if tapered {
        // -25 has the same low five material bits as cutout layout 7.
        // No extra interpolator, texture or per-tree uniform is needed.
        result.material.y = -25.0
        result.rect.xy = footprint
    }
    if layout_bits >= 8.0 && layout_bits < 16.0 {
        // A negative setting stores the per-face projection inside U.
        rate := v.uv_rect.x > 0.0 ? v.uv_rect.x : max(0.125, 1.0 + 8.0 * (fract(v.uv.x * v.uv_rect.w) - 0.5))
        result.rect = vec4{v.pos * rate, v.uv_rect.w}
    } else if layout_bits >= 16.0 && layout_bits < 24.0 {
        if v.uv_rect.y < 0.0 {
            // Map small, rotated relief instances onto the same survey
            // as the terrain. Both albedo and grain follow world XZ.
            result.uv = (world.xz - v.uv_rect.xz) * -v.uv_rect.y
            result.rect = vec4{v.uv_rect.w < 0.0 ? 0.0 : world.x, 4.0 * fract(v.n2.w), world.z, v.uv_rect.w}
            result.material.y = floor(result.material.y)
        } else {
            result.rect = vec4{v.uv_rect.w < 0.0 ? v.uv_rect.x : v.pos.x, v.uv_rect.y, v.pos.z, v.uv_rect.w}
        }
    }
    // The CPU estimates cavity shading from neighboring vertices. normal.w is 1
    // for exposed vertices and smaller in recesses. Only the color changes, preserving alpha.
    result.color = vec4{v.tint.rgb * v.normal.w, v.tint.a}
    result.world = vec4{world.xyz, v.n0.w}
    if result.material.y >= 448.0 && result.material.y < 480.0 {
        // A wet bank is opaque. Interpolate the *material*, retaining
        // full albedo and opacity even where the wave weight is zero.
        result.material.y -= 160.0
        result.wire.xyz = vec3{v.normal.w, v.uv_rect.x, -0.5}
        result.color = v.tint
        result.rect.x = 0.0
    }
    if foliage {
        result.uv = abs(v.uv)
        result.material.y = v.n2.w - 384.0
        if (v.n0.w > 8.5 && v.n0.w < 24.5) || v.n0.w > 40.5 {
            // Wire data is unused by leaves. Keep the fade attached to
            // each branch as it moves, without changing the caster.
            flex := v.uv.y < 0.0 ? 1.0 : v.uv.x < 0.0 ? 0.45 : 0.0
            grain := dot(v.pos, vec3{2.49, 5.13, -2.08}) + dot(nr, vec3{1.58, 0.61, -1.91})
            result.wire.xy = vec2{-2.0 - flex, 0.5 + 0.5 * sin(grain)}
        }
        result.rect = vec4{0.0, 0.0, 1.0, 1.0}
        // Positive W is a far cut, shared by colour and shadows. Negative W
        // is a clearance for close leaves, applied only in the colour pass.
        // Foliage has no polygon wire levels, so the varying is available.
        result.wire.w = v.uv_rect.w < 0.0 ? v.uv_rect.w - 2.0 : 0.0
        if v.uv_rect.w > 0.0 {
            // Continuous across tile boundaries. Fade the cutout's fine
            // tips before the thick central stalks, with no alpha sorting.
            d := distance(world.xyz, camera.eye.xyz)
            result.color.a *= 1.0 - 0.59 * smoothstep(0.39 * v.uv_rect.w, v.uv_rect.w, d)
            // A middle-distance strip comes in above the individual
            // blades. The non-emissive variant keeps its inner edge in
            // the unused negative part of the emission lane.
            if v.n1.w < 0.0 {
                result.color.a *= smoothstep(-0.58 * v.n1.w, -v.n1.w, d)
                result.material.x = 0.0
            }
            // Only short-range blades use (-0.5, 0). Leave the far
            // footprint alone, where motion shimmer is most visible.
            result.wire.w = -0.468 * (1.0 - smoothstep(1.74, 5.36, d))
        }
    }
    if !axial && v.n2.w < -0.5 {
        // Face a thin round strand towards the camera. Its cross-section
        // is the convolution of a solid interval and a one-pixel box.
        // The two centre vertices form a plateau even below a pixel.
        toward := v.uv_rect.w < 0.0 ? -v.uv_rect.xyz : camera.eye.xyz - world.xyz
        tangent := vec3{dot(v.m0.xyz, nr), dot(v.m1.xyz, nr), dot(v.m2.xyz, nr)}
        side := cross(toward, tangent)
        side *= inversesqrt(max(dot(side, side), 1.0e-18))
        front := cross(tangent, side)
        front2 := dot(front, front)
        result.normal = front2 > 1.0e-15 ? front * inversesqrt(max(front2, 1.0e-15)) : -v.uv_rect.xyz
        pixel := abs(v.uv_rect.w) * max(0.00001, result.pos.w)
        outer := step(1.5, abs(v.uv.x))
        side_offset := mix(abs(v.uv.y - 0.5 * pixel), v.uv.y + 0.5 * pixel, outer)
        edge := vec4{relative + side * (sign(v.uv.x) * side_offset), 1.0}
        result.pos = model_clip(camera, edge)
        result.color.a *= (1.0 - outer) * min(1.0, v.uv.y * 2.0 / max(pixel, 1.0e-8))
        result.uv = vec2{0.5}
        result.rect = vec4{0.0, 0.0, 1.0, 1.0}
        result.material.y = 7.0
    }
    return result
}

fun alpha_cutoff(material_flags: f32) -> f32 {
    // A mip averages fine needles with clear sky. A low glow threshold makes
    // those mixed texels fill the whole branch card at a distance.
    return mod(floor(material_flags + 0.5), 8.0) >= 4.0 ? 0.43 : 0.2
}

fun outside_sprite(rect: vec4, material_flags: f32) -> bool {
    return material_flags < -0.5 && max(abs(rect.x), abs(rect.y)) > 1.0
}

fun atlas_uv(uv: vec2, rect: vec4, material_flags: f32) -> vec2 {
    // Repeating a non-repeating chart across an edge also wraps the helper
    // fragments used by the minification filter, selecting a distant mip.
    // Perspective interpolation may put an integer flag just below its value.
    // Round before dispatching or neighbouring fragments can read different UV layouts.
    flags := mod(floor(material_flags + 0.5), 32.0)
    base := mod(flags, 4.0) >= 2.0 ? clamp(uv, 0.0, 1.0) : fract(uv)
    dx := ddx(rect.xyz)
    dy := ddy(rect.xyz)
    if material_flags < -0.5 {
        return uv
    }
    if flags >= 24.0 {
        // Scaling precedes wrapping. Mirrored seams stay continuous so the
        // implicit derivatives do not select a coarser mip along the joins.
        p := rect.xy + uv * rect.zw
        return 1.0 - abs(2.0 * fract(p * 0.5) - 1.0)
    }
    if flags >= 16.0 {
        // A layered terrain's macro map occupies the upper-left 3x3
        // cells. Clamp at the far horizon to stay inside the mip border.
        return rect.w < 0.0 ? clamp(uv * 0.75, 0.004, 0.746) : clamp(uv, 0.0, 1.0)
    }
    if flags >= 8.0 {
        // A negative V reserves a manually parameterised patch within
        // the same palette. Its UV is already inset from the gutter.
        // All vertices of a primitive use the same projection mode.
        if uv.y < 0.0 {
            return vec2{uv.x, -uv.y}
        }
        // World meshes use metres; coordinates stay attached to the model.
        // Pick the geometric face, so smoothed vertex normals do not bend grain.
        face := abs(cross(dx, dy))
        p := face.y >= max(face.x, face.z) ? rect.xz : (face.x > face.z ? rect.zy : rect.xy)
        // Mirrored repeat keeps the footprint continuous across tile boundaries.
        // At subpixel scales use the cell's central average instead of sampling
        // coarser mips that would mix neighbouring materials.
        mirror_uv := 1.0 - abs(2.0 * fract(p * 0.5) - 1.0)
        coverage := max(length(dx), length(dy))
        local_uv := mix(mirror_uv, vec2{0.5}, smoothstep(0.04, 0.16, coverage))
        return (floor(uv * rect.w) + 0.055 + local_uv * 0.89) / rect.w
    }
    return rect.xy + base * rect.zw
}

fun cutout_hole(pixel: Pixel, atlas: texture2D, linear_sampler: sampler) -> bool {
    // Sample before the varying-dependent discard: implicit derivatives
    // require uniform control flow on WebGPU.
    alpha := sample(atlas, linear_sampler, atlas_uv(pixel.uv, pixel.rect, pixel.material.y)).a
    if pixel.world.w > 0.5 {
        alpha *= pixel.color.a
    }
    packed_flags := floor(pixel.material.y + 0.5)
    snow := packed_flags >= 320.0 && packed_flags < 352.0
    flags := snow ? packed_flags - 320.0 : packed_flags
    tested := flags < 16.0 || (flags >= 24.0 && flags < 32.0)
    return (tested && alpha < alpha_cutoff(pixel.material.y)) || pixel.color.a < 0.01 || outside_sprite(pixel.rect, pixel.material.y)
}

fun packed_shadow(pixel: Pixel) -> vec4 {
    z := min(pixel.pos.z, 1.0 - 1.0 / 16777216.0)
    packed_depth := fract(z * vec3{1.0, 255.0, 65025.0})
    packed_depth.xy -= packed_depth.yz / 255.0
    return vec4{packed_depth, 1.0}
}

@fragment
fun shadow(p: Pixel) -> vec4 {
    return packed_shadow(p)
}

@fragment
fun cutout(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    if cutout_hole(p, atlas, linear_sampler) {
        discard
    }
    return packed_shadow(p)
}

// Keep the colour attachment while writing the nearest surface depth.
@fragment
fun shell(p: Pixel) -> vec4 {
    return vec4{0.0}
}

// Preserve the holes of a cutout and write only the foremost depth.
@fragment
fun peel(p: Pixel, atlas: texture2D, linear_sampler: sampler) -> vec4 {
    if cutout_hole(p, atlas, linear_sampler) {
        discard
    }
    return vec4{0.0}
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

// Two derivative-filtered decimal levels. Classify the nearest real world
// coordinate to distinguish sub-mm / mm / cm / m without extra draw calls.
fun coordinate_grid_layer(world: vec2, cell: f32, boost: f32) -> f32 {
    q := world / cell
    footprint := max(fwidth(q), vec2{0.0001})
    nearest := floor(q + 0.5) * cell
    tolerance := max(cell * 0.03, 0.0000001)
    mm := vec2{1.0} - step(vec2{tolerance}, abs(fract(nearest + 0.5) - 0.5))
    cm := vec2{1.0} - step(vec2{tolerance}, abs(fract(nearest / 10.0 + 0.5) - 0.5) * 10.0)
    metre := vec2{1.0} - step(vec2{tolerance}, abs(fract(nearest / 1000.0 + 0.5) - 0.5) * 1000.0)
    width := vec2{0.35 + boost * 0.15} + mm * 0.12 + cm * 0.22 + metre * 0.35
    distance := abs(fract(q - 0.5) - 0.5) / footprint
    line := vec2{1.0} - smoothstep(width, width + vec2{0.65}, distance)
    contrast := vec2{0.17 + boost * 0.04} + mm * 0.04 + cm * 0.13 + metre * 0.18
    fade := smoothstep(5.0, 10.0, 1.0 / max(footprint.x, footprint.y))
    return max(line.x * contrast.x, line.y * contrast.y) * fade
}

// The shadow and lighting targets have one mip level. Read it explicitly
// even after coverage tests, except on backends limited to implicit LOD.
fun base_level(image: texture2D, filtering: sampler, legacy: bool, uv: vec2) -> vec4 {
    if legacy {
        return sample(image, filtering, uv)
    }
    return sample_lod(image, filtering, uv, 0.0)
}

fun shadow_sample(camera: Camera, shadow_map: texture2D, shadow_sampler: sampler, legacy: bool, uv: vec2, depth: f32) -> f32 {
    packed_depth := base_level(shadow_map, shadow_sampler, legacy, uv).rgb
    gap := dot(packed_depth, vec3{1.0, 1.0 / 255.0, 1.0 / 65025.0}) - depth
    // The comparison also needs a small depth footprint. Otherwise an
    // individual tap snaps on/off as a smooth normal turns towards the sun.
    width := camera.shadow.y * 0.28
    return smoothstep(-width, width, gap)
}

fun sunlit(
    pixel: Pixel, camera: Camera, shadow_map: texture2D, shadow_sampler: sampler,
    legacy: bool, compact_mode: bool, facing: f32
) -> f32 {
    if camera.shadow.x <= 0.0 {
        return 1.0
    }
    world := vec4{pixel.world.xyz, 1.0}
    p := vec3{dot(camera.sun0, world), dot(camera.sun1, world), dot(camera.sun2, world)}
    uv := vec2{p.x * 0.5 + 0.5, mix(0.5 - p.y * 0.5, 0.5 + p.y * 0.5, camera.shadow.z)}
    if !legacy {
        // No texture derivatives are needed for the single-level sun map.
        // The far landscape can reject the entire PCF kernel here.
        if max(abs(p.x), abs(p.y)) > 1.0 || p.z < 0.0 || p.z > 1.0 {
            return 1.0
        }
    }
    // Neighbouring depth samples may land on the same sloped receiver.
    // Include the footprint of the PCF filter to avoid striped self-shadow.
    depth := p.z - camera.shadow.y * (0.5 + 2.0 * (1.0 - max(facing, 0.0)))
    sum := 0.0
    if camera.shadow.w < -1.5 {
        lerp_uv := fract(uv / camera.shadow.y - 0.5)
        lo := uv - lerp_uv * camera.shadow.y
        hi := lo + vec2{camera.shadow.y}
        a := shadow_sample(camera, shadow_map, shadow_sampler, legacy, lo, depth)
        b := shadow_sample(camera, shadow_map, shadow_sampler, legacy, vec2{hi.x, lo.y}, depth)
        c := shadow_sample(camera, shadow_map, shadow_sampler, legacy, vec2{lo.x, hi.y}, depth)
        d := shadow_sample(camera, shadow_map, shadow_sampler, legacy, hi, depth)
        sum = mix(mix(a, b, lerp_uv.x), mix(c, d, lerp_uv.x), lerp_uv.y)
    } else if camera.shadow.w < 0.0 {
        // Four rotated taps. Preserve a much finer penumbra than a 3x3 grid.
        offset := vec2{0.75, 0.25} * camera.shadow.y
        rotated := vec2{offset.y, -offset.x}
        sum = shadow_sample(camera, shadow_map, shadow_sampler, legacy, uv + offset, depth)
        sum += shadow_sample(camera, shadow_map, shadow_sampler, legacy, uv - offset, depth)
        sum += shadow_sample(camera, shadow_map, shadow_sampler, legacy, uv + rotated, depth)
        sum += shadow_sample(camera, shadow_map, shadow_sampler, legacy, uv - rotated, depth)
        sum *= 0.25
    } else if !compact_mode && camera.shadow.w > 0.0 && camera.shadow.w <= 1.25 {
        // At ordinary widths keep all 25 taps on texel centres. Reconstruct
        // a tent at the true receiver position. Let the outer sample reach
        // zero before the nearest centre changes, including on diagonals.
        // Do not bilinearly mix the RGB bytes of depth-encoded surfaces.
        coord := uv / camera.shadow.y
        offset := fract(coord) - vec2{0.5}
        center := (floor(coord) + vec2{0.5}) * camera.shadow.y
        radius := max(camera.shadow.w * 3.0, 1.15)
        total := 0.0
        for y in -2..3 {
            dy := abs(offset.y - f32(y))
            wy := max(radius - dy, 0.0) * (1.0 - smoothstep(1.73, 2.50, dy))
            for x in -2..3 {
                dx := abs(offset.x - f32(x))
                wx := max(radius - dx, 0.0) * (1.0 - smoothstep(1.73, 2.50, dx))
                weight := wx * wy
                total += weight
                tap := center + vec2{f32(x), f32(y)} * camera.shadow.y
                sum += weight * shadow_sample(camera, shadow_map, shadow_sampler, legacy, tap, depth)
            }
        }
        sum /= total
    } else if !compact_mode && camera.shadow.w > 0.0 {
        for y in -2..3 {
            for x in -2..3 {
                weight := (3.0 - abs(f32(x))) * (3.0 - abs(f32(y)))
                tap := uv + vec2{f32(x), f32(y)} * camera.shadow.y * camera.shadow.w
                sum += weight * shadow_sample(camera, shadow_map, shadow_sampler, legacy, tap, depth)
            }
        }
        sum /= 81.0
    } else {
        // Separable quadratic B-spline PCF. With a nearest sampler a
        // uniform box jumps by a third when all nine taps change texels
        // together. Reconstruct coverage at the fractional receiver
        // position, keeping the same nine depth comparisons. Interpolate
        // visibility, never the three bytes of packed depth.
        coord := uv / camera.shadow.y
        phase := fract(coord)
        center := (floor(coord) + vec2{0.5}) * camera.shadow.y
        low := 0.5 * (1.0 - phase) * (1.0 - phase)
        high := 0.5 * phase * phase
        mid := 1.0 - low - high
        for y in -1..2 {
            wy := y < 0 ? low.y : (y > 0 ? high.y : mid.y)
            for x in -1..2 {
                wx := x < 0 ? low.x : (x > 0 ? high.x : mid.x)
                tap := center + vec2{f32(x), f32(y)} * camera.shadow.y
                sum += wx * wy * shadow_sample(camera, shadow_map, shadow_sampler, legacy, tap, depth)
            }
        }
    }
    inside := step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0) * step(0.0, p.z) * step(p.z, 1.0)
    if camera.grade.z > 0.5 {
        edge := min(uv, 1.0 - uv)
        inside *= smoothstep(0.0, 0.10, min(edge.x, edge.y))
    }
    return mix(1.0, sum, inside * camera.shadow.x)
}

fun scattered_light(camera: Camera, shadow_map: texture2D, shadow_sampler: sampler, legacy: bool, uv: vec2, depth: f32) -> f32 {
    if legacy {
        return shadow_sample(camera, shadow_map, shadow_sampler, legacy, uv, depth)
    }
    // This path runs only on covered, opaque fragments. The shadow
    // image has a single level, so no neighbour derivatives are needed.
    packed_depth := sample_lod(shadow_map, shadow_sampler, uv, 0.0).rgb
    return step(depth, dot(packed_depth, vec3{1.0, 1.0 / 255.0, 1.0 / 65025.0}))
}

// Integrate only the first 32 world units. With an orthographic sun the
// entire ray is a line in shadow space, so project the two endpoints once.
// Interleaved screen noise removes regular bands without a history buffer.
fun in_scattering(pixel: Pixel, camera: Camera, shadow_map: texture2D, shadow_sampler: sampler, legacy: bool, rgb: vec3) -> vec3 {
    ray := pixel.world.xyz - camera.eye.xyz
    span := length(ray)
    if span < 0.5 {
        return rgb
    }
    direction := ray / span
    span = min(span, 32.0)
    origin := vec4{camera.eye.xyz, 1.0}
    p := vec3{dot(camera.sun0, origin), dot(camera.sun1, origin), dot(camera.sun2, origin)}
    step_ray := direction * (span / 8.0)
    dp := vec3{dot(camera.sun0.xyz, step_ray), dot(camera.sun1.xyz, step_ray), dot(camera.sun2.xyz, step_ray)}
    jitter := fract(52.982 * fract(dot(pixel.pos.xy, vec2{0.06711056, 0.00583715})))
    p += dp * jitter
    sun := 0.0
    for i in 0..8 {
        uv := vec2{0.5} + p.xy * vec2{0.5, camera.shadow.z - 0.5}
        edge := max(abs(p.x), abs(p.y))
        sample_light := scattered_light(camera, shadow_map, shadow_sampler, legacy, uv, p.z)
        sun += sample_light * (1.0 - smoothstep(0.86, 1.0, edge))
        p += dp
    }
    forward_scatter := max(dot(direction, -camera.sun.xyz), 0.0)
    weight := camera.fog.z * span
    beam := camera.light.rgb * (sun * (0.0012 + 0.0017 * forward_scatter * forward_scatter))
    return rgb * (1.0 - 0.012 * weight) + weight * (0.006 * camera.ambient.rgb + beam)
}

// Sculpted polygon triangles carry an edge mask and barycentrics in UV.
// Internal triangulation diagonals have no mask bit, so the edit overlay
// displays only real polygon edges.
fun polygon_wire(pixel: Pixel) -> f32 {
    width := max(fwidth(pixel.wire.xyz), vec3{0.000001})
    line := vec3{1.0} - smoothstep(vec3{0.2}, vec3{1.1}, abs(pixel.wire.xyz) / width)
    visible_cell := smoothstep(2.0, 5.0, pixel.wire.w / max(width.x, max(width.y, width.z)))
    return max(line.x, max(line.y, line.z)) * visible_cell
}

fun detail_at(atlas: texture2D, linear_sampler: sampler, legacy: bool, uv: vec2, dx: vec2, dy: vec2) -> vec4 {
    if legacy {
        return sample(atlas, linear_sampler, uv)
    }
    return sample_grad(atlas, linear_sampler, uv, dx, dy)
}

// Seven adjacent terrain materials occupy the last column, then the
// bottom row of the atlas. The macro alpha chooses the two to interpolate.
// RG store relative luminance and leaf colour, BA a tangent-space normal.
fun soil_sample(atlas: texture2D, linear_sampler: sampler, legacy: bool, layer: f32, p: vec2, dpdx: vec2, dpdy: vec2) -> vec4 {
    tile := layer < 3.0 ? vec2{3.0, layer} : vec2{layer - 3.0, 3.0}
    // Two incommensurate projections break up repetition where two
    // surfaces mix. Reorient both normal channels on each mirror fold.
    u := mod(layer, 2.0) < 1.0 ? vec2{0.891, 0.454} : vec2{0.745, -0.667}
    v := vec2{-u.y, u.x}
    rate := mod(layer, 2.0) < 1.0 ? 1.0 : 0.796
    local := vec2{dot(u, p), dot(v, p)} * rate
    folded := 2.0 * fract(local * 0.5) - 1.0
    st := tile * 0.25 + 0.004 + (1.0 - abs(folded)) * 0.242
    dx := vec2{dot(u, dpdx), dot(v, dpdx)} * (rate * 0.242)
    dy := vec2{dot(u, dpdy), dot(v, dpdy)} * (rate * 0.242)
    detail := detail_at(atlas, linear_sampler, legacy, st, dx, dy)
    bump := (detail.ba * 2.0 - 1.0) * -sign(folded)
    return vec4{detail.rg, bump.x * u + bump.y * v}
}

// Project the reflection onto a vertical softbox. Keeping the distances
// scaled by depth avoids a divide and stays finite at grazing angles.
fun studio_panel(ray: vec3, axis: vec2, half_size: vec2, blur: f32) -> f32 {
    depth := dot(ray.xz, axis)
    p := vec2{dot(ray.xz, vec2{-axis.y, axis.x}), ray.y}
    edge := abs(p) - depth * half_size
    border := max(edge.x, edge.y * 0.55)
    // A narrow peak over a wider shoulder keeps the strip legible on a
    // polished cylinder without a sharp painted stripe at its boundary.
    return 1.0 - 0.45 * smoothstep(-blur, blur, border) - 0.55 * smoothstep(-0.24 - blur, 0.46 + blur, border)
}

fun studio_environment(ray: vec3, alpha: f32) -> vec3 {
    // A broad key and a narrower strip leave a dark interval between
    // highlights on turned profiles. Rough finishes spread the same lights.
    blur := 0.085 + 1.6 * alpha
    sky := smoothstep(-0.18 - blur, 0.56 + blur, ray.y)
    room := mix(vec3{0.16, 0.15, 0.14}, vec3{0.64, 0.71, 0.8}, sky)
    wall := 0.5 + 0.5 * dot(ray, vec3{0.87, 0.28, -0.41})
    room += 0.55 * wall * wall + 0.22 * smoothstep(0.4, 1.0, -ray.y)
    key := studio_panel(ray, vec2{-0.8, 0.6}, vec2{0.36, 1.42}, blur)
    rim := studio_panel(ray, vec2{0.96, -0.28}, vec2{0.14, 1.8}, blur)
    return room + (key * vec3{2.7, 2.62, 2.52} + rim * vec3{1.9, 2.13, 2.4}) / (1.0 + 5.0 * alpha)
}

struct Lighting {
    visibility: f32
    light: vec3
    incident: vec3
    highlight: vec3
    metal: vec3
}

fun surface_lighting(
    pixel: Pixel, camera: Camera, shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler,
    legacy: bool, compact_mode: bool, n: vec3, facing: f32
) -> Lighting {
    visibility := sunlit(pixel, camera, shadow_map, shadow_sampler, legacy, compact_mode, facing)
    incident_light := vec3{1.0}
    if pixel.wire.z < -1.0 {
        baked := base_level(lightmap, lightmap_sampler, legacy, pixel.wire.xy)
        incident_light = baked.rgb * 2.0
        visibility = min(visibility, baked.a)
    }
    // Blend the back-face shade through the light terminator. A binary test
    // made ambient light jump on smooth CAD faces even without a shadow map.
    // True mesh creases keep their distinct normals; no image blur or extra
    // texture sampling is needed.
    lit_weight := smoothstep(-0.2, 0.2, facing)
    diffuse_light := min(camera.ambient.rgb + camera.light.rgb * max(facing, 0.0), vec3{camera.shade.a})
    light := diffuse_light * (vec3{1.0} - camera.shade.rgb * (1.0 - visibility * lit_weight))
    if camera.grade.z > 0.5 {
        // The ground returns less blue skylight to overhangs and ceilings.
        // Occluding the sun removes its directional term, leaving sky fill.
        hemisphere := 0.5 + 0.5 * n.y
        fill := camera.ambient.rgb * mix(vec3{0.74, 0.68, 0.58}, vec3{1.03}, hemisphere)
        wrap := camera.grade.w
        diffuse := max((facing + wrap) / (1.0 + wrap), 0.0)
        light = min(fill + camera.light.rgb * diffuse * visibility, vec3{camera.shade.a})
    }
    // One-sided daylight from rectangular openings. Approximate apparent
    // area with a bounded solid angle. Reflecting the view ray against
    // the same rectangle keeps a long soft highlight on rounded enamel.
    pane_highlight := vec3{0.0}
    if camera.opening[0].w > 0.0 {
        ray := pixel.world.xyz - camera.eye.xyz
        bounce := reflect(ray * inversesqrt(max(dot(ray, ray), 0.00001)), n)
        for i in 0..3 {
            toward := camera.opening[i].xyz - pixel.world.xyz
            reach := camera.opening[i].w
            d2 := dot(toward, toward)
            if d2 < reach * reach {
                dir := camera.opening_inward[i].xy
                tangent := vec2{-dir.y, dir.x}
                half_size := camera.opening_inward[i].zw
                local := vec2{dot(toward.xz, tangent), toward.y}
                in_room := -dot(toward.xz, dir)
                crop := smoothstep(half_size + vec2{0.44, 0.46}, half_size + vec2{0.87, 0.87}, abs(local))
                edge := smoothstep(0.0, 0.24, in_room) * (1.0 - crop.x) * (1.0 - crop.y)
                end_plane := camera.opening_color[i].a
                edge *= 1.0 - smoothstep(end_plane - 0.24, end_plane, in_room)
                cutoff := 1.0 - smoothstep(0.23, 1.0, d2 / (reach * reach))
                power := camera.opening_color[i].rgb * (edge * cutoff)
                inv := inversesqrt(0.067 + d2)
                area := 4.0 * half_size.x * half_size.y
                spread := (0.55 + 0.45 * in_room * inv) * area / (1.45 * area + d2)
                receive := max(0.0, 0.35 + 0.65 * dot(n, toward) * inv)
                light += power * spread * receive
                approach := -dot(bounce.xz, dir)
                hit := vec2{dot(bounce.xz, tangent), bounce.y} * in_room - local * approach
                outline := abs(hit) - half_size * approach
                blur := 0.07 + 0.13 * in_room
                image := (1.0 - smoothstep(-blur, blur, max(outline.x, outline.y))) * smoothstep(0.0, 0.25, approach)
                pane_highlight += power * (image * 0.628 + spread * receive * 0.07)
            }
        }
    }
    // Point lights such as headlights, fires and lamps fade smoothly to zero at the radius.
    // Give oblique faces a little light to keep cube sides visible.
    // Lights occupy consecutive slots. Skip the loop entirely during the day.
    // Avoid an early loop break here: it produces black surfaces on older
    // Android SwiftShader drivers, including when no point lights are active.
    local_metal := vec3{0.0}
    if camera.point_pos[0].w != 0.0 {
        clearance := 1.0
        for i in 0..8 {
            radius := camera.point_pos[i].w
            if radius > 0.0 {
                to := camera.point_pos[i].xyz - pixel.world.xyz
                d := length(to)
                fall := clamp(1.0 - d / radius, 0.0, 1.0)
                facing_l := dot(n, to / max(d, 0.001))
                power := camera.point_col[i].rgb * camera.point_col[i].a * fall * fall
                light += power * (0.25 + 0.75 * max(facing_l, 0.0))
                if !compact_mode && pixel.material.y >= 63.5 && pixel.material.y < 127.5 {
                    reflection_dir := reflect(normalize(pixel.world.xyz - camera.eye.xyz), n)
                    align := max(dot(reflection_dir, to / max(d, 0.001)), 0.0)
                    highlight := pow(align, mix(48.0, 3.0, pixel.rect.y))
                    local_metal += power * max(facing_l, 0.0) * (0.18 + 0.82 * highlight)
                }
            } else if radius < 0.0 {
                // A moving capsule subtends a solid angle even if it lies
                // outside the cascade or is smaller than a shadow texel.
                // Approximate its projected area at the nearest point.
                rel := camera.point_pos[i].xyz - pixel.world.xyz
                axis := camera.point_col[i].xyz
                u := clamp(-dot(rel, axis) / max(dot(axis, axis), 1e-10), 0.0, 1.0)
                to := rel + axis * u
                inv := inversesqrt(max(dot(to, to), 1e-10))
                cover := min(-radius * inv, 1.0)
                incidence := max(dot(n, to) * inv, 0.0)
                area := cover * cover * smoothstep(0.14, 0.35, cover)
                clearance *= 1.0 - camera.point_col[i].a * incidence * area
            }
        }
        light *= max(clearance, 0.18)
    }
    // A light at a perspective camera is naturally occluded by the same
    // depth test as the view. Leave foreground view models out of the beam.
    if !compact_mode && camera.fog.w > 0.0 {
        ray := pixel.world.xyz - camera.eye.xyz
        range2 := max(dot(ray, ray), 0.0001)
        axis := ray * inversesqrt(range2)
        aim := dot(axis, camera.v3.xyz)
        cone := 0.31 * smoothstep(0.877, 0.984, aim) + 0.69 * smoothstep(0.968, 0.997, aim)
        amount := camera.fog.w * cone * smoothstep(0.08, 0.36, range2) / (1.0 + 0.018 * range2)
        light += vec3{3.12, 2.96, 2.51} * amount * (0.19 + 0.81 * max(dot(n, -axis), 0.0))
    }
    return Lighting{visibility: visibility, light: light, incident: incident_light, highlight: pane_highlight, metal: local_metal}
}

fun masked_out(pixel: Pixel, camera: Camera, opacity: f32, view_distance: f32) -> bool {
    coverage := pixel.world.w > 0.5 ? opacity * pixel.color.a : opacity
    // A close leaf can straddle the eye even if all its vertices are
    // outside. Test the depth at the pixel, not the card or tree pivot.
    if pixel.wire.w < -1.5 {
        // Restrict the clearance to the line of sight so the outer
        // branches still frame the subject. Keep normal cast shadows.
        reach := -pixel.wire.w - 2.0
        ortho := camera.v3.w == 1.0 && dot(camera.v3.xyz, camera.v3.xyz) < 0.5
        dir_depth := ortho ? view_distance : dot(pixel.world.xyz - camera.eye.xyz, camera.v3.xyz)
        side2 := max(0.0, view_distance * view_distance - dir_depth * dir_depth)
        radius := 0.31 * reach + 0.28
        edge := smoothstep(0.26, 1.0, side2 / (radius * radius))
        coverage *= max(edge, smoothstep(0.74 * reach, reach, view_distance))
    }
    return coverage < alpha_cutoff(pixel.material.y) || pixel.color.a < 0.01 || outside_sprite(pixel.rect, pixel.material.y)
}

// Camera-space distance from the focus ray. Orthographic rays are
// parallel to row two, also with roll. Keep surfaces behind the subject.
fun sight_window(pixel: Pixel, camera: Camera, target: vec4, inner: f32, outer: f32, facade: bool) -> f32 {
    if target.w <= 0.0 {
        return 0.0
    }
    delta := pixel.world.xyz - target.xyz
    ray := camera.eye.w > 1.5 ? camera.eye.xyz - target.xyz : -camera.v2.xyz
    ray *= inversesqrt(max(dot(ray, ray), 1.0e-16))
    front := dot(delta, ray)
    radial := delta - ray * front
    fraction := dot(radial, radial) * target.w
    if facade {
        // The opening follows a standing figure. Preserve the roof and
        // posts either side of the target, especially on narrow screens.
        up := dot(radial, normalize(camera.v1.xyz))
        fraction += 0.96 * max(0.0, dot(radial, radial) - up * up) * target.w
    } else if pixel.wire.x < -1.5 && pixel.wire.z > 0.5 {
        // The open core fits an upright silhouette. Loose tips separate
        // further than stiff stems. The break in the canopy follows the
        // rest-pose vertices, even while the wind changes direction.
        up := dot(radial, normalize(camera.v1.xyz))
        side2 := max(0.0, dot(radial, radial) - up * up)
        fraction = (1.43 * side2 + 0.79 * up * up) * target.w
        flex := -2.0 - pixel.wire.x
        fringe := smoothstep(0.14, 0.95, 0.56 * flex + 0.62 * pixel.wire.y)
        inner = 0.085 + 0.098 * fringe
        outer = mix(0.42, 1.63, fringe) * outer
    }
    return (1.0 - smoothstep(inner, outer, fraction)) * smoothstep(-0.18, 0.14, front)
}

// Directional filtering matters on grazing views of a river. The pixel
// can cover half a metre upstream and still resolve ripples across it.
fun capillary(k: vec2, dx: vec2, dy: vec2) -> f32 {
    change := abs(vec2{dot(dx, k), dot(dy, k)})
    return 1.0 - smoothstep(0.64, 2.93, max(change.x, change.y))
}

fun inlet_surface(pixel: Pixel, camera: Camera, bed: vec3, visibility: f32, dx: vec2, dy: vec2, depth: f32) -> vec3 {
    t := pixel.material.x
    p := pixel.world.xz
    // The long, low swell changes the direction of the shorter waves.
    // It contributes very little light itself. Closed phases meet at 32 s.
    wind := sin(vec3{dot(p, vec2{0.58, 0.33}), dot(p, vec2{0.217, -0.62}), dot(p, vec2{-0.392, 0.165})} + vec3{-3.0, 4.0, 2.0} * t)
    k0 := vec2{-2.19, 4.91}
    k1 := vec2{3.63, 2.77}
    k2 := vec2{-3.18, 10.52}
    k3 := vec2{2.47, 15.31}
    k4 := vec2{-6.12, 27.7}
    k5 := vec2{10.82, 32.31}
    long_wave := sin(vec2{dot(p, k0), dot(p, k1)} + vec2{-9.0, -7.0} * t + wind.zx * 2.113 + wind.xy * 1.275)
    long_wave *= vec2{capillary(k0, dx, dy), capillary(k1, dx, dy)}
    crest := sin(vec2{dot(p, k2), dot(p, k3)} + vec2{-13.0, -17.0} * t + 5.17 * wind.yx + 1.26 * long_wave.yx + 0.56 * long_wave)
    crest *= vec2{capillary(k2, dx, dy), capillary(k3, dx, dy)}
    texture_wave := sin(vec2{dot(p, k4), dot(p, k5)} + vec2{-24.0, -27.0} * t + 7.13 * wind.xz + 2.83 * long_wave.yx + 1.35 * crest)
    texture_wave *= vec2{capillary(k4, dx, dy), capillary(k5, dx, dy)}
    fetch := 0.86 + 0.21 * wind.z - 0.13 * wind.y
    chop := crest * 0.032 + texture_wave * 0.028
    slope := vec2{0.53 * chop.y - 0.37 * chop.x, chop.x + 0.78 * chop.y} * fetch
    slope += (long_wave + long_wave.yx * vec2{-0.32, 0.53}) * 0.011
    normal := normalize(vec3{slope.x, 1.0, slope.y})
    to_eye := normalize(camera.eye.w > 1.5 ? camera.eye.xyz - pixel.world.xyz : -camera.v2.xyz)
    reflected := reflect(-to_eye, normal)
    grazing := 1.0 - clamp(dot(to_eye, normal), 0.0, 1.0)
    fresnel := 0.071 + 0.82 * grazing * grazing * grazing * grazing
    sky := mix(camera.ambient.rgb * vec3{0.74, 0.83, 0.92}, camera.fog_color.rgb, 0.28)
    lobe := clamp(dot(reflected, -camera.sun.xyz), 0.0, 1.0)
    // Broken highlights on a sheltered channel. The orthographic view
    // has the same incident angle across the whole bay. At low sun a
    // broad specular lobe would turn every crest into a white stripe.
    sun := 0.069 * pow(lobe, 51.0) + 0.34 * pow(lobe, 718.0)
    glints := smoothstep(1.77, 2.57, crest.x + texture_wave.y * 0.91 + texture_wave.x * 0.69)
    tint := 0.972 + 0.013 * wind.z + 0.021 * crest.x - 0.014 * texture_wave.y
    colour := mix(bed * tint, sky, fresnel)
    colour += visibility * (camera.light.rgb * sun + (sky + camera.light.rgb) * glints * 0.078)
    // A wavelet briefly lifts off the gravel before it meets the bank.
    // Use the existing filtered phases. A white alpha is open water, even
    // at the trough, and adds no seams between adjoining water surfaces.
    if depth < 0.997 {
        wash := depth + dot(long_wave, vec2{0.058, 0.044}) + 0.063 * crest.y + 0.028 * texture_wave.x
        bank := 1.0 - smoothstep(0.25, 0.71, wash)
        luma := dot(bed, vec3{0.25, 0.61, 0.14})
        gravel := vec3{0.997, 1.021, 0.984} * luma * (0.65 + 0.13 * texture_wave.y + 0.11 * crest.x)
        lip := 1.0 - smoothstep(0.013, 0.083, abs(wash - 0.432))
        froth := smoothstep(0.19, 1.54, long_wave.x + crest.x - texture_wave.x)
        colour = mix(colour, gravel, bank * 0.94) + sky * (0.22 * lip * froth)
    }
    return colour
}

struct SurfaceSample {
    texel: vec4
    glint: f32
}

fun surface_sample(
    pixel: Pixel, camera: Camera, atlas: texture2D, linear_sampler: sampler,
    legacy: bool, compact_mode: bool, use_glow: bool, n: vec3, pixel_span: vec3
) -> SurfaceSample {
    texcoord := atlas_uv(pixel.uv, pixel.rect, pixel.material.y)
    if compact_mode {
        texel := sample(atlas, linear_sampler, texcoord)
        return SurfaceSample{texel: texel, glint: 0.0}
    }
    glint := 0.0
    water_warp := vec2{0.0}
    if pixel.material.y >= 127.5 && pixel.material.y < 255.5 {
        incident := normalize(pixel.world.xyz - camera.eye.xyz)
        roughness := pixel.rect.y
        dir := reflect(incident, n)
        // A world-space ripple breaks up streaks at grazing angles without
        // changing the direction of reflections on smooth glass.
        p := pixel.world.xyz + vec3{pixel.rect.x, 0.0, pixel.rect.z}
        // Attenuate each wave when its phase varies by more than a radian
        // over one pixel. A glancing view can otherwise turn into stripes.
        phase := vec2{p.x * 15.7 + p.z * 8.1, p.z * 19.7 + p.y * 7.3}
        detail := vec2{p.z * 34.0 - p.x * 11.0, p.x * 31.1 - p.y * 8.2}
        phase_span := vec2{dot(pixel_span.xz, vec2{15.7, 8.1}), dot(pixel_span.zy, vec2{19.7, 7.3})}
        detail_span := vec2{dot(pixel_span.zx, vec2{34.0, 11.0}), dot(pixel_span.xy, vec2{31.1, 8.2})}
        // Short capillaries travel across broad ripples. Independent
        // directions, modulation of the amplitude and a bent wavefront
        // keep two sets of parallel waves from drawing a regular lattice.
        drift := vec3{0.0}
        if pixel.rect.w > 0.0 {
            drift_phase := vec3{dot(p.xz, vec2{1.311, -1.821}), dot(p.xz, vec2{0.712, 2.462}), dot(p.xz, vec2{-4.186, 1.898})}
            drift = sin(drift_phase + pixel.rect.zxx * vec3{4.6, 5.3, -8.1})
            phase = vec2{dot(p.xz, vec2{4.71, 14.53}), dot(p.xz, vec2{-11.51, 18.29})}
            detail = vec2{dot(p.xz, vec2{-8.29, 31.07}), dot(p.xz, vec2{20.54, 38.81})}
            phase += drift.xz * 2.43 + drift.zy * 1.32 + pixel.rect.xz * 8.72
            detail += drift.zx * 3.87 + drift.yy * 2.73 + pixel.rect.zx * 14.65
            phase_span = vec2{dot(pixel_span.xz, vec2{5.9, 16.5}), dot(pixel_span.xz, vec2{12.5, 19.4})}
            detail_span = vec2{dot(pixel_span.xz, vec2{10.4, 33.7}), dot(pixel_span.xz, vec2{19.4, 39.3})}
        }
        ripple := sin(phase) * (1.0 - smoothstep(vec2{0.7}, vec2{2.1}, phase_span))
        ripple += 0.57 * sin(detail) * (1.0 - smoothstep(vec2{0.7}, vec2{2.1}, detail_span))
        if pixel.rect.w > 0.0 {
            swell_phase := vec3{dot(p.xz, vec2{-0.744, 2.746}), dot(p.xz, vec2{1.782, 5.873}), dot(p.xz, vec2{3.367, 1.935})}
            swell := sin(swell_phase + pixel.rect.zxz * vec3{2.89, 8.92, -2.92} + drift.yxz * vec3{0.46, 1.03, 0.563})
            swell_width := vec3{dot(pixel_span.xz, vec2{0.74, 2.75}), dot(pixel_span.xz, vec2{1.78, 5.87}), dot(pixel_span.xz, vec2{3.37, 1.94})}
            swell *= 1.0 - smoothstep(vec3{0.53}, vec3{2.31}, swell_width)
            wave := swell.xy * vec2{0.0076, 0.0122} + swell.zx * vec2{0.0067, 0.0081}
            wave += (ripple.xy * vec2{0.011, 0.0131} + ripple.yx * vec2{-0.0061, 0.0092}) * (0.82 + 0.26 * drift.y + 0.157 * drift.z)
            wave *= pixel.rect.w
            surface := normalize(n + vec3{wave.x, 0.0, wave.y})
            dir = reflect(incident, surface)
            lobe := clamp(dot(dir, -camera.sun.xyz), 0.0, 1.0)
            glint = 0.174 * pow(lobe, 88.0) + 1.28 * pow(lobe, 1240.0)
            water_warp = wave
            dir.y = abs(dir.y)
        } else {
            dir.xy += ripple * (0.016 * roughness * roughness)
            dir = normalize(dir)
        }
        if pixel.rect.y < 0.0 {
            // Reflected clip coordinates, including lens roll. Offset
            // only within the overscan of the reflected render target.
            base := vec4{camera.eye.w > 1.5 ? pixel.world.xyz - camera.eye.xyz : pixel.world.xyz, 1.0}
            uv := vec2{dot(camera.v0, base), dot(camera.v1, base)} / max(0.001, dot(camera.v3, base))
            lateral := dot(normalize(camera.v0.xyz).xz, water_warp)
            longitudinal := dot(camera.v3.xz, water_warp)
            distance := max(0.0, dot(camera.v3, base))
            shift := vec2{lateral, longitudinal + dot(camera.v1.xz, water_warp) * 0.854}
            shift *= vec2{0.66, 1.36} * smoothstep(0.04, 3.1, distance)
            uv = uv * (-pixel.rect.y) + clamp(shift, vec2{-0.072}, vec2{0.072})
            texcoord = vec2{0.5} + vec2{-0.5, camera.shadow.z - 0.5} * uv
        } else {
            texcoord = vec2{0.5 + atan(dir.z, dir.x + 0.000001) * 0.15915494, 0.5 - asin(clamp(dir.y, -1.0, 1.0)) * 0.31830989}
        }
    }
    // Atan traverses the equirectangular seam from 1 to 0. Implicit
    // derivatives there would read the last mip and draw a vertical stripe.
    // Compute gradients outside the branch for WGSL uniformity. Other
    // materials keep the same gradients and the same single texture read.
    tex_dx := ddx(texcoord)
    tex_dy := ddy(texcoord)
    // A curved or nearly edge-on surface can switch its dominant
    // projection within a fragment quad. An unbounded derivative then
    // samples the *next material* instead of the porcelain or enamel.
    // The coarsest allowed mip footprint fits inside the cell's gutter.
    layout_bits := mod(floor(pixel.material.y + 0.5), 32.0)
    if layout_bits >= 8.0 && layout_bits < 16.0 {
        cell_margin := 0.033 / max(1.0, pixel.rect.w)
        tex_dx *= min(1.0, cell_margin / max(length(tex_dx), 0.0000001))
        tex_dy *= min(1.0, cell_margin / max(length(tex_dy), 0.0000001))
    }
    if pixel.material.y >= 127.5 && pixel.material.y < 255.5 {
        tex_dx.x -= floor(tex_dx.x + 0.5)
        tex_dy.x -= floor(tex_dy.x + 0.5)
    }
    if legacy {
        // ES 2 can offset the implicit LOD on the rare wrapped derivative.
        seam := vec2{ddx(texcoord.x), ddy(texcoord.x)} - vec2{tex_dx.x, tex_dy.x}
        texel := sample_bias(atlas, linear_sampler, texcoord, -12.0 * min(1.0, dot(seam, seam)))
        return SurfaceSample{texel: texel, glint: glint}
    }
    // A blade viewed from above can be almost edge-on. An isotropic
    // footprint then turns every root on its card into a single dark
    // stripe. Recover up to one mip on elongated footprints within a
    // few metres of the eye. Keep a single read on mobile GPUs.
    if use_glow && pixel.wire.w < 0.0 && pixel.wire.w > -0.5 {
        major2 := max(dot(tex_dx, tex_dx), dot(tex_dy, tex_dy))
        area := abs(tex_dx.x * tex_dy.y - tex_dx.y * tex_dy.x)
        taper := 1.0 + pixel.wire.w * (1.0 - smoothstep(0.12, 0.77, area / max(major2, 1e-10)))
        tex_dx *= taper
        tex_dy *= taper
    }
    texel := sample_grad(atlas, linear_sampler, texcoord, tex_dx, tex_dy)
    // At grazing incidence the largest screen derivative selects a mip
    // much wider than the objects between lanes. Project the footprint
    // onto its longer axis in texel space (charts may be non-square).
    // Four shorter footprints restore the cross-axis contrast without
    // a negative LOD bias or reliance on an optional GL extension.
    footprint_x := ddx(texcoord)
    footprint_y := ddy(texcoord)
    if pixel.wire.w < -0.5 && pixel.wire.w > -1.5 {
        dimensions := vec2{texture_size(atlas, linear_sampler, 0)}
        u := footprint_x * dimensions
        v := footprint_y * dimensions
        dominant := dot(u, u) >= dot(v, v) ? u : v
        weight := vec2{dot(u, dominant), dot(v, dominant)}
        weight *= inversesqrt(max(dot(weight, weight), 1.0e-10))
        major := footprint_x * weight.x + footprint_y * weight.y
        minor := footprint_y * weight.x - footprint_x * weight.y
        ratio := length(major * dimensions) / max(1.0, length(minor * dimensions))
        if ratio > 1.25 {
            dx := major * 0.25
            sum := sample_grad(atlas, linear_sampler, texcoord - major * 0.375, dx, minor)
            sum += sample_grad(atlas, linear_sampler, texcoord - major * 0.125, dx, minor)
            sum += sample_grad(atlas, linear_sampler, texcoord + major * 0.125, dx, minor)
            sum += sample_grad(atlas, linear_sampler, texcoord + major * 0.375, dx, minor)
            texel = mix(texel, sum * 0.25, smoothstep(1.25, 2.5, ratio))
        }
    }
    return SurfaceSample{texel: texel, glint: glint}
}

struct Weathered {
    texel: vec4
    light: vec3
    reflection: vec3
}

// Evaluate the footprint once, before any divergent discard or material test.
struct TerrainGradients {
    ground_dx: vec2
    ground_dy: vec2
    floor_dx: vec2
    floor_dy: vec2
}

fun surface_weather(
    pixel: Pixel, camera: Camera, atlas: texture2D, linear_sampler: sampler,
    legacy: bool, texel: vec4, lighting: Lighting, flags: f32, settled: bool,
    gradients: TerrainGradients, view_distance: f32, pixel_span: vec3, n: vec3, facing: f32
) -> Weathered {
    light := lighting.light
    visibility := lighting.visibility
    reflection := vec3{0.0}
    if mod(flags, 32.0) >= 16.0 && mod(flags, 32.0) < 24.0 {
        grain: f32
        mineral: f32
        if pixel.rect.w < 0.0 {
            layer := clamp(texel.a * 6.0, 0.0, 6.0)
            first := min(5.0, floor(layer))
            repeat_scale := 1.0 / max(0.01, -pixel.rect.w)
            xy := pixel.world.xz * repeat_scale
            dx := gradients.ground_dx * repeat_scale
            dy := gradients.ground_dy * repeat_scale
            footprint := max(length(dx), length(dy))
            settle := 1.0 - smoothstep(0.036, 0.17, footprint)
            // At grazing angles the fine grass pattern quickly averages
            // to grey. Re-use the same neutral tile at a fixed world scale,
            // never zoom it with the camera. Fade the two frequency bands
            // independently so moving across a mip boundary cannot drag it.
            broad := 0.0
            detail := vec4{0.5, 0.5, 0.0, 0.0}
            // textureGrad remains well defined on either side of this
            // branch. The implicit-derivative path must always fetch both.
            if !legacy && pixel.rect.x > 0.0 {
                broad = smoothstep(2.17, 3.04, layer) * smoothstep(9.0, 34.0, view_distance)
                broad *= 1.0 - smoothstep(0.059, 0.293, footprint * (-pixel.rect.w * pixel.rect.x))
            }
            if legacy || settle > 0.0 {
                low := soil_sample(atlas, linear_sampler, legacy, first, xy, dx, dy)
                high := soil_sample(atlas, linear_sampler, legacy, first + 1.0, xy, dx, dy)
                detail = mix(low, high, layer - first)
            }
            grain = 0.5 + (detail.r - 0.5) * settle
            mineral = 1.0 - smoothstep(1.0, 2.2, layer)
            leaf := (detail.g - 0.5) * settle
            if !legacy && broad > 0.0 {
                scale := pixel.rect.x
                patch_grain := soil_sample(
                    atlas, linear_sampler, legacy, 3.0, pixel.world.xz * scale, gradients.ground_dx * scale, gradients.ground_dy * scale
                ).rg - 0.5
                grain += 0.942 * patch_grain.r * broad
                leaf += 0.794 * patch_grain.g * broad
            }
            leaves := vec3{-0.96, 0.36, -0.17} * leaf
            micro := normalize(n + 0.79 * settle * vec3{detail.b, 0.0, detail.a})
            incidence := max(dot(micro, -camera.sun.xyz), 0.0) - max(facing, 0.0)
            light = max(vec3{0.0}, light + camera.light.rgb * (0.79 * visibility * incidence))
            texel.rgb *= max(vec3{0.08}, vec3{1.0 + 1.66 * (grain - 0.5)} + leaves)
        } else {
            scale := vec2{1.0, 0.5} / max(0.01, pixel.rect.w)
            p := pixel.rect.xz * scale
            uv := 1.0 - abs(2.0 * fract(p * 0.5) - 1.0)
            cell := vec2{0.485, 0.97}
            detail_uv := vec2{0.0075, 0.015} + uv * cell
            dx := gradients.floor_dx * scale * cell
            dy := gradients.floor_dy * scale * cell
            // ES 2 has no core textureGrad. These mirrored UVs are continuous,
            // and all fragments of a ground primitive select the same branch.
            organic := detail_at(atlas, linear_sampler, legacy, detail_uv, dx, dy).a
            stone := detail_at(atlas, linear_sampler, legacy, detail_uv + vec2{0.5, 0.0}, dx, dy).a
            slope := 1.0 - smoothstep(0.67, 0.94, normalize(pixel.normal).y)
            vegetation := smoothstep(0.008, 0.042, texel.g - texel.b)
            grain = mix(organic, stone, max(slope, 1.0 - vegetation))
            if settled {
                // Keep footprints, ochre earth, dark shore and relief from the
                // original survey. Fine detail shares the summer texture reads.
                earth := smoothstep(0.01, 0.105, texel.r - texel.g)
                trodden := earth * (1.0 - 0.44 * smoothstep(0.41, 0.66, texel.r))
                // Snow settles on the ledges. Let the exposed layer break
                // through on steep faces, without an extra texture fetch.
                broken := (stone - 0.5) * 0.31 + (organic - 0.5) * 0.13
                rise := smoothstep(0.688, 0.938, n.y + broken * slope)
                speck := (grain - 0.5) * 0.48
                snow := clamp(0.965 - 0.64 * trodden + speck * 0.21, 0.0, 1.0) * rise
                ashen := dot(texel.rgb, vec3{0.25, 0.61, 0.14})
                frost := vec3{0.809, 0.866, 0.934} * (0.78 + ashen * 0.45 + speck)
                grit := mix(vec3{ashen}, texel.rgb, 0.53) * (0.60 + grain * 0.80)
                texel.rgb = mix(grit, frost, snow)
            } else {
                texel.rgb *= 0.50 + grain
            }
            if pixel.rect.y > 1.5 {
                // Wind-scoured faces reveal the dip of the rock. Project
                // the joints in world space across the terrain mesh, and
                // filter them away at the atlas scale. Reuse grain rather
                // than sampling an extra triplanar material on mobile.
                if slope > 0.03 && pixel.world.y > 0.3 {
                    uvw := vec2{dot(pixel.world.xyz, vec3{0.116, 0.048, -0.058}), dot(pixel.world.xyz, vec3{-0.042, 0.207, 0.035})}
                    warp := sin(uvw.yx * vec2{3.17, 4.28} + uvw * 2.37)
                    seam := fract(uvw + warp * 0.077 + (grain - 0.5) * vec2{0.139, 0.093})
                    cut := min(abs(seam.x - 0.412) + 0.044 * max(warp.y, 0.0), abs(seam.y - 0.676) * 1.42 + 0.055 * max(-warp.x, 0.0))
                    shade := smoothstep(0.007, 0.057, cut)
                    ridge := smoothstep(0.35, 1.47, pixel.world.y) * slope * (1.0 - smoothstep(0.23, 1.4, max(pixel_span.x, pixel_span.z)))
                    grey := dot(texel.rgb, vec3{0.25, 0.61, 0.14})
                    ore := mix(texel.rgb, vec3{grey} * vec3{0.969, 1.009, 1.054}, 0.53)
                    texel.rgb = mix(texel.rgb, ore * (0.868 + 0.145 * shade + 0.095 * warp.x + 0.071 * warp.y + 0.105 * (grain - 0.5)), ridge)
                }
                // Water at the datum washes snow off the lower rocks.
                // Let the salt line break up along the grain of the stone.
                pores := (organic - 0.5) * 0.28 + (stone - 0.5) * 0.71
                seam := dot(pixel.world.xz, vec2{0.83, -0.58})
                drift := 0.067 * sin(seam + 0.7 * sin(dot(pixel.world.xz, vec2{0.26, 0.51})))
                elevation := pixel.world.y + pores + drift
                wash := 1.0 - smoothstep(0.028, 0.44 + 0.29 * slope, elevation)
                submerged := 1.0 - smoothstep(-0.04, 0.15, elevation)
                rock := mix(vec3{0.207, 0.202, 0.174}, vec3{0.437, 0.422, 0.389}, stone)
                texel.rgb = mix(texel.rgb, rock * (0.45 + 1.04 * grain), wash * 0.96)
                texel.rgb *= 1.0 - 0.36 * submerged
            }
            mineral = 1.0 - smoothstep(0.011, 0.054, texel.g - texel.b)
        }
        wet := pixel.rect.y > 1.5 ? pixel.rect.y - 2.0 : pixel.rect.y
        if wet > 0.0 {
            // The substrate soaks up light. Water pools in relatively smooth
            // mineral patches and picks up the horizon at grazing angles.
            stone_fraction := mineral
            xy := pixel.world.xz
            ripples := sin(vec3{dot(xy, vec2{9.38, 3.19}), dot(xy, vec2{5.81, -7.18}), dot(xy, vec2{-3.26, -1.213})})
            q := xy + ripples.xy * 0.047 + ripples.z * vec2{0.27, 0.37}
            waves := sin(vec3{dot(q, vec2{0.754, -0.33}), dot(q, vec2{0.47, 2.86}), dot(q, vec2{-0.32, -1.77})})
            hollow := dot(waves, vec3{0.13, 0.068, 0.099}) + ripples.y * 0.033 - (grain - 0.5) * 0.67
            puddle := smoothstep(0.449, 0.521, hollow + 0.362 * wet) * smoothstep(0.984, 0.999, n.y)
            film := stone_fraction * (0.32 + 0.52 * puddle)
            gloss := wet * (film + 0.027)
            texel.rgb *= 1.0 - wet * (0.19 + 0.15 * stone_fraction + 0.16 * film)
            reflected := reflect(normalize(pixel.world.xyz - camera.eye.xyz), n)
            edge := 1.0 - clamp(reflected.y, 0.0, 1.0)
            lobe := max(dot(reflected, -camera.sun.xyz), 0.0)
            lobe = lobe * lobe
            lobe *= lobe
            lobe *= lobe
            lobe *= lobe
            lobe *= lobe
            pale := mix(camera.ambient.rgb, camera.fog_color.rgb, edge)
            breakup := 0.86 + grain * 0.27
            reflection = gloss * breakup * (pale * (0.06 + 0.51 * edge * edge) + camera.light.rgb * lobe * visibility * 0.81)
        }
        texel.a = 1.0
    } else if settled {
        // Accumulate on exposed upward faces. Occluded undersides stay clear.
        // The broad, continuous variation avoids shimmering at the silhouette.
        p := pixel.world.xyz
        // A regular triangular wave exposes a grid on a large snowy plain.
        // Bend the two main ridges independently at the scale of a dune,
        // then fade the fine ripples before they occupy a single pixel.
        sweep := vec2{dot(p.xz, vec2{0.231, 0.093}), dot(p.xz, vec2{-0.117, 0.169})}
        front := sin(sweep + 1.92 * sin(sweep.yx * 0.37 + vec2{0.45, 1.81}))
        phase := vec2{dot(p, vec3{1.247, 0.934, 0.579}), dot(p, vec3{-0.419, 0.671, 1.873})}
        ripple := sin(phase + front * 3.1)
        fade := 1.0 - smoothstep(0.28, 1.27, max(pixel_span.x, pixel_span.z))
        level := 0.25 + dot(front, vec2{0.061, 0.044}) + fade * dot(ripple, vec2{0.052, 0.038})
        up := n.y + (level - 0.24) * 0.55
        gray := dot(texel.rgb, vec3{0.25, 0.61, 0.14})
        // Only palette tiles carry the exposure in their tint. On a
        // mirrored, weathered surface keep a trace of exposed material
        // down the dark joints. Use the filtered albedo already in hand.
        indexed := flags >= 8.0 && flags < 16.0
        exposure := smoothstep(0.45, 0.94, pixel.color.g)
        crown := smoothstep(0.545, 1.015, up) * (0.40 + 0.71 * smoothstep(0.12, 0.44, gray))
        if flags >= 24.0 {
            rock := clamp((gray - 0.41) * 1.26, -0.31, 0.26)
            pocket := up + rock + 0.46 * (level - 0.25)
            edge := pixel.world.y + rock * 1.27 + 1.34 * (level - 0.25)
            crown = smoothstep(0.49, 0.984, pocket) * (0.56 + 0.51 * smoothstep(0.17, 0.49, gray))
            crown *= smoothstep(0.055, 0.46, edge)
        }
        amount := indexed ? smoothstep(0.32, 0.77, up) * exposure : crown
        brightness := 0.845 + gray * 0.22 + level * 0.17
        frost := vec3{0.855, 0.913, 0.976} * brightness
        cold := mix(texel.rgb, vec3{gray} * vec3{0.84, 0.95, 1.04}, indexed ? 0.08 : 0.35)
        texel.rgb = mix(cold, frost, amount * (indexed ? 0.966 : 0.90))
    }
    return Weathered{texel: texel, light: light, reflection: reflection}
}

fun grid_color(pixel: Pixel, camera: Camera, rgb: vec3, n: vec3) -> vec3 {
    // Derivatives must run through uniform control flow on WebGPU.
    without_grid := rgb
    an := abs(n)
    q := an.x > an.y && an.x > an.z ? pixel.world.yz : (an.y > an.z ? pixel.world.xz : pixel.world.xy)
    if camera.grid.w < -0.5 {
        // Each editable quad has 0..1 UVs. Subdivision children retain
        // their parent's UV patch, so only true control edges are drawn.
        width := max(fwidth(pixel.uv), vec2{0.000001})
        border := min(abs(pixel.uv), abs(vec2{1.0} - pixel.uv)) / width
        ink := 1.0 - smoothstep(0.2, 1.1, min(border.x, border.y))
        // A shared curved edge must stay legible at ordinary zoom. Fade
        // only subpixel cells, rather than dropping adjacent 3–6px quads.
        visible_cell := smoothstep(0.75, 1.5, 1.0 / max(width.x, width.y))
        wire := mix(ink * visible_cell, polygon_wire(pixel), step(0.5, pixel.wire.w))
        rgb = mix(rgb, camera.grid_origin.rgb, wire * camera.grid.z)
    } else if camera.grid.w > 0.5 {
        relative := pixel.world.xyz - camera.grid_origin.xyz
        local := vec3{dot(relative, camera.grid_x.xyz), dot(relative, camera.grid_y.xyz), dot(relative, camera.grid_z.xyz)}
        local_n := abs(vec3{dot(n, camera.grid_x.xyz), dot(n, camera.grid_y.xyz), dot(n, camera.grid_z.xyz)})
        q = local_n.x > local_n.y && local_n.x > local_n.z ? local.yz : (local_n.y > local_n.z ? local.xz : local.xy)
        // Local world-mm derivatives, not camera-to-model-centre distance:
        // an approaching visible face refines before the eye enters it.
        footprint := max(fwidth(q), vec2{0.00000001})
        desired := max(max(footprint.x, footprint.y) * 5.0, max(camera.grid.x, 0.1))
        minimum := max(camera.grid.x, 0.1)
        cell := desired <= minimum ? minimum : max(pow(10.0, ceil(log2(desired) / log2(10.0))), minimum)
        amount := max(coordinate_grid_layer(q, cell, 0.0), coordinate_grid_layer(q, cell * 10.0, 1.0)) * camera.grid.z
        if camera.grid_focus.w >= 0.0 {
            curvature := length(fwidth(n)) / max(max(footprint.x, footprint.y), 0.00000001)
            curved := smoothstep(0.0005, 0.002, curvature)
            radius := camera.grid_focus.w
            focus_distance := distance(pixel.world.xyz, camera.grid_focus.xyz)
            focus_fade := radius > 0.0 ? 1.0 - smoothstep(radius * 0.6, radius, focus_distance) : 0.0
            amount *= mix(1.0, focus_fade, curved)
        }
        luminance := dot(rgb, vec3{0.2126, 0.7152, 0.0722})
        ink := luminance < 0.25 ? vec3{0.85} : vec3{0.025}
        rgb = mix(rgb, ink, amount)
    } else {
        q /= max(camera.grid.x, 0.00001)
        w := max(fwidth(q), vec2{0.0001})
        d := abs(fract(q - 0.5) - 0.5) / w
        thin := (1.0 - clamp(min(d.x, d.y), 0.0, 1.0)) * clamp((1.0 / max(w.x, w.y) - 4.0) / 4.0, 0.0, 1.0)
        qb := q / camera.grid.y
        wb := max(fwidth(qb), vec2{0.0001})
        db := abs(fract(qb - 0.5) - 0.5) / wb
        bold := (1.0 - clamp(min(db.x, db.y) - 0.5, 0.0, 1.0)) * clamp((1.0 / max(wb.x, wb.y) - 3.0) / 3.0, 0.0, 1.0)
        rgb = mix(rgb, rgb * 0.45, max(thin * 0.5, bold * 0.65) * camera.grid.z)
    }
    return mix(rgb, without_grid, step(0.5, mod(floor(pixel.material.y + 0.5), 2.0)))
}

fun finish_surface(
    pixel: Pixel, camera: Camera, shadow_map: texture2D, shadow_sampler: sampler,
    legacy: bool, compact_mode: bool,
    rgb: vec3, color: vec4, n: vec3, texel: vec4,
    reflection: vec3, visibility: f32, light: vec3, painted_gloss: f32, view_distance: f32
) -> vec4 {
    // Values 5..260 carry a second weight. Leave a half-unit gap
    // around each code to tolerate perspective interpolation.
    aperture: highp f32 = max(0.0, floor((pixel.world.w - 0.5) * 0.125))
    paint: highp f32 = pixel.world.w - aperture * 8.0
    transmission := 0.0
    // Keep the compact variant free of discard so opaque geometry still
    // benefits from early depth tests on mobile GPUs.
    // A camera fade never changes the shadow map. For local windows the
    // alpha is resolved on the nearest skin of the entire group, even if
    // the line of sight crosses many opaque cards on different trees.
    dissolve := paint - (1.0 + 2.0 * floor(0.5 * paint - 0.25))
    if pixel.world.w > 0.5 && (dissolve > 0.00001 || aperture >= 5.0) {
        if aperture >= 5.0 {
            edge := mix(0.81, 1.12, texel.a)
            a := sight_window(pixel, camera, camera.primary_sight, 0.064, edge, false)
            b := sight_window(pixel, camera, camera.secondary_sight, 0.064, edge, false)
            dissolve = 0.904 * max(dissolve * a, ((aperture - 5.0) / 255.0) * b)
        } else if aperture == 4.0 {
            // Retain the timber and the snow at the edges of a large roof.
            // Only the space around the person needs full transmission.
            // Match model.facade_window when picking an opaque edge.
            primary := sight_window(pixel, camera, camera.primary_sight, 0.198, 0.93, true)
            secondary := sight_window(pixel, camera, camera.secondary_sight, 0.198, 0.93, true)
            clear := max(primary, secondary)
            dissolve *= mix(0.16, 1.24, clear)
        } else if aperture == 1.0 || aperture == 2.0 {
            target := aperture == 2.0 ? camera.secondary_sight : camera.primary_sight
            // Feather between branch tips. Even the centre retains a
            // trace of the foreground, so the tree still reads as a tree.
            dissolve *= 0.904 * sight_window(pixel, camera, target, 0.064, mix(0.81, 1.12, texel.a), false)
        }
        if aperture > 0.0 && paint < 2.5 {
            transmission = clamp(dissolve, 0.0, 1.0)
        } else if !compact_mode {
            threshold := fract(52.982 * fract(dot(pixel.pos.xy, vec2{0.06711056, 0.00583715})))
            if threshold < dissolve {
                discard
            }
        }
    }
    if !compact_mode && camera.fog.z > 0.0 && camera.shadow.x > 0.0 && pixel.world.w > 0.5 {
        rgb = in_scattering(pixel, camera, shadow_map, shadow_sampler, legacy, rgb)
    }
    distance_in_fog := max(0.0, view_distance - camera.fog.x)
    haze := min(distance_in_fog / max(camera.fog.y - camera.fog.x, 0.001), 1.0)
    if camera.low_mist.w > 0.0 {
        // No additional pass, depth read or shadow tap. The opposite bank
        // catches light in the hollows without flattening the treetops.
        low := clamp((camera.low_mist.x - pixel.world.y) * camera.low_mist.y, 0.0, 1.0)
        layer := low * (2.0 - low) * min(1.0, distance_in_fog * camera.low_mist.z)
        haze += (1.0 - haze) * layer * camera.low_mist.w
    }
    haze *= camera.fog_color.a
    // n0.w carries the CPU's opaque-pipeline decision through v_world.w.
    // Never reclassify interpolated tint alpha: mediump rounding near 0.999
    // could turn an alpha-blended texture into opaque coverage.
    coverage := pixel.world.w > 0.5 ? 1.0 - transmission : color.a
    // A guide in the colour target's spare channel separates material
    // boundaries from fine painted details. The composite pass expands it
    // in screen pixels. No duplicate geometry or extra per-object draws.
    if paint > 2.5 {
        view_dir := normalize(camera.eye.xyz - pixel.world.xyz)
        plane := clamp(abs(dot(n, view_dir)), 0.0, 1.0)
        key := dot(n, normalize(vec3{0.43, 0.76, 0.48}))
        front := max(0.0, key) * (0.58 + 0.42 * visibility)
        bounce := clamp(0.5 + 0.5 * n.y, 0.0, 1.0)
        tint := clamp(dot(light, vec3{0.30, 0.57, 0.13}), 0.12, 1.53)
        wash := 0.33 * bounce + 0.52 * front + 0.15 * tint
        band := smoothstep(0.348, 0.516, wash)
        ridge := smoothstep(0.841, 0.938, wash)
        paper := color.rgb
        shade := mix(vec3{0.563, 0.529, 0.645}, vec3{0.976, 0.946, 0.984}, wash)
        shade += vec3{0.086, 0.085, 0.061} * band
        shade += vec3{0.045, 0.040, 0.025} * ridge
        fill := light - vec3{tint}
        glancing := (1.0 - plane) * (1.0 - plane)
        rim := smoothstep(0.22, 0.87, dot(n, vec3{-0.667, 0.562, -0.489})) * (1.0 - plane)
        matte := smoothstep(0.118, 0.626, plane)
        // Warm the reflected line on the light side. Most of the object
        // remains matte, with a short and narrow glint on polished trims.
        brushed := (paper * shade) + min(reflection * 0.24, vec3{0.082}) + paper * (fill * 0.14) + vec3{0.078, 0.062, 0.092} * glancing * band
        brushed *= 0.944 + 0.056 * matte
        swatch := fract(dot(floor(pixel.uv * pixel.rect.w), vec2{0.383, 0.586}))
        if paint > 6.5 {
            // Leave the centre of a portrait open for the eyes and lips.
            cheek := smoothstep(0.08, 0.84, plane)
            flesh := mix(vec3{0.801, 0.711, 0.768}, vec3{1.0, 0.982, 0.974}, cheek)
            sky := smoothstep(-0.342, 0.804, key)
            diffuse := (0.72 * sky + 0.28 * bounce) * (0.87 + 0.13 * visibility)
            flesh *= mix(vec3{0.869, 0.805, 0.847}, vec3{1.046, 1.023, 1.024}, diffuse)
            spec := max(dot(n, normalize(view_dir + vec3{0.419, 0.653, 0.651})), 0.0)
            spec *= spec
            spec *= spec
            spec *= spec
            spec *= spec
            brushed = paper * flesh + vec3{0.037, 0.031, 0.023} * (spec * spec) * visibility
            brushed += vec3{0.087, 0.064, 0.079} * glancing
            brushed += vec3{0.123, 0.132, 0.179} * rim
            coverage = 0.094
        } else {
            if paint > 4.5 {
                sheen := smoothstep(0.34, 0.47, key) * (1.0 - smoothstep(0.51, 0.65, key))
                brushed += (0.032 + 0.056 * paper) * sheen * bounce
                brushed += (vec3{0.096, 0.079, 0.158} + paper * 0.25) * rim
                coverage = 0.39 + 0.19 * swatch - 0.129 * plane
            } else {
                // A warm horizon and a pale window reflected in the top
                // coat. Keep cloth matte, even along sharp fold normals.
                polish := smoothstep(0.32, 0.78, painted_gloss)
                reflected := reflect(-view_dir, n)
                horizon := reflected.y + reflected.x * 0.226
                sky := smoothstep(-0.176, 0.15, horizon)
                window := smoothstep(0.155, 0.342, horizon) * (1.0 - smoothstep(0.365, 0.575, horizon))
                cut := 1.0 - smoothstep(0.018, 0.07, abs(horizon - 0.098))
                edge := smoothstep(0.719, 0.982, dot(reflected, vec3{-0.79, 0.544, 0.282}))
                lacquer := mix(paper, vec3{1.0, 0.914, 0.783}, 0.174)
                strength := polish * (0.58 + 0.42 * visibility)
                brushed += paper * strength * ((sky - 0.54) * 0.318 + 0.346 * window)
                brushed += strength * (lacquer * (0.39 * cut + 0.172 * window + 0.217 * glancing) + vec3{0.278, 0.287, 0.318} * edge)
                brushed += (vec3{0.11, 0.101, 0.151} + paper * 0.18) * rim
                coverage = 0.264 + 0.304 * swatch - 0.124 * plane
            }
        }
        rgb = mix(brushed, color.rgb, pixel.material.x * 0.47)
        if camera.eye.w < 0.5 {
            coverage = 1.0
        }
    }
    return vec4{grade_color(mix(rgb, camera.fog_color.rgb, haze), camera.grade.xy), coverage}
}

// Each entry point supplies constant options. Unused paths disappear
// before the program reaches a driver, including explicit LOD on ES 2.
struct SurfacePass {
    legacy: bool
    compact: bool
    grid: bool
    glow: bool
}

fun shade_surface(
    pixel: Pixel, camera: Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler,
    options: SurfacePass
) -> vec4 {
    legacy := options.legacy
    compact_mode := options.compact
    early_mask := options.glow && !options.grid && !legacy
    n := normalize(pixel.normal)
    facing := dot(n, -camera.sun.xyz)
    lighting: Lighting
    if !early_mask {
        lighting = surface_lighting(
            pixel, camera, shadow_map, shadow_sampler, lightmap, lightmap_sampler, legacy, compact_mode, n, facing
        )
    }
    // Derivatives require uniform control flow, including on WGSL.
    view_distance := distance(pixel.world.xyz, camera.eye.xyz)
    pixel_span := fwidth(pixel.world.xyz)
    fiber_span := fwidth(pixel.uv)
    initial := surface_sample(pixel, camera, atlas, linear_sampler, legacy, compact_mode, options.glow, n, pixel_span)
    texel := initial.texel
    glint := initial.glint
    // The opaque terrain carries both detail layers in its otherwise unused
    // alpha channel. Explicit gradients keep chart borders stable and allow
    // other materials to skip both reads, including on the mobile renderer.
    gradients := TerrainGradients{
        ground_dx: ddx(pixel.world.xz),
        ground_dy: ddy(pixel.world.xz),
        floor_dx: ddx(pixel.rect.xz),
        floor_dy: ddy(pixel.rect.xz)
    }
    packed_flags := floor(pixel.material.y + 0.5)
    mask_tested := false
    if early_mask {
        // Plain cutouts (including wind-bent foliage) use the original atlas
        // alpha. Reject their holes before PCF and local lights. All gradients
        // are available above. Atlas layouts that re-purpose alpha still need
        // the final test after decoding. The grid and ES 2 paths use later
        // derivatives, so they keep their original order.
        mask_tested = packed_flags < 8.0
        if mask_tested && masked_out(pixel, camera, texel.a, view_distance) {
            discard
        }
        lighting = surface_lighting(
            pixel, camera, shadow_map, shadow_sampler, lightmap, lightmap_sampler, legacy, compact_mode, n, facing
        )
    }
    // The vertex stage has already removed the anisotropy bit.
    settled := packed_flags >= 320.0 && packed_flags < 352.0
    flags := settled ? packed_flags - 320.0 : packed_flags
    visibility := lighting.visibility
    pane_highlight := lighting.highlight
    incident_light := lighting.incident
    local_metal := lighting.metal
    weathered := surface_weather(
        pixel, camera, atlas, linear_sampler, legacy, texel, lighting, flags, settled,
        gradients, view_distance, pixel_span, n, facing
    )
    texel = weathered.texel
    light := weathered.light
    reflection := weathered.reflection
    painted_gloss := 0.0
    if flags >= 32.0 && flags < 64.0 {
        // Reflected sky gives a broad shoulder to enamel and polished wood.
        // The smaller sun highlight follows the camera and respects real shadows.
        gloss := texel.a
        painted_gloss = gloss
        to_eye := camera.eye.xyz - pixel.world.xyz
        view_dir := to_eye * inversesqrt(max(dot(to_eye, to_eye), 0.000001))
        reflected := reflect(-view_dir, n)
        sky := smoothstep(-0.18, 0.85, reflected.y)
        grazing := 1.0 - max(dot(n, view_dir), 0.0)
        strength := gloss * gloss
        sky_reflection := camera.ambient.rgb * (0.08 + 0.37 * grazing * grazing) * sky
        alignment := max(dot(reflected, -camera.sun.xyz), 0.0)
        lobe := pow(alignment, mix(3.0, 40.0, strength))
        sun_reflection := camera.light.rgb * (0.24 + gloss * 0.40) * lobe * visibility * smoothstep(-0.04, 0.20, facing)
        reflection = (sky_reflection + sun_reflection + pane_highlight) * strength * pixel.color.rgb
        texel.a = 1.0
    }
    color := texel * pixel.color
    color.rgb *= incident_light
    rgb := mix(color.rgb * light + reflection, color.rgb, pixel.material.x)
    if !compact_mode {
        if flags >= 480.0 {
            inlet_depth := texel.a
            texel.a = 1.0
            color.a = pixel.color.a
            rgb = color.rgb * light
            if pixel.material.x >= 0.0 {
                rgb = inlet_surface(pixel, camera, rgb, visibility, gradients.ground_dx, gradients.ground_dy, inlet_depth)
            }
        } else if flags >= 288.0 && flags < 320.0 {
            // Water has its own coverage, independent of any detail data held
            // in the chart alpha. Economy mode keeps just the depth colours.
            texel.a = 1.0
            color.a = pixel.color.a
            rgb = color.rgb * light
            if pixel.material.x >= 0.0 {
                // Two bands of crossing wavelets over a travelling swell.
                // Their speeds are integer harmonics of one bounded phase.
                // Fade the short capillary waves before they alias on a phone.
                p := pixel.world.xz
                t := pixel.material.x
                footprint := max(pixel_span.x, pixel_span.z)
                // The longest waves also become subpixel at altitude. Filter
                // their slope, keeping the low-frequency sky and sun response
                // continuous across neighbouring water meshes. Distant pixels
                // cost just the smooth reflection, without evaluating wave phases.
                sway := vec2{0.0}
                small := vec2{0.0}
                detail := vec2{0.0}
                if footprint < 1.19 {
                    // Different fetch along a curved shore breaks a uniform
                    // train into patches. Bending the wavefront as well as the
                    // fine crests avoids two moving gratings at grazing angles.
                    front := sin(vec2{dot(p, vec2{0.341, 0.634}), dot(p, vec2{0.457, -0.283})} + vec2{-2.0, 3.0} * t)
                    phase := vec2{dot(p, vec2{0.75, 1.93}), dot(p, vec2{2.41, -1.64})}
                    phase += vec2{-6.0, 8.0} * t + 2.84 * front.yx + 1.39 * front
                    sway = sin(phase) * (0.642 + 0.27 * front - 0.12 * front.yx)
                    sway *= 1.0 - smoothstep(0.26, 1.19, footprint)
                    if footprint < 0.26 {
                        phase_short := vec2{9.7 * p.y - 2.84 * p.x, 13.3 * p.y + 4.76 * p.x}
                        small = sin(phase_short + vec2{-14.0, -17.0} * t + 2.33 * sway.yx + 4.87 * front)
                        small *= (0.83 + 0.23 * front.yx) * (1.0 - smoothstep(0.059, 0.26, footprint))
                        if footprint < 0.137 {
                            phase_fine := vec2{28.4 * p.y + 6.47 * p.x, 19.44 * p.y - 8.16 * p.x}
                            detail = sin(phase_fine + vec2{-24.0, -21.0} * t + 3.18 * sway + small + 5.91 * front.yx)
                            detail *= 1.0 - smoothstep(0.027, 0.137, footprint)
                        }
                    }
                }
                slope := sway * 0.063 + small * 0.088 + detail * 0.047
                wn := normalize(vec3{slope.x - slope.y * 0.33, 1.0, slope.y + slope.x * 0.46})
                view_dir := normalize(camera.eye.xyz - pixel.world.xyz)
                reflected := reflect(-view_dir, wn)
                fresnel := clamp(1.0 - dot(view_dir, wn), 0.0, 1.0)
                sky := 0.057 + 0.56 * fresnel * fresnel * fresnel
                lobe := max(0.0, dot(reflected, -camera.sun.xyz))
                sun := 0.28 * pow(lobe, 28.0) + 0.87 * pow(lobe, 167.0)
                glitter := smoothstep(1.61, 2.04, small.x + 0.66 * small.y + 0.52 * detail.y)
                light_wave := 0.06 * small.x + 0.043 * detail.x + 0.035 * sway.y
                // At grazing angles the reflection replaces transmitted
                // light. Adding both at full strength clips the shallow
                // shoreline to cyan even with an overcast sky.
                rgb = mix(rgb * (0.94 + light_wave), camera.ambient.rgb, sky)
                rgb += (camera.light.rgb * sun + (camera.ambient.rgb + camera.light.rgb) * glitter * 0.113) * visibility
            }
            if pixel.wire.z < 0.0 {
                bank := mix(color.rgb * light + reflection, color.rgb, pixel.wire.y)
                rgb = mix(bank, rgb, smoothstep(0.0, 1.0, pixel.wire.x))
            }
        } else if (flags >= 352.0 && flags < 384.0) || (flags >= 416.0 && flags < 448.0) {
            // Shallow scattering, approximated at the light terminator. Red
            // light diffuses farther than blue. Avoid a second ambient term,
            // a screen-space blur across boundaries or any change of coverage.
            v := normalize(camera.eye.xyz - pixel.world.xyz)
            h := normalize(v - camera.sun.xyz + vec3{0.00001})
            grazing := 1.0 - clamp(abs(dot(n, v)), 0.0, 1.0)
            rim := grazing * grazing
            diffuse := exp2(-7.5 * facing * facing) * visibility
            wrap := camera.light.rgb * vec3{0.144, 0.070, 0.042} * diffuse
            base := color.rgb * (0.145 + 0.813 * (light + wrap))
            // Cavity tint attenuates both the rim and the broad lobe.
            // A constant white rim would light a closed crease from inside.
            lobe := pow(max(dot(n, h), 0.0), 18.0) * smoothstep(-0.15, 0.40, facing)
            reflectance := pixel.color.rgb * (0.049 * lobe * camera.light.rgb + 0.076 * rim) * visibility
            if flags >= 416.0 {
                // A translucent cuff and a glossy nail can share one continuous
                // skin. The lower half carries coverage. The upper half carries
                // the narrow dielectric lobe on fully covered texels only.
                polish := max(0.0, (255.0 * texel.a - 128.0) / 127.0)
                texel.a = min(1.0, texel.a * (255.0 / 128.0))
                color.a = pixel.color.a * texel.a
                direct := lobe * lobe * lobe
                window := camera.ambient.rgb * (0.055 + 0.19 * rim)
                reflectance += pixel.color.rgb * visibility * polish * (window + 0.236 * direct * camera.light.rgb)
            }
            rgb = mix(base + reflectance, color.rgb, pixel.material.x)
        } else if flags >= 256.0 && flags < 288.0 {
            // Soft dielectric shell. Keep the texture's coverage, including
            // fully faded edges. A broad highlight follows the viewer and the
            // grazing response separates overlapping curved silhouettes.
            v := normalize(camera.eye.xyz - pixel.world.xyz)
            h := normalize(v - camera.sun.xyz + vec3{0.00001})
            grazing := clamp(1.0 - abs(dot(n, v)), 0.0, 1.0)
            rim := grazing * grazing
            sheen := pow(max(dot(n, h), 0.0), 24.0) * visibility
            soft := mix(color.rgb * (0.135 + 0.825 * light), color.rgb, pixel.material.x)
            rgb = soft + camera.light.rgb * (0.119 * sheen) + (0.118 + 0.30 * color.rgb) * rim
            // Coverage comes solely from the supplied texture and tint. A
            // sheen changes reflected light, never the opacity of the surface.
        } else if flags >= 128.0 {
            incident := normalize(pixel.world.xyz - camera.eye.xyz)
            probe := texel.rgb
            grazing := 1.0 - clamp(abs(dot(incident, n)), 0.0, 1.0)
            fresnel := 0.58 + grazing * grazing * 0.42
            illumination := mix(vec3{1.0}, min(light, vec3{1.0}), 0.25)
            if pixel.rect.w > 0.0 {
                illumination = mix(vec3{0.09}, min(light, vec3{1.0}), 0.91)
                depth := vec3{0.065, 0.113, 0.093} * light
                // A capture already contains the scene's illumination.
                return_light := pixel.rect.y < 0.0 ? probe : probe * illumination
                weight := pixel.rect.y < 0.0 ? 0.323 + 0.589 * grazing * grazing : 0.455 + 0.509 * grazing * grazing
                rgb = pixel.color.rgb * mix(depth, return_light, weight) + (glint * visibility) * camera.light.rgb
            } else {
                rgb = pixel.color.rgb * (probe * fresnel * illumination + 0.035 * light)
            }
        } else if flags >= 64.0 {
            metal := pixel.rect.x
            rough := pixel.rect.y
            // Filter each set of yarns independently at grazing angles. Switch
            // to the mean finish before a thread is less than two pixels wide.
            weave := 0.0
            if pixel.rect.w < 0.0 {
                fade := 1.0 - smoothstep(vec2{0.12}, vec2{0.47}, fiber_span)
                phase := fract(pixel.uv) * 2.0 - 1.0
                strand := (1.0 - 3.0 * phase * phase) * fade
                weave = (strand.x + strand.y) * 0.5 - 0.23 * strand.x * strand.y
                rough = clamp(rough - 0.034 * weave, 0.14, 1.0)
            }
            v := normalize(camera.eye.xyz - pixel.world.xyz)
            l := -camera.sun.xyz
            h := normalize(v + l + vec3{0.00001})
            nv := clamp(dot(n, v), 0.001, 1.0)
            nl := max(dot(n, l), 0.0)
            nh := clamp(dot(n, h), 0.0, 1.0)
            vh := clamp(dot(v, h), 0.0, 1.0)
            studio := pixel.rect.z > 0.5
            // Approximate gamma 2 for the display-space tint supplied by the
            // studio viewport. Tint and vertex occlusion are already combined.
            base := studio ? pixel.color.rgb * pixel.color.rgb : pixel.color.rgb
            base *= 1.0 + 0.038 * weave
            f0 := mix(vec3{0.04}, base, metal)
            fresnel := f0 + (1.0 - f0) * pow(1.0 - vh, 5.0)
            alpha := rough * rough
            a2 := alpha * alpha
            d := nh * nh * (a2 - 1.0) + 1.0
            k := (rough + 1.0) * (rough + 1.0) * 0.125
            gv := nv * (1.0 - k) + k
            gl := nl * (1.0 - k) + k
            spec := a2 * nl / max(12.56637 * d * d * gv * gl, 0.000001)
            r := reflect(-v, n)
            env: vec3
            if studio {
                env = studio_environment(r, alpha)
            } else {
                blur := 0.04 + 0.65 * rough
                env = mix(vec3{0.47, 0.45, 0.43}, vec3{0.87, 0.91, 0.97}, smoothstep(-blur, blur + 0.18, r.y))
                key := smoothstep(0.93 - blur, 0.96 + 0.03 * rough, dot(r, vec3{-0.65, 0.52, 0.55}))
                fill := smoothstep(0.94 - blur, 0.98, dot(r, vec3{0.79, 0.56, -0.25}))
                env += (1.0 - 0.7 * rough) * (key * vec3{0.98, 0.94, 0.88} + fill * vec3{0.60, 0.72, 0.88})
            }
            edge := f0 + (max(vec3{1.0 - rough}, f0) - f0) * pow(1.0 - nv, 5.0)
            reflected := edge * (env * (0.70 + 0.30 * camera.ambient.rgb) + local_metal + pane_highlight)
            direct := camera.light.rgb * fresnel * (spec / (1.0 + (studio ? 0.28 : 1.0) * spec)) * visibility
            diffuse := base * (1.0 - metal) * (1.0 - f0) * light
            if studio {
                // Roll bright reflections into the display range before the
                // 8-bit target clips them. Keep midtones and tint alpha intact.
                radiance := diffuse * light + reflected * (1.0 - 0.56 * alpha) + direct
                peak := max(radiance - 0.6, vec3{0.0})
                rgb = sqrt(max(min(radiance, vec3{0.6}) + 0.4 * peak / (0.4 + peak), vec3{0.0}))
            } else {
                rgb = diffuse + reflected + direct
            }
            rgb = mix(rgb, pixel.color.rgb, pixel.material.x)
        }
        if options.glow {
            rgb = texel.a < 0.99 && mod(floor(pixel.material.y + 0.5), 8.0) < 4.0 ? color.rgb : rgb
            color.a = pixel.color.a
        }
        if !early_mask && options.grid {
            rgb = grid_color(pixel, camera, rgb, n)
        }
        if options.glow && !mask_tested && masked_out(pixel, camera, texel.a, view_distance) {
            discard
        }
    }
    return finish_surface(
        pixel, camera, shadow_map, shadow_sampler, legacy, compact_mode,
        rgb, color, n, texel, reflection, visibility, light, painted_gloss, view_distance
    )
}

// The mobile path skips the discard, full PCF, and material-specific passes.
// Legacy targets select implicit LOD or a bias instead of explicit gradients.
@fragment
fun compact(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{compact: true}
    )
}

@fragment
fun lit(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{}
    )
}

@fragment
fun grid(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{grid: true}
    )
}

@fragment
fun glow(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{glow: true}
    )
}

@fragment
fun glow_grid(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{grid: true, glow: true}
    )
}

@fragment
fun compact_legacy(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{legacy: true, compact: true}
    )
}

@fragment
fun lit_legacy(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{legacy: true}
    )
}

@fragment
fun grid_legacy(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{legacy: true, grid: true}
    )
}

@fragment
fun glow_legacy(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{legacy: true, glow: true}
    )
}

@fragment
fun glow_grid_legacy(
    pixel: Pixel, camera: uniform Camera,
    atlas: texture2D, linear_sampler: sampler,
    shadow_map: texture2D, shadow_sampler: sampler,
    lightmap: texture2D, lightmap_sampler: sampler
) -> vec4 {
    return shade_surface(
        pixel, camera, atlas, linear_sampler, shadow_map, shadow_sampler, lightmap, lightmap_sampler,
        SurfacePass{legacy: true, grid: true, glow: true}
    )
}
