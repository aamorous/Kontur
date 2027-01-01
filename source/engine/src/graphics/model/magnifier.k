// A bounded second view of the current queue, with its own colour/depth target.
// No readback, full-view copy, mesh upload, or work while the request is inactive.
package model

import "std:math"
import "engine:internal/gfx"
import "viewport"

struct MagnifierState {
    active, ready: bool
    screen: vec2
    box: viewport.Rect
    zoom: f32
    width, height: u32
    color, depth: gfx.Texture
    target: gfx.Target
}

fun empty_magnifier() -> MagnifierState {
    return {
        color: gfx.empty_texture(), depth: gfx.empty_texture(), target: gfx.empty_target()
    }
}

pub struct MagnifierPlan {
    pub active: bool
    pub width, height: u32
    pub crop, destination: vec4
    pub sky: vec2
}

// Logical viewport coordinates. Capping the physical target does not change
// the projected crop: the destination still displays exactly zoom magnification.
pub fun magnifier_plan(view: &viewport.View, screen: &vec2, box: &viewport.Rect, zoom: f32 = 2.5) -> MagnifierPlan {
    if !(view.width >= 1 && view.width < 1e9 && view.height >= 1 && view.height < 1e9 && view.pixels_w > 0 && view.pixels_h > 0 &&
        box.w >= 1 && box.w < 1e6 && box.h >= 1 && box.h < 1e6 && math.abs(box.x) < 1e9 && math.abs(box.y) < 1e9 &&
        screen.x >= 0 && screen.x <= view.width && screen.y >= 0 && screen.y <= view.height && zoom >= 1 && zoom <= 16) {return {}}
    visible := viewport.intersect(box, {0, 0, view.width, view.height})
    if visible.w <= 0 || visible.h <= 0 {
        return {}
    }
    px, py := box.w * f32(view.pixels_w) / view.width, box.h * f32(view.pixels_h) / view.height
    scale := math.min(f32(1), f32(256) / math.max(px, py))
    return {
        active: true,
        width: u32(math.clamp(math.ceil(px * scale), f32(1), f32(256))),
        height: u32(math.clamp(math.ceil(py * scale), f32(1), f32(256))),
        crop: {screen.x / view.width * 2 - 1, 1 - screen.y / view.height * 2, zoom * view.width / box.w, zoom * view.height / box.h},
        destination: {box.x / view.width, box.y / view.height, box.w / view.width, box.h / view.height},
        sky: {screen.y / view.height, box.h / (zoom * view.height)}
    }
}

pub fun magnifier_projection(matrix: &Matrix, crop: &vec4) -> Matrix {
    return {
        x: (matrix.x - matrix.w * crop.x) * crop.z, y: (matrix.y - matrix.w * crop.y) * crop.w, z: matrix.z, w: matrix.w
    }
}

// Call once per frame before prepare. Empty/default box disables the loupe.
pub fun magnifier(r: *Renderer, screen: &vec2 = {}, box: &viewport.Rect = {}, zoom: f32 = 2.5) {
    r.lens.active = !r.resources_closed && box.w > 0 && box.h > 0
    r.lens.ready = false
    r.lens.screen = screen
    r.lens.box = box
    r.lens.zoom = zoom
}

fun release_magnifier(r: *Renderer) {
    if r.lens.target != gfx.empty_target() {
        _ = gfx.free_target(r.gpu, r.lens.target)
    }
    if r.lens.depth != gfx.empty_texture() {
        _ = gfx.free_texture(r.gpu, r.lens.depth)
    }
    if r.lens.color != gfx.empty_texture() {
        _ = gfx.free_texture(r.gpu, r.lens.color)
    }
    r.lens = empty_magnifier()
}

fun prepare_magnifier(r: *Renderer, view: &viewport.View) -> void or string {
    r.lens.ready = false
    if !r.lens.active {
        return ok
    }
    plan := magnifier_plan(view, r.lens.screen, r.lens.box, r.lens.zoom)
    if !plan.active {
        return ok
    }
    if r.lens.target != gfx.empty_target() && r.lens.width == plan.width && r.lens.height == plan.height {
        r.lens.ready = true
        return ok
    }
    color := gfx.texture(r.gpu, plan.width, plan.height, gfx.Format.RGBA8, {})?
    switch result_value in gfx.texture(r.gpu, plan.width, plan.height, gfx.Format.Depth16, {}) {
    case fail:
        why := result_value
        _ = gfx.free_texture(r.gpu, color)
        return fail why
    case ok:
        depth := result_value
        switch result_value_1 in gfx.target(r.gpu, color, depth) {
        case fail:
            why := result_value_1
            _ = gfx.free_texture(r.gpu, depth)
            _ = gfx.free_texture(r.gpu, color)
            return fail why
        case ok:
            target := result_value_1
            // Replacement is complete before retiring the old target.
            old := r.lens
            _ = gfx.free_target(r.gpu, old.target)
            _ = gfx.free_texture(r.gpu, old.depth)
            _ = gfx.free_texture(r.gpu, old.color)
            r.lens.color = color
            r.lens.depth = depth
            r.lens.target = target
            r.lens.width = plan.width
            r.lens.height = plan.height
            r.lens.ready = true
        }
    }
    return ok
}

fun record_magnifier(r: *Renderer, view: &viewport.View) -> void or string {
    if !r.lens.active || !r.lens.ready {
        return ok
    }
    plan := magnifier_plan(view, r.lens.screen, r.lens.box, r.lens.zoom)
    if !plan.active {
        return ok
    }
    matrix, width, height := r.matrix, r.width, r.height
    defer {
        r.matrix = matrix
        r.width = width
        r.height = height
    }
    r.matrix = magnifier_projection(matrix, plan.crop)
    r.width = r.lens.width
    r.height = r.lens.height
    gfx.begin_pass(r.gpu, {target: r.lens.target, width: r.width, height: r.height, color_load: gfx.Load.Clear, color_store: gfx.Store.Store,
        depth_load: gfx.Load.Clear, depth_store: gfx.Store.Discard, depth: 1})?
    switch why in record_meshes(*r, lens: true) {
    case fail:
        _ = gfx.end_pass(r.gpu)
        return fail why
    case ok:
        return gfx.end_pass(r.gpu)
    }
}

fun composite_magnifier(r: *Renderer, view: &viewport.View) -> void or string {
    if !r.lens.active || !r.lens.ready {
        return ok
    }
    plan := magnifier_plan(view, r.lens.screen, r.lens.box, r.lens.zoom)
    if !plan.active {
        return ok
    }
    box := viewport.scissor(view, r.lens.box)
    if box[2] <= 0 || box[3] <= 0 {
        return ok
    }
    background := gfx.uniform(r.gpu, backdrop(r, plan.destination, plan.crop, plan.sky))?
    command := gfx.empty_draw()
    command.pipeline = r.composite
    command.vertices = r.quad
    command.vertex_count = 3
    command.count = 3
    command.scissor = {i32(box[0]), i32(view.pixels_h - box[1] - box[3]), i32(box[2]), i32(box[3])}
    command.uniforms[0] = background
    command.textures[1] = r.lens.color
    command.samplers[2] = r.sampler
    bind_sky(r, *command)
    gfx.draw(r.gpu, command)?
    return ok
}
