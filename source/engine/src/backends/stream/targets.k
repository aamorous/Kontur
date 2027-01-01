package stream

import "engine:internal/gfx"
import "engine:internal/render"

fun make_target(width, height: int, linear, depth_on: bool) -> (int, bool) or string {
    if pass_budget < 2 {
        return fail "canvas: задайте stream.driver(passes: 2 или больше)"
    }
    color := gfx.texture(gpu, u32(width), u32(height), gfx.Format.RGBA8, {})?
    depth: gfx.Texture = gfx.empty_texture()
    if depth_on {
        switch result_value in gfx.texture(gpu, u32(width), u32(height), gfx.Format.Depth16, {}) {
        case fail:
            e := result_value

            _ = gfx.free_texture(gpu, color)
            return fail e

        case ok:
            value := result_value

            depth = value
        }
    }
    switch result_value_1 in gfx.target(gpu, color, depth) {
    case fail:
        e := result_value_1

        if depth != (gfx.empty_texture()) {
            _ = gfx.free_texture(gpu, depth)
        }
        _ = gfx.free_texture(gpu, color)
        return fail e

    case ok:
        framebuffer := result_value_1

        switch failure in prepare_samplers(false) {
        case fail:

            _ = gfx.free_target(gpu, framebuffer)
            if depth != (gfx.empty_texture()) {
                _ = gfx.free_texture(gpu, depth)
            }
            _ = gfx.free_texture(gpu, color)
            return fail failure

        case ok:
        }

        sampler := shared_samplers[linear ? 1 : 0]
        slot := available.pop() or images.len
        if slot == images.len {
            images.push(empty_image())
        }
        images[slot] = {texture: color, depth: depth, target: framebuffer, sampler: sampler, width: width, height: height, live: true, linear: linear}
        found := false
        for pending in &pending_targets {
            found = found || pending == slot
        }
        if !found {
            pending_targets.push(slot)
        }
        return ok {slot + 1, gfx.caps(gpu).render_target_y_up}
    }
}

fun initialize_targets(draws: &list[render.Draw]) -> void or string {
    for slot in &pending_targets {
        if slot < 0 || slot >= images.len || !images[slot].live || images[slot].target == (gfx.empty_target()) || images[slot].initialized {
            continue
        }
        first_clear := false
        for draw in &draws {
            if draw.texture == slot + 1 {
                if pass := draw.pass {
                    first_clear = pass.load != render.Load.Load
                }
                break
            }
        }
        if first_clear {
            continue
        }
        item := images[slot]
        gfx.begin_pass(gpu, {target: item.target, width: u32(item.width), height: u32(item.height), color_load: gfx.Load.Clear, color_store: gfx.Store.Store, depth_load: gfx.Load.DontCare, depth_store: gfx.Store.Discard})?
        gfx.end_pass(gpu)?
    }
    return ok
}
