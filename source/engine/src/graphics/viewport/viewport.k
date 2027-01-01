// Application coordinates are independent of window resolution and graphics API.
package viewport

import "std:math"

pub struct View {
    pub width, height: f32
    pub pixels_w, pixels_h: int
    pub scale: f32
}

// Keep the virtual screen at least as large as the base size along both axes.
pub fun fit(pixels_w: int, pixels_h: int, base_w: f32, base_h: f32, round_scale: bool = false) -> View {
    v: View = {pixels_w: pixels_w, pixels_h: pixels_h}
    if pixels_w <= 0 || pixels_h <= 0 || !(base_w > 0 && base_h > 0) {
        return v
    }
    v.scale = math.min(f32(pixels_w) / base_w, f32(pixels_h) / base_h)
    if round_scale {
        whole := f32(int(v.scale))
        if whole >= 1 && whole >= v.scale * 0.9 {
            v.scale = whole
        }
    }
    v.width = f32(pixels_w) / v.scale
    v.height = f32(pixels_h) / v.scale
    return v
}

pub fun point(v: &View, pixels: &vec2) -> vec2 {
    return v.scale > 0 ? pixels / v.scale : vec2{}
}

// Keep framebuffer resolution while changing the application's logical units.
pub fun zoom(v: &View, factor: f32) -> View {
    assert(factor >= 0.5 && factor <= 4)
    result := v
    result.width /= factor
    result.height /= factor
    result.scale *= factor
    return result
}

pub struct Rect {
    pub x, y, w, h: f32
}

pub fun intersect(a: &Rect, b: &Rect) -> Rect {
    x := math.max(a.x, b.x)
    y := math.max(a.y, b.y)
    return {
        x, y, math.max(math.min(a.x + a.w, b.x + b.w) - x, f32(0)),
        math.max(math.min(a.y + a.h, b.y + b.h) - y, f32(0))
    }
}

// Round bounds outward and clamp to the framebuffer. Use a top-left origin on all backends.
pub fun scissor(v: &View, rect: &Rect) -> int[4] {
    x := math.clamp(int(math.floor(rect.x * v.scale)), 0, v.pixels_w)
    y := math.clamp(int(math.floor(rect.y * v.scale)), 0, v.pixels_h)
    right := math.clamp(int(math.ceil((rect.x + rect.w) * v.scale)), x, v.pixels_w)
    bottom := math.clamp(int(math.ceil((rect.y + rect.h) * v.scale)), y, v.pixels_h)
    return {
        x, y, right - x, bottom - y
    }
}
