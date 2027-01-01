// Screen-space primitives with matching hit targets. Use the same local
// coordinates for both GUI drawing and input, even on a cut-out display.
package gamehud

import "shape"
import "viewport"
import "system"
import "input"
import "desktopui"
import "font"
import "std:math"
import "std:build"
import "engine:internal/platform"

pub const WHITE: vec4 = {0.995, 0.993, 0.955, 1}
pub const MUTED: vec4 = {0.71, 0.77, 0.81, 1}
pub const INK: vec4 = {0.032, 0.052, 0.082, 1}
pub const FAINT: vec4 = {0.88, 0.93, 1, 0.22}
pub const BLUE: vec4 = {0.25, 0.855, 0.925, 1}
pub const RED: vec4 = {1, 0.33, 0.29, 1}

pub struct Display {
    pub w, h, left, right, top, bottom, scale: f32
    pub mobile, portrait, back, clicked, down: bool
    pub tap, start, cursor: vec2
    pub normal, display: desktopui.Face
    pub accent: vec4
}

pub fun open(data: &string, accent: vec4) -> Display or string {
    d := Display{accent: accent}
    d.normal = desktopui.open_interface(true)?
    d.display = desktopui.open_data(data, 70, false)?
    d.mobile = system.screen_edges().mobile
    when build.os == "android" {
        platform.enable_android_back()
    }
    resize(*d)
    return ok d
}

pub fun close(d: *Display) {
    desktopui.close(*d.normal)
    desktopui.close(*d.display)
}

pub fun resize(d: *Display) {
    s := system.screen()
    edges := system.screen_edges()
    inset := edges.insets
    top := math.max(inset.x, edges.status_top)
    width, height := s.width - inset.w - inset.y, s.height - inset.z - top
    d.portrait = height > width * 1.04
    scale := d.portrait ? math.min(width / 482, height / 818) : math.min(height / 540, width / 960)
    d.scale = math.max(f32(0.01), scale)
    d.w, d.h = s.width / d.scale, s.height / d.scale
    pad := math.max(f32(19), math.min(f32(35), edges.corner_radius / d.scale * 0.53))
    d.left, d.right = inset.w / d.scale + pad, d.w - inset.y / d.scale - pad
    d.top, d.bottom = top / d.scale + 16, d.h - inset.z / d.scale - 16
}

pub fun update(d: *Display, state: &input.State) {
    resize(*d)
    d.back = input.pressed(state, input.Key.Escape)
    when build.os == "android" {
        d.back = d.back || platform.take_android_back()
    }
    if state.touches.len > 0 {
        d.mobile = true
    } else if state.mouse[0].pressed || state.keyboard.len > 0 {
        d.mobile = false
    }
    // A hover after release in the same frame must only move the cursor.
    d.tap, d.start, d.cursor = input.gesture_pos(state) / d.scale, state.press_pos / d.scale, state.pos / d.scale
    d.down = state.pointer.down
    d.clicked = state.pointer.released && !state.pointer.canceled && math.length(d.tap - d.start) < 22
    for t in &state.touches {
        if t.released && !state.pointer.canceled && math.length(t.pos - t.start) < 22 * d.scale {
            d.clicked, d.tap, d.start = true, t.pos / d.scale, t.start / d.scale
            break
        }
    }
}

pub fun begin(c: *shape.Canvas, d: &Display) {
    shape.save(*c)
    shape.screen_space(*c)
    shape.scale(*c, {d.scale, d.scale})
}

pub fun contains(r: viewport.Rect, p: vec2) -> bool = p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h

pub fun tap(d: &Display, area: viewport.Rect) -> bool = d.clicked && contains(area, d.tap) && contains(area, d.start)

pub fun inside(d: &Display, center: vec2, radius: f32) -> bool = d.clicked && math.length(d.tap - center) <= radius && math.length(d.start - center) <= radius

pub fun box(center: vec2, w, h: f32) -> viewport.Rect = {center.x - w * 0.5, center.y - h * 0.5, w, h}

pub fun center(b: viewport.Rect) -> vec2 = {b.x + b.w * 0.5, b.y + b.h * 0.5}

pub fun alpha(color: vec4, a: f32) -> vec4 = {color.x, color.y, color.z, a}

pub fun text(c: *shape.Canvas, d: &Display, p: vec2, label: &string, size: f32, color: vec4 = WHITE, align: f32 = 0, title: bool = false, limit: f32 = 4096) -> void or string {
    if title {
        return write_face(*c, d.display, p, label, size, color, align, limit)
    }
    return write_face(*c, d.normal, p, label, size, color, align, limit)
}

fun write_face(c: *shape.Canvas, face: &desktopui.Face, p: vec2, label: &string, size: f32, color: vec4, align, limit: f32) -> void or string {
    dims := font.measure(face.font, label, size)
    factor := math.min(f32(1), limit / math.max(f32(0.01), dims.x))
    return font.text(*c, face.font, face.atlas, p - vec2{dims.x * align, dims.y * 0.5} * factor, label, size * factor, color, atlas_only: true)
}

