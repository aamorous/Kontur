// Canvas modulation and point lights in one render pass, as in the Odin engine.
// Glow upload happens in open, never during draw. UI is painted after draw.
package light

import "std:math"
import "engine:internal/render"
import "shape"
import "system"
import "camera"

pub struct Point {
    pub position: vec2
    pub radius: f32
    pub color: vec4
}

pub struct Context {
    points: list[Point]
    tint: vec4
    glow: render.Texture
    limit: int
    enabled, owned: bool
}

@drop
file fun release(context: *Context) {
    close(*context)
}

file fun finite(value: f32) -> bool {
    return value >= -1e20 && value <= 1e20
}

// Reusable for offline packing/tests; the returned bytes belong to the caller.
pub fun glow_pixels(size: int = 256) -> list[u8] or string {
    if size < 2 || size > 1024 {
        return fail "light.glow_pixels: размер от 2 до 1024"
    }
    pixels: list[u8]
    pixels.reserve(size * size * 4)
    center := f32(size) / 2
    for y in 0..size {
        for x in 0..size {
            dx := f32(x) + 0.5 - center
            dy := f32(y) + 0.5 - center
            distance := math.sqrt(dx * dx + dy * dy) / center
            a := math.clamp(1 - distance, f32(0), f32(1))
            k := a * a * (3 - 2 * a)
            value := u8(k * 255 + 0.5)
            for channel in 0..4 {
                pixels.push(value)
            }
        }
    }
    return ok pixels
}

pub fun open(capacity: int = 256, glow: &render.Texture = {}) -> Context or string {
    if capacity < 1 || capacity > 4096 {
        return fail "light.open: вместимость от 1 до 4096"
    }
    context: Context = {limit: capacity, tint: {1, 1, 1, 1}, glow: glow}
    context.points.reserve(capacity)
    if glow.index == 0 {
        pixels := glow_pixels()?
        context.glow = system.texture(256, 256, &pixels, linear: true)?
        context.owned = true
    }
    return ok context
}

pub fun close(context: *Context) {
    if context.owned {
        // System already releases all its textures on teardown; a later owner
        // drop safely observes no running system instead of a dangling device.
        _ = system.texture_free(context.glow)
    }
    context.points = {}
    context.glow = {}
    context.owned = false
    context.enabled = false
    context.limit = 0
}

pub fun ambient(context: *Context, color: &vec4) {
    if context.limit == 0 || !finite(color.x) || !finite(color.y) || !finite(color.z) {
        return
    }
    context.tint = {math.clamp(color.x, f32(0), f32(1)), math.clamp(color.y, f32(0), f32(1)), math.clamp(color.z, f32(0), f32(1)), 1}
    context.enabled = true
}

pub fun off(context: *Context) {
    context.enabled = false
    context.points.clear()
}

pub fun count(context: &Context) -> int {
    return context.points.len
}

pub fun point(context: *Context, x, y, radius: f32, color: &vec4 = {1, 1, 1, 1}, strength: f32 = 1) -> bool {
    if context.points.len >= context.limit || !(radius > 0 && radius <= 1e10) || !finite(x) || !finite(y) ||
    !finite(color.x) || !finite(color.y) || !finite(color.z) || !(strength >= 0 && strength <= 1e10) {return false}
    context.points.push({position: {x, y}, radius: radius, color: {math.clamp(color.x * strength, f32(0), f32(1)),
        math.clamp(color.y * strength, f32(0), f32(1)), math.clamp(color.z * strength, f32(0), f32(1)), 1}})
    return true
}

file fun gain(ambient, color: &vec4) -> vec4, int {
    a := vec4{math.max(ambient.x, f32(0.01)), math.max(ambient.y, f32(0.01)), math.max(ambient.z, f32(0.01)), 1}
    whole := vec4{math.clamp(1 + color.x / a.x, f32(1), 1 / a.x), math.clamp(1 + color.y / a.y, f32(1), 1 / a.y), math.clamp(1 + color.z / a.z, f32(1), 1 / a.z), 1}
    most := math.max(f32(1), math.max(whole.x, math.max(whole.y, whole.z)))
    passes := math.max(int(math.ceil(math.log2(most))), 1)
    exponent := 1 / f32(passes)
    return {math.pow(whole.x, exponent) - 1, math.pow(whole.y, exponent) - 1, math.pow(whole.z, exponent) - 1, 1}, passes
}

pub fun draw(context: *Context, canvas: *shape.Canvas, view: &camera.Camera) -> void or string {
    defer context.points.clear()
    if !context.enabled {
        return ok
    }
    if !(view.screen.x > 0 && view.screen.x < 1e10 && view.screen.y > 0 && view.screen.y < 1e10 && view.zoom > 0 && view.zoom < 1e10) || !finite(view.position.x) || !finite(view.position.y) || !finite(camera.rotation(view)) {
        return fail "light.draw: неверная камера"
    }
    shape.save(*canvas)
    defer _ = shape.restore(*canvas)
    shape.screen_space(*canvas)
    shape.blend(*canvas, render.Blend.Multiply)
    shape.rect(*canvas, {0, 0, view.screen.x, view.screen.y}, context.tint)
    if context.glow.index == 0 {
        return ok
    }
    shape.blend(*canvas, render.Blend.Light)
    for light in &context.points {
        at := camera.to_screen(view, light.position)
        radius := light.radius * view.zoom
        color, passes := gain(context.tint, light.color)
        for i in 0..passes {
            shape.image(*canvas, context.glow, {at.x - radius, at.y - radius, radius * 2, radius * 2}, {0, 0, 1, 1}, color)
        }
    }
    return ok
}
