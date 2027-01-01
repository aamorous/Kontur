package model

import "std:math"
import "engine:internal/gfx"

pub fun shadows(r: *Renderer, on: bool) {
    r.shadows_on = on
}

pub fun glow(r: *Renderer, on: bool) {
    r.glow_on = on
}

pub fun shade(r: *Renderer, color: &vec3 = {0.45, 0.45, 0.25}, brightest: f32 = 1.1) {
    r.shade = {color.x, color.y, color.z, brightest}
}

fun sun_view(c: &Camera, direction: &vec3, width, height: f32, size: u32, min_radius: f32 = 0) -> Matrix, f32, f32 {
    aspect := math.max(width, f32(1)) / math.max(height, f32(1))
    radius := c.fov == 0 ? c.size * math.max(aspect, 1 / aspect) * 0.9 : math.length(c.target - c.eye) * math.tan(radians(c.fov) / 2) * 3
    radius = math.max(radius, f32(0.001))
    if c.fov > 0 {
        radius = math.max(radius, min_radius)
    }
    f := normalized(direction)
    s := normalized(cross(f, math.abs(f.y) > 0.999 ? vec3{0, 0, -1} : vec3{0, 1, 0}))
    u := cross(s, f)
    texel := 2 * radius / f32(size)
    cs, cu := dot(s, c.target), dot(u, c.target)
    center := c.target - s * (cs - math.floor(cs / texel) * texel) - u * (cu - math.floor(cu / texel) * texel)
    // CAD scenes use millimetres while games often use metres. A fixed
    // 1..240 depth interval clipped otherwise visible large/small casters.
    depth := radius * 4
    near := radius * 0.001
    camera: Camera = {eye: center - f * (depth + near), target: center, size: radius * 2, near: near, far: depth * 2 + near}
    return view_projection(camera, 1, 1), radius, texel
}

// Sweep an oriented caster box along the incoming direction of sunlight.
// Retain a common interval of travel for all six planes, including the
// shadow filter footprint. Passing each plane at a different time need
// not put the shadow inside the view. Bounds refer to the entire box,
// so the result remains conservative under rotation and mirrored scale.
fun shadow_reaches(m: &Matrix, travel, centre, half: vec3, i: &Instance, padding: f32) -> bool {
    planes := vec4[6]{m.w + m.x, m.w - m.x, m.w + m.y, m.w - m.y, m.z, m.w - m.z}
    enter, leave := f32(0), f32(3.4e38)
    for p in &planes {
        offset := dot(p.xyz, centre) + p.w
        rate := dot(p.xyz, travel)
        if offset >= 0 && rate >= 0 {
            continue
        }
        n := i.m0.xyz * p.x + i.m1.xyz * p.y + i.m2.xyz * p.z
        radius := dot(vec3{math.abs(n.x), math.abs(n.y), math.abs(n.z)}, half)
        // Keep grazing rays and the rounding allowance of the old test.
        edge := offset + radius + math.max(f32(0.0001), padding * math.length(p.xyz))
        if rate < 0 {
            leave = math.min(leave, -edge / rate)
        } else if edge < 0 {
            if rate == 0 {
                return false
            }
            enter = math.max(enter, -edge / rate)
        }
        if enter > leave {
            return false
        }
    }
    return true
}

fun release_shadow(r: *Renderer) {
    if r.shadow_target != (gfx.empty_target()) {
        _ = gfx.free_target(r.gpu, r.shadow_target)
    }
    if r.shadow_color != (gfx.empty_texture()) {
        _ = gfx.free_texture(r.gpu, r.shadow_color)
    }
    if r.shadow_depth != (gfx.empty_texture()) {
        _ = gfx.free_texture(r.gpu, r.shadow_depth)
    }
    if r.shadow_sampler != (gfx.empty_sampler()) {
        _ = gfx.free_sampler(r.gpu, r.shadow_sampler)
    }
    r.shadow_target = gfx.empty_target()
    r.shadow_color = gfx.empty_texture()
    r.shadow_depth = gfx.empty_texture()
    r.shadow_sampler = gfx.empty_sampler()
    r.shadow_width = 0
}