pub fun plate(c: *shape.Canvas, r: viewport.Rect, color: vec4, cut: f32 = 9) {
    a, b := r.x + r.w, r.y + r.h
    shape.convex(*c, {{r.x + cut, r.y}, {a, r.y}, {a, b - cut}, {a - cut, b}, {r.x, b}, {r.x, r.y + cut}}, color)
}

pub fun button(c: *shape.Canvas, d: &Display, r: viewport.Rect, label: &string, primary: bool = false, selected: bool = false, size: f32 = 18, display: bool = true) -> void or string {
    hovered := contains(r, d.cursor) && (!d.mobile || d.down)
    fill := primary ? d.accent : selected ? vec4{0.105, 0.185, 0.241, 0.95} : vec4{0.035, 0.06, 0.094, 0.87}
    if hovered {
        fill = fill * 0.78 + WHITE * 0.22
    }
    plate(*c, r, fill)
    shape.rect(*c, {r.x + 9, r.y, r.w - 9, 1.3}, primary ? alpha(WHITE, 0.55) : selected ? d.accent : FAINT)
    if selected {
        shape.rect(*c, {r.x, r.y + 9, 3, r.h - 9}, d.accent)
    }
    return text(*c, d, center(r), label, size, primary ? INK : selected ? d.accent : WHITE, 0.5, primary && display, r.w - 19)
}

pub fun arrow(c: *shape.Canvas, p: vec2, size, dir: f32, col: vec4 = WHITE) {
    shape.line_aa(*c, p + vec2{-dir * 0.35, -0.69} * size, p + vec2{dir * 0.31, 0} * size, 2.6, col)
    shape.line_aa(*c, p + vec2{dir * 0.31, 0} * size, p + vec2{-dir * 0.35, 0.69} * size, 2.6, col)
}

pub fun back_box(d: &Display) -> viewport.Rect = {d.left, d.top, 54, 46}

pub fun header(c: *shape.Canvas, d: &Display, title: &string) -> void or string {
    plate(*c, back_box(d), {0.024, 0.044, 0.065, 0.82})
    arrow(*c, center(back_box(d)), 13, -1)
    return text(*c, d, {d.left + 73, d.top + 23}, title, 31, WHITE, 0, true, d.right - d.left - 80)
}

pub fun gear(c: *shape.Canvas, at: vec2, color: vec4) {
    for i in 0..8 {
        a := f32(i) * 0.785398
        unit := vec2{math.cos(a), math.sin(a)}
        shape.line_aa(*c, at + unit * 8, at + unit * 13, 4, color)
    }
    shape.circle_lines(*c, at, 10, 3.1, color, 32)
    shape.circle(*c, at, 2.6, color)
}

pub fun crown(c: *shape.Canvas, at: vec2, color: vec4) {
    shape.polyline(*c, {at + vec2{-10, 5}, at + vec2{-13, -8}, at + vec2{-5, -2}, at + vec2{0, -11}, at + vec2{5, -2}, at + vec2{13, -8}, at + vec2{10, 5}, at + vec2{-10, 5}}, 2, color)
    shape.line_aa(*c, at + vec2{-9, 9}, at + vec2{9, 9}, 2, color)
}

pub fun signal(c: *shape.Canvas, at: vec2, color: vec4) {
    for i in 0..4 {
        shape.rect(*c, {at.x + f32(i) * 4, at.y + 4 - f32(i) * 3, 2.3, 3 + f32(i) * 3}, color)
    }
}

pub fun thumb(c: *shape.Canvas, at, stick: vec2, active: bool, color: vec4, radius: f32 = 57) {
    factor := radius / 57
    shape.circle(*c, at, radius, alpha(INK, 0.31))
    shape.circle_lines(*c, at, radius, 1.6, alpha(WHITE, 0.48))
    for i in 0..4 {
        shape.ring(*c, at, radius - 5, radius - 3, f32(i) * 90 - 8, f32(i) * 90 + 8, alpha(color, 0.83))
    }
    shape.circle(*c, at + stick * (41 * factor), 23 * factor, alpha(color, active ? 0.78 : 0.33))
    shape.circle_lines(*c, at + stick * (41 * factor), 23 * factor, 1.6, alpha(WHITE, 0.76))
}

pub fun clock(ticks: int) -> string {
    seconds := math.max(0, (ticks + 29) / 30)
    return "{seconds/60}:{seconds%60 < 10 ? "0" : ""}{seconds%60}"
}

pub fun rank(rating: int) -> string {
    if rating < 950 {
        return "Бронза"
    }
    if rating < 1100 {
        return "Серебро"
    }
    if rating < 1300 {
        return "Золото"
    }
    return "Мастер"
}
