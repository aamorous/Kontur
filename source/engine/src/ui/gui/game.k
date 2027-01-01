// Game-facing conveniences keep their state in the caller's Context.
package gui

import "std:math"
import "engine:internal/render"
import "shape"

pub struct AutoScale {
    pub points_per_unit, max_scale: f32
    pub touch: bool
}

fun valid_color(color: &vec4) -> bool {
    return color.x >= 0 && color.x <= 1 && color.y >= 0 && color.y <= 1 && color.z >= 0 && color.z <= 1 && color.w >= 0 && color.w <= 1
}

fun padding(style: &Style) -> vec2 {
    rim := style.outline != none ? style.outline_width : f32(0)
    return {
        (style.padding_x or style.padding) + rim, (style.padding_y or style.padding) + rim
    }
}

fun skin(g: &Context, style: &Style) -> Skin {
    if style.skin_disabled {
        return {}
    }
    return style.skin or g.palette.skin
}

pub fun set_scale(g: *Context, value: f32) -> void or string {
    if !(value > 0 && value <= 64) {
        return fail "gui.set_scale: масштаб 0..64"
    }
    g.scale = value
    g.scale_base = value
    g.last_scale = value
    g.auto_options = none
    return ok
}

pub fun set_fit_size(g: *Context, width, height: f32) -> void or string {
    if !(width >= 0 && width < 1e8 && height >= 0 && height < 1e8) {
        return fail "gui.set_fit_size: неверный размер"
    }
    g.fit_size = {width, height}
    return ok
}

// Physical points per virtual unit come from the application/platform explicitly.
// Passing none returns to the manual scale, retaining the optional fit limit.
pub fun set_auto_scale(g: *Context, options: &AutoScale? = none) -> void or string {
    if value := options {
        if !(value.points_per_unit > 0 && value.points_per_unit < 1e6 && value.max_scale >= 0.5 && value.max_scale <= 64) {
            return fail "gui.set_auto_scale: неверные points/max_scale"
        }
    }
    g.auto_options = options
    return ok
}

fun update_scale(g: *Context, width, height: f32) {
    if g.scale != g.last_scale {
        g.scale_base = g.scale
    }
    value := g.scale_base
    if options := g.auto_options {
        value = options.max_scale
        want := options.touch ? f32(48) : f32(44)
        if 28 * value * options.points_per_unit > want * 1.3 {
            quarter := math.floor(want / (28 * options.points_per_unit) * 4 + 0.5) / 4
            value = math.clamp(quarter, value * 0.625, value)
        }
    }
    if g.fit_size.x > 0 {
        value = math.min(value, math.max(width / g.fit_size.x, f32(0.5)))
    }
    if g.fit_size.y > 0 {
        value = math.min(value, math.max(height / g.fit_size.y, f32(0.5)))
    }
    g.scale = value
    g.last_scale = value
}

pub fun label_outline(g: *Context, id: u64, text: &string, color: &vec4 = {1, 1, 1, 1}, outline: &vec4 = {0.07, 0.06, 0.09, 1}, width: f32 = 1, style: &Style = {}) -> void or string {
    s := style
    s.foreground = color
    s.outline = outline
    s.outline_width = width
    return label(*g, id, text, s)
}

pub fun button_image(g: *Context, id: u64, text: &string, image: &shape.NineSlice, style: &Style = {}) -> void or string {
    s := style
    local := skin(g, style)
    local.button = image
    local.hovered = {}
    local.pressed = {}
    s.skin = local
    return button(*g, id, text, s)
}

// A single clickable control: picture above, caption below. caption_skin is optional.
pub fun icon(g: *Context, id: u64, texture: &render.Texture, caption: &string, size: &vec2 = {20, 20}, style: &Style = {}) -> void or string {
    return icon_button(*g, id, texture, caption, size, style, caption_below: true)
}

pub fun dragging(g: &Context) -> u64? {
    if g.dragged != 0 {
        return g.dragged
    }
    return none
}

// Clicks already resolved by finish, including keyboard activation. Applications
// can play their own click sound once per event, without an audio dependency here.
pub fun click_count(g: &Context) -> int {
    count := 0
    for event in &g.events {
        if event.kind == EventKind.Click {
            count += 1
        }
    }
    return count
}

// All nine anchors. Unlike anchored_panel, this targets the current parent's box.
// Zero dimensions use Fit; positive dimensions remain fixed.
pub fun floating_panel(g: *Context, id: u64, anchor: &Anchor = Anchor.TopLeft, size: &vec2 = {}, offset: &vec2 = {}, style: &Style = {}) -> void or string {
    anchored_panel(*g, id, anchor, size, offset, style)?
    g.nodes[g.nodes.len - 1].parent_anchored = true
    return ok
}
