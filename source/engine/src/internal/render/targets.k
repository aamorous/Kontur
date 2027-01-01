package render

import "viewport"
import "std:math"

pub enum Load {
    Load
    Clear
    DontCare
}

pub enum Store {
    Store
    Discard
}

pub struct Target {
    pub texture: Texture
    pub width, height: int
    pub flip_y, depth: bool
}

pub struct Pass {
    pub target: Texture
    pub width, height: int
    pub view: vec2
    pub color: vec4
    pub load: Load
    pub store: Store
    pub depth, world, skip_world: bool
}

pub fun target(r: *Renderer, width, height: int, linear: bool = true, depth: bool = false) -> Target or string {
    if !r.ready {
        return fail "рендерер закрыт"
    }
    if width < 1 || height < 1 || width > 16384 || height > 16384 {
        return fail "render.target: размер 1..16384"
    }
    make := r.driver.target or return fail "render.target: backend не поддерживает canvas"
    switch result_values in make(width, height, linear, depth) {
    case fail:
        e := result_values

        return fail e

    case ok:
        id, flip := result_values

        at := r.available.pop() or r.slots.len
        if at == r.slots.len {
            r.slots.push({generation: 1})
        }
        r.slots[at].id = id
        r.slots[at].alive = true
        r.slots[at].target = true
        r.slots[at].width = width
        r.slots[at].height = height
        r.slots[at].depth = depth
        return ok {texture: {at, r.slots[at].generation, r.owner}, width: width, height: height, flip_y: flip, depth: depth}
    }
}

fun target_view(p: &Pass) -> viewport.View {
    logical := p.view == vec2{} ? vec2{f32(p.width), f32(p.height)} : p.view
    return {width: logical.x, height: logical.y, pixels_w: p.width, pixels_h: p.height, scale: f32(p.width) / logical.x}
}

fun target_scissor(view: &viewport.View, rect: &viewport.Rect) -> int[4] {
    sx := f32(view.pixels_w) / view.width
    sy := f32(view.pixels_h) / view.height
    x := math.clamp(int(math.floor(rect.x * sx)), 0, view.pixels_w)
    y := math.clamp(int(math.floor(rect.y * sy)), 0, view.pixels_h)
    right := math.clamp(int(math.ceil((rect.x + rect.w) * sx)), x, view.pixels_w)
    bottom := math.clamp(int(math.ceil((rect.y + rect.h) * sy)), y, view.pixels_h)
    return {
        x, y, right - x, bottom - y
    }
}