fun prepare_shadow(r: *Renderer) -> void or string {
    size := r.shadow_size > 0 ? r.shadow_size : u32(1024)
    if size < 64 || size > 4096 {
        return fail "model.shadows: shadow_size от 64 до 4096"
    }
    if r.shadow_width == size {
        return ok
    }
    color := gfx.texture(r.gpu, size, size, gfx.Format.RGBA8, {})?
    switch result_value in gfx.texture(r.gpu, size, size, gfx.Format.Depth16, {}) {
    case fail:
        de := result_value

        _ = gfx.free_texture(r.gpu, color)
        return fail de

    case ok:
        depth := result_value

        switch result_value_1 in gfx.target(r.gpu, color, depth) {
        case fail:
            te := result_value_1

            _ = gfx.free_texture(r.gpu, depth)
            _ = gfx.free_texture(r.gpu, color)
            return fail te

        case ok:
            target := result_value_1

            switch result_value_2 in gfx.sampler(r.gpu, linear: false) {
            case fail:
                se := result_value_2

                _ = gfx.free_target(r.gpu, target)
                _ = gfx.free_texture(r.gpu, depth)
                _ = gfx.free_texture(r.gpu, color)
                return fail se

            case ok:
                sampler := result_value_2

                release_shadow(*r)
                r.shadow_color = color
                r.shadow_depth = depth
                r.shadow_target = target
                r.shadow_sampler = sampler
                r.shadow_width = size
                return ok
            }
        }
    }

    return ok
}

fun record_shadow(r: *Renderer) -> void or string {
    size := r.shadow_width
    m := r.shadow_matrix
    // Visibility of short-lived cutout tiles follows the viewer, not the sun.
    e := r.camera.eye
    uniform := gfx.uniform(r.gpu, CameraBlock{v0: m.x, v1: m.y, v2: m.z, v3: m.w, eye: {e.x, e.y, e.z, 1}})?
    gfx.begin_pass(r.gpu, {target: r.shadow_target, width: size, height: size, color_load: gfx.Load.Clear, color_store: gfx.Store.Store, color: {1, 1, 1, 1}, depth_load: gfx.Load.Clear, depth_store: gfx.Store.Discard, depth: 1})?
    index := 0
    for index < r.order.len {
        q := &r.queue[r.order[index]]
        if !q.caster {
            index += 1
            continue
        }
        run := 1
        for index + run < r.order.len {
            next := &r.queue[r.order[index + run]]
            if !next.caster || next.two_sided != q.two_sided || next.shadow_mesh != q.shadow_mesh || next.texture != q.texture {
                break
            }
            run += 1
        }
        item := r.meshes[q.shadow_mesh]
        advance := run
        if run == 1 && item.range {
            advance = contiguous(r, *item, index, q, true)
        }
        // Match the visible shader's material mask; texture alpha is an
        // emissive/cutout mask only while glow is enabled.
        cutout := r.glow_on
        command := gfx.empty_draw()
        command.pipeline = q.two_sided ? r.both_shadow[cutout ? 1 : 0] : r.shadow_pipeline[cutout ? 1 : 0]
        command.vertices = item.vertices
        command.indices = item.indices
        command.vertex_offset = item.vertex_offset
        command.index_offset = item.index_offset
        command.instance_offset = r.instance_offset + u32(index * size_of(Instance))
        command.instance_count = u32(run)
        command.count = item.count
        command.vertex_count = item.vertex_count
        command.index_size = item.index_size
        command.scissor = {0, 0, i32(size), i32(size)}
        command.reorderable = true
        command.independent_ids = true
        command.sort_key = u64(item.key)
        command.uniforms[0] = uniform
        command.textures[1] = q.texture != (gfx.empty_texture()) ? q.texture : r.white
        command.samplers[2] = gfx.texture_mipmapped(q.texture) ? r.mip_sampler : r.sampler
        gfx.draw(r.gpu, command)?
        r.stats.shadow_draws += 1
        r.stats.shadow_triangles += int(item.count) / 3 * run
        index += advance
    }
    gfx.end_pass(r.gpu)?
    return ok
}
