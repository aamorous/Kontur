package glass

import "canvas"
import "engine:internal/render"
import "shape"
import "viewport"

// Downsample an opaque local capture by two in each dimension. Four
// bilinear taps per axis implement the eight weights 1 7 21 35 35 21 7 1.
// The output can be reused under several independently animated controls.
pub fun soften_half(c: *shape.Canvas, source, destination: &render.Target) -> void or string {
    if source.texture == destination.texture || source.texture == (render.Texture{}) ||
    source.width != 2 * destination.width || source.height != 2 * destination.height {
        return fail "glass.soften_half: нужны две разные поверхности с отношением размеров 2:1"
    }
    canvas.begin(*c, destination, true, {0, 0, 0, 1})?
    area := viewport.Rect{0, 0, f32(destination.width), f32(destination.height)}
    taps: f32[4] = {-2.625, 2.625, -0.875, 0.875}
    total := f32(0)
    for y, dy in &taps {
        for x, dx in &taps {
            weight := (x < 2 ? f32(1) : 7) * (y < 2 ? f32(1) : 7)
            total += weight
            uv := viewport.Rect{dx / f32(source.width), dy / f32(source.height), 1, 1}
            canvas.draw(*c, source, area, {1, 1, 1, weight / total}, uv, render.Filter.Linear)
        }
    }
    return canvas.end(*c)
}
