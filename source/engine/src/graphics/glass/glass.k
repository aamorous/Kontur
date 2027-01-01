// GPU-only backdrop filter. The full-resolution scene is composited unchanged.
// A small image pyramid is generated once per visible frame, independently of
// the number, shape or motion of foreground surfaces. No pixel readback.
package glass

import "std:math"
import "canvas"
import "engine:internal/render"
import "shape"
import "system"
import "viewport"

pub struct Layer {
    full, small, medium, soft: render.Target
    logical: vec2
    capturing, available: bool
}

@drop
file fun dispose(layer: *Layer) {
    close(*layer)
}

pub fun close(layer: *Layer) {
    for target in &{
        layer.full, layer.small, layer.medium, layer.soft
    } {
        if target.texture != (render.Texture{}) {
            _ = canvas.free(target)
        }
    }
    layer.full = {}
    layer.small = {}
    layer.medium = {}
    layer.soft = {}
    layer.capturing = false
    layer.available = false
}

// After prepare, a static background may be reused until it changes.
// Resizing or losing the GPU surface requires a fresh capture.
pub fun captured(layer: &Layer) -> bool {
    return layer.available && !layer.capturing && system.texture_alive(layer.medium.texture)
}

// Call from update on frames that show a drawer or floating overlay. A direct
// model renderer needs a depth target for the world pass. No allocation when
// the viewport and quality are unchanged.
pub fun prepare(layer: *Layer, depth: bool = false, scale: f32 = 1) -> void or string {
    s := system.screen()
    if !(scale >= 0.25 && scale <= 1 && s.width > 0 && s.height > 0 &&
        s.pixels_w > 0 && s.pixels_h > 0) || layer.capturing {
        return fail "glass.prepare: недопустимый размер, масштаб или незакрытый проход"
    }
    w := math.max(1, int(math.round(f32(s.pixels_w) * scale)))
    h := math.max(1, int(math.round(f32(s.pixels_h) * scale)))
    logical := vec2{s.width, s.height}
    if w == layer.full.width && h == layer.full.height && depth == layer.full.depth &&
    logical == layer.logical && system.texture_alive(layer.full.texture) {
        return ok
    }
    fresh := Layer{logical: logical}
    fresh.full = canvas.create(w, h, true, depth)?
    // The filter footprint is measured in logical units, independent of DPI.
    nx := math.max(1, math.min(w, int(math.ceil(s.width / 2))))
    ny := math.max(1, math.min(h, int(math.ceil(s.height / 2))))
    fresh.small = canvas.create(nx, ny, true)?
    fresh.medium = canvas.create(math.max((nx + 1) / 2, 1), math.max((ny + 1) / 2, 1), true)?
    fresh.soft = canvas.create(math.max((nx + 3) / 4, 1), math.max((ny + 3) / 4, 1), true)?
    layer = fresh
    return ok
}

// Pass world:false after the application has already resolved its 3D scene
// to a separate texture, for example to frame it in a small part of the UI.
pub fun begin(layer: *Layer, c: *shape.Canvas, clear: &vec4 = {0.03, 0.04, 0.06, 1}, world: bool = true) -> void or string {
    if layer.capturing || !system.texture_alive(layer.full.texture) || shape.target_depth(c) != 0 {
        return fail "glass.begin: вызовите prepare и начните кадр с захвата фона"
    }
    shape.begin_target(*c, layer.full, render.Load.Clear, {clear.r, clear.g, clear.b, 1}, world: world, view: layer.logical)?
    layer.capturing = true
    layer.available = false
    return ok
}

// Weights are accumulated as running averages into an opaque target, not a
// sum of quantized RGBA8 values. Each tap also receives bilinear filtering.
fun reduce(c: *shape.Canvas, source, destination: &render.Target, radius: f32) -> void or string {
    canvas.begin(*c, destination, true, {0, 0, 0, 1})?
    area := viewport.Rect{0, 0, f32(destination.width), f32(destination.height)}
    du := radius / area.w
    dv := radius / area.h
    for i, p in &{
        vec2{-1, -1}, vec2{1, -1}, vec2{-1, 1}, vec2{1, 1}, vec2{0, 0}
    } {
        alpha := i == 4 ? f32(0.33) : 1 / f32(i + 1)
        canvas.draw(*c, source, area, {1, 1, 1, alpha}, {p.x * du, p.y * dv, 1, 1})
    }
    return canvas.end(*c)
}

pub fun end(layer: *Layer, c: *shape.Canvas) -> void or string {
    if !layer.capturing || shape.target_depth(c) != 1 {
        return fail "glass.end: сначала закройте вложенные поверхности"
    }
    shape.end_target(*c)?
    layer.capturing = false
    shape.save(*c)
    defer {
        _ = shape.restore(*c)
    }
    shape.screen_space(*c)
    reduce(*c, layer.full, layer.small, 0.31)?
    reduce(*c, layer.small, layer.medium, 0.65)?
    reduce(*c, layer.medium, layer.soft, 0.80)?
    // One final reconstruction step removes stair-stepping on bright details.
    reduce(*c, layer.soft, layer.medium, 1.42)?
    canvas.draw(*c, layer.full, {0, 0, layer.logical.x, layer.logical.y})
    layer.available = true
    return ok
}

// Paint before panel labels, icons and controls. Tint alpha is independent
// of panel opacity, so opaque lettering can sit on quiet translucent glass.
pub fun panel(layer: &Layer, c: *shape.Canvas, area: &viewport.Rect,
    tint: &vec4 = {0.025, 0.047, 0.080, 0.65}, radius: f32 = 4, opacity: f32 = 1) {
    if !(opacity > 0 && area.w > 0 && area.h > 0) {
        return
    }
    amount := math.min(opacity, f32(1))
    if layer.available && !layer.capturing {
        shape.backdrop(*c, layer.medium, layer.logical, area, radius, amount)
    }
    shape.rounded_rect(*c, area, radius, {tint.r, tint.g, tint.b, tint.a * amount})
}
