package model

import "engine:internal/gfx"
import "std:math"

fun sky_frame(r: &Renderer, crop: &vec4 = {0, 0, 1, 1}) -> Sky {
    return projected_sky(r, r.matrix, crop)
}

fun has_plate(r: &Renderer) -> bool {
    return !r.atmosphere.enabled && r.backplate.opacity > 0 && r.backplate.texture != gfx.empty_texture()
}

// Inward half planes, normalised to one at the centre. A projected patch
// occupies the otherwise unused weather uniforms. Reject flat or folded
// projections as the camera crosses the object's ground plane.
fun contact_edges(patch: &ContactShadow) -> vec4[4]? {
    q := &patch.corners
    mid := (q[0] + q[1] + q[2] + q[3]) * 0.25
    edges: vec4[4]
    for i in 0..4 {
        a, d := q[i], q[(i + 1) % 4] - q[i]
        k := d.x * (mid.y - a.y) - d.y * (mid.x - a.x)
        if !(math.abs(k) > 1e-9) {
            return none
        }
        normal := vec2{-d.y, d.x} / k
        row := vec4{normal.x, normal.y, -(normal.x * a.x + normal.y * a.y), 0}
        for j in 2..4 {
            v := q[(i + j) % 4]
            if !(row.x * v.x + row.y * v.y + row.z > 0) {
                return none
            }
        }
        edges[i] = row
    }
    return edges
}

// Solve X.ray = u, Y.ray = v and W.ray = 1 for all rays of a
// perspective view. A mirror's centre ray is generally oblique to
// the glass. Using its normal for the sky would tilt the horizon.
fun projected_sky(r: &Renderer, m: &Matrix, crop: &vec4 = {0, 0, 1, 1}) -> Sky {
    frame: Sky = {top: r.sky_top, bottom: r.sky_bottom, grade: grade_uniform(r)}
    if !r.atmosphere.enabled {
        patch := &r.backplate.contact
        if has_plate(r) {
            // Negative w selects a plate. At w = 0 only the optional
            // contact shadow is applied to the background colour.
            frame.ray_forward.w = -grade_component(r.backplate.opacity)
            frame.ray_right = r.backplate.uv
        } else if patch.opacity <= 0 {
            return frame
        }
        // The lens already supplies the Y range through gradient_y.
        frame.ray_forward.x = 0.5 + crop.x * 0.5
        frame.ray_forward.y = 1 / math.max(crop.z, f32(0.00001))
        if patch.opacity > 0 {
            if edges := contact_edges(patch) {
                frame.ray_forward.z = grade_component(patch.opacity)
                frame.ray_up = edges[0]
                frame.source = edges[1]
                frame.weather = edges[2]
                frame.sky_effects = edges[3]
                frame.ray_up.w = math.clamp(patch.softness, f32(0.001), f32(1))
                frame.source.w = patch.round ? f32(1) : f32(0)
            }
        }
        return frame
    }
    if r.camera.fov <= 0 {
        return frame
    }
    xy := cross(m.x.xyz, m.y.xyz)
    denom := dot(xy, m.w.xyz)
    if !(math.abs(denom) > 1e-16) {
        return frame
    }
    right := cross(m.y.xyz, m.w.xyz) / denom
    up := cross(m.w.xyz, m.x.xyz) / denom
    forward := xy / denom + right * crop.x + up * crop.y
    frame.ray_right = {right.x / crop.z, right.y / crop.z, right.z / crop.z, r.atmosphere.parallax.x}
    frame.ray_up = {up.x / crop.w, up.y / crop.w, up.z / crop.w, r.atmosphere.parallax.y}
    frame.ray_forward = {forward.x, forward.y, forward.z, 1 + grade_component(r.atmosphere.flash)}
    sun := r.atmosphere.sun
    frame.source = {sun.x, sun.y, sun.z, grade_component(r.atmosphere.daylight)}
    frame.sky_effects = {grade_component(r.atmosphere.lunar_light), grade_component(r.atmosphere.horizon_haze), grade_component(r.atmosphere.skyline.x), r.atmosphere.skyline.y}
    if r.atmosphere.fog_skirt && frame.sky_effects.z > 0 {
        frame.skirt = r.fog_color
        frame.skirt.w = grade_component(frame.skirt.w)
    } else if frame.sky_effects.z == 0 && r.atmosphere.sky_fog > 0 {
        // A sky without a measured skyline has a free height channel.
        frame.sky_effects.w = grade_component(r.atmosphere.sky_fog)
        frame.skirt = r.fog_color
        frame.skirt.w = grade_component(frame.skirt.w)
    }
    frame.terrain = r.atmosphere.terrain
    frame.weather = {grade_component(r.atmosphere.overcast), grade_component(r.atmosphere.twilight), math.cos(r.atmosphere.drift), math.sin(r.atmosphere.drift)}
    return frame
}

fun backdrop(r: &Renderer, destination, crop: &vec4, lens_sky: &vec2) -> Background {
    sky := sky_frame(r, crop)
    // The composite pass doesn't do surface lighting, so zw are available.
    // Sky colours use RGB only. The composite gets lens strength and the
    // inverse aspect in the two unused channels, preserving the buffer ABI.
    sky.top.w = lens_sky.y > 0 ? f32(0) : grade_component(r.lens_bloom)
    sky.bottom.w = f32(r.height) / math.max(f32(1), f32(r.width))
    sky.grade.z = lens_sky.y > 0 ? f32(0) : grade_component(r.camera_lens.x)
    sky.grade.w = lens_sky.y > 0 ? f32(0) : grade_component(r.camera_lens.y)
    // Only the magnifier needs a custom sky range. In a normal full-frame
    // pass the same two fields carry the source height and snap strength.
    range := lens_sky.y > 0 ? lens_sky : vec2{f32(r.height), grade_component(r.pixel_snap)}
    ink := vec4{math.clamp(r.ink.x, f32(0), f32(3)), grade_component(r.ink.y), 0, 0}
    if lens_sky.y > 0 {
        ink = {}
    }
    // Positive w selects the magnifier. A negative w supplies the optional edge filter.
    return {top: sky.top, bottom: sky.bottom, params: {gfx.caps(r.gpu).render_target_y_up ? f32(1) : f32(0), range.x, range.y, lens_sky.y > 0 ? f32(1) : -grade_component(r.edge_smoothing)},
        destination: destination, grade: sky.grade, ray_right: sky.ray_right, ray_up: sky.ray_up, ray_forward: sky.ray_forward, source: sky.source, weather: sky.weather, ink: ink, sky_effects: sky.sky_effects, skirt: sky.skirt, terrain: sky.terrain}
}

fun bind_sky(r: &Renderer, command: *gfx.Draw) {
    command.textures[3] = r.atmosphere.enabled ? r.atmosphere.clouds : has_plate(r) ? r.backplate.texture : r.white
    // Longitude jumps from one to zero at the panorama seam. An implicit
    // mip selection there would sample the average of the entire sky.
    command.samplers[4] = r.sampler
}
