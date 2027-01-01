package stream

import "engine:internal/render"
import "engine:internal/gfx"
import "viewport"

struct PassState {
    view: viewport.View
    camera: gfx.Range
    target: int
    open, screen_started, composited: bool
    count: u32
}

fun begin_color_pass(state: *PassState, spec: &render.Pass?, id: int, main_view: &viewport.View, main_camera: &gfx.Range, clear: &vec4) -> void or string {
    if state.count >= pass_budget {
        return fail "gfx: превышен stream.driver passes budget"
    }
    if state.open {
        gfx.end_pass(gpu)?
        state.open = false
    }
    state.count += 1
    pass := gfx.empty_pass()
    pass.width = u32(main_view.pixels_w)
    pass.height = u32(main_view.pixels_h)
    pass.color_load = gfx.Load.Clear
    pass.color_store = gfx.Store.Store
    pass.depth_load = gfx.Load.DontCare
    pass.depth_store = gfx.Store.Discard
    pass.color = clear
    pass.depth = 1
    state.view = main_view
    state.camera = main_camera
    state.target = id
    wants_world := false
    if value := spec {
        pass.color_load = gfx.Load(int(value.load))
        pass.color_store = gfx.Store(int(value.store))
        pass.color = value.color
        wants_world = value.world
        if id > 0 {
            if id > images.len || !images[id - 1].live || images[id - 1].target == (gfx.empty_target()) {
                return fail "gfx: неверный framebuffer canvas"
            }
            image := images[id - 1]
            pass.target = image.target
            pass.width = u32(image.width)
            pass.height = u32(image.height)
            logical := value.view == vec2{} ? vec2{f32(image.width), f32(image.height)} : value.view
            state.view = {width: logical.x, height: logical.y, pixels_w: image.width, pixels_h: image.height, scale: f32(image.width) / logical.x}
            state.camera = gfx.uniform(gpu, Camera{view: {logical.x, logical.y, 0, 0}})?
        }
    }
    if id == 0 {
        if !state.screen_started && pass.color_load == gfx.Load.Load {
            pass.color_load = gfx.Load.Clear
            pass.color = clear
        }
        state.screen_started = true
        wants_world = true
    }
    if wants_world && !state.composited {
        if extension := extra {
            if needs_depth := extension.depth {
                if needs_depth() {
                    if id > 0 && images[id - 1].depth == (gfx.empty_texture()) {
                        return fail "canvas: direct 3D требует depth target"
                    }
                    pass.depth_load = gfx.Load.Clear
                }
            }
        }
    }
    gfx.begin_pass(gpu, pass)?
    state.open = true
    if wants_world && !state.composited {
        if extension := extra {
            extension.composite(gpu, state.view)?
        }
        state.composited = true
    }
    return ok
}
