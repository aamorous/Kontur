package gui

import "std:math"
import "shape"
import "font"
import "engine:internal/render"
import "viewport"

pub fun paint(g: *Context, c: *shape.Canvas, face: &font.Face, atlas: &render.Texture) -> void or string {
    if !g.ready {
        return fail "gui.paint: сначала gui.finish"
    }
    shape.save(*c)
    shape.screen_space(*c)
    shape.scale(*c, {g.scale, g.scale})
    defer {
        _ = shape.restore(*c)
    }
    for index in &g.paint_order {
        paint_node(g, *c, face, atlas, index)?
    }
    paint_drag(g, *c, face, atlas)?
    return ok
}

fun paint_node(g: &Context, c: *shape.Canvas, face: &font.Face, atlas: &render.Texture, index: int) -> void or string {
    node := g.nodes[index]
    box := node.box
    if node.hidden || node.clip.w <= 0 || node.clip.h <= 0 {
        return ok
    }
    shape.save(*c)
    // Canvas clips are screen coordinates; layout and input use UI units.
    clip := node.clip
    shape.clip(*c, {clip.x * g.scale, clip.y * g.scale, clip.w * g.scale, clip.h * g.scale})
    defer {
        _ = shape.restore(*c)
    }
    if node.style.effect.kind != render.EffectKind.None {
        shape.effect_data(*c, node.style.effect)?
    }
    pad := padding(node.style)
    image_tint := node.style.tint or vec4{1, 1, 1, 1}
    if node.disabled {
        image_tint.a *= 0.5
    }
    background := node.style.background
    foreground := node.style.foreground.a > 0 ? node.style.foreground : g.palette.text
    if node.kind == Kind.Button || node.kind == Kind.Toggle || node.kind == Kind.Checkbox || node.kind == Kind.Tab || node.kind == Kind.Dropdown || node.kind == Kind.StepButton || node.kind == Kind.Slot || node.kind == Kind.WindowClose {
        background = node.style.background.a > 0 ? node.style.background : node.id == g.active ? g.palette.pressed : node.id == g.hot ? g.palette.hovered : g.palette.button
    }
    if node.kind == Kind.Tab || node.kind == Kind.ListItem {
        if node.value > 0 {
            background = g.palette.accent
            if node.style.foreground.a <= 0 {
                foreground = {1, 1, 1, 1}
            }
        } else if node.kind == Kind.ListItem && node.id == g.hot {
            background = g.palette.hovered
        }
    }
    if node.kind == Kind.Window || node.kind == Kind.Popup || node.kind == Kind.Tooltip || node.kind == Kind.Tip {
        background = node.style.background.a > 0 ? node.style.background : g.palette.panel
    }
    if node.kind == Kind.Modal {
        background = g.palette.overlay
    }
    if node.disabled {
        background.a *= 0.5
        foreground.a *= 0.5
    }
    artwork := skin(g, node.style)
    patch := artwork.panel
    button_like := node.kind == Kind.Button || node.kind == Kind.Toggle || node.kind == Kind.Checkbox || node.kind == Kind.Tab || node.kind == Kind.Dropdown || node.kind == Kind.StepButton || node.kind == Kind.Slot || node.kind == Kind.WindowClose
    if button_like {
        patch = artwork.button
        if node.id == g.active && artwork.pressed.texture != (render.Texture{}) {
            patch = artwork.pressed
        }
        else if node.id == g.hot && artwork.hovered.texture != (render.Texture{}) {
            patch = artwork.hovered
        }
    }
    panel_like := node.kind == Kind.Window || node.kind == Kind.Popup || node.kind == Kind.Tooltip || node.kind == Kind.Tip || (node.kind == Kind.Box && background.a > 0)
    if (button_like || panel_like) && patch.texture != (render.Texture{}) {
        tint := node.style.background.a > 0 ? node.style.background : vec4{1, 1, 1, 1}
        if node.disabled {
            tint.a *= 0.5
        }
        shape.nine_slice(*c, patch, box, tint)
    } else if background.a > 0 {
        shape.rect(*c, box, background)
    }
    if node.kind == Kind.Progress {
        skinned := artwork.progress_track.texture != (render.Texture{}) || artwork.progress_fill.texture != (render.Texture{})
        track := box
        if !skinned {
            track.y += box.h * 0.35
            track.h = box.h * 0.3
        }
        faded := vec4{1, 1, 1, node.disabled ? f32(0.5) : f32(1)}
        if artwork.progress_track.texture != (render.Texture{}) {
            shape.nine_slice(*c, artwork.progress_track, track, faded)
        }
        else {
            color := g.palette.track
            color.a *= faded.a
            shape.rect(*c, track, color)
        }
        inset := node.style.progress_inset or g.palette.progress_inset
        fill := viewport.Rect{track.x + inset, track.y + inset, math.max(track.w - 2 * inset, f32(0)) * node.value, math.max(track.h - 2 * inset, f32(0))}
        color := node.style.progress_color or (artwork.progress_fill.texture != (render.Texture{}) ? vec4{1, 1, 1, 1} : g.palette.accent)
        color.a *= faded.a
        if fill.w > 0 && fill.h > 0 {
            if artwork.progress_fill.texture != (render.Texture{}) {
                shape.nine_slice(*c, artwork.progress_fill, fill, color)
            }
            else {
                shape.rect(*c, fill, color)
            }
        }
    }
    if node.kind == Kind.Slider {
        track := box
        track.y += box.h * 0.35
        track.h = box.h * 0.3
        shape.rect(*c, track, g.palette.track)
        fill := track
        fill.w *= node.value
        shape.rect(*c, fill, g.palette.accent)
        shape.rect(*c, {box.x + math.max(box.w - 8, f32(0)) * node.value, box.y, 8, box.h}, g.palette.accent)
    }
    if node.kind == Kind.Window {
        shape.rect(*c, {box.x, box.y, box.w, node.header}, g.palette.button)
        shape.rect_lines(*c, box, 1, g.palette.track)
    }
    if node.kind == Kind.Dropdown {
        tip := vec2{box.x + box.w - 10, box.y + box.h / 2}
        if node.value > 0 {
            shape.triangle(*c, tip + vec2{-4, 2}, tip + vec2{0, -2}, tip + vec2{4, 2}, foreground)
        }
        else {
            shape.triangle(*c, tip + vec2{-4, -2}, tip + vec2{4, -2}, tip + vec2{0, 2}, foreground)
        }
    }
    if node.kind == Kind.WindowClose {
        shape.line(*c, {box.x + box.w * 0.3, box.y + box.h * 0.3}, {box.x + box.w * 0.7, box.y + box.h * 0.7}, 1.5, foreground)
        shape.line(*c, {box.x + box.w * 0.7, box.y + box.h * 0.3}, {box.x + box.w * 0.3, box.y + box.h * 0.7}, 1.5, foreground)
    }
    if node.kind == Kind.Image || node.kind == Kind.Slot {
        area := box
        if node.kind == Kind.Slot && (node.selected || node.edge != none || node.slot_count > 0) {
            frame := node.selected ? g.palette.accent : node.id == g.hot ? g.palette.text : (node.edge or g.palette.track)
            if node.disabled {
                frame.a *= 0.5
            }
            shape.rect(*c, box, frame)
            shape.rect(*c, {box.x + 2, box.y + 2, math.max(box.w - 4, f32(0)), math.max(box.h - 4, f32(0))}, g.palette.panel)
            area = {box.x + 5, box.y + 5, math.max(box.w - 10, f32(0)), math.max(box.h - 10, f32(0))}
        }
        if node.id == g.dragged {
            image_tint.a *= 0.27
        }
        if node.kind == Kind.Image || node.texture != (render.Texture{}) {
            shape.image(*c, node.texture, area, {0, 0, 1, 1}, image_tint)
        }
    }
    if node.kind == Kind.Toggle {
        side := math.min(box.h - 8, f32(16))
        color := node.value > 0 ? g.palette.accent : g.palette.track
        shape.rect(*c, {box.x + g.palette.padding, box.y + (box.h - side) / 2, side, side}, color)
    }
    if node.kind == Kind.Checkbox || node.kind == Kind.Radio {
        side := math.min(box.h - 8, f32(16))
        x := box.x + g.palette.padding
        y := box.y + (box.h - side) / 2
        border := g.palette.track
        mark := g.palette.accent
        if node.disabled {
            border.a *= 0.5
            mark.a *= 0.5
        }
        if node.kind == Kind.Radio {
            center := vec2{x + side / 2, y + side / 2}
            radius := side / 2
            shape.ellipse_lines(*c, center, {radius, radius}, 1, border, 24)
            if node.value > 0 {
                shape.ellipse(*c, center, {radius * 0.5, radius * 0.5}, mark, 20)
            }
        } else {
            shape.rect_lines(*c, {x, y, side, side}, 1, border)
            if node.value > 0 {
                shape.line(*c, {x + side * 0.18, y + side * 0.5}, {x + side * 0.42, y + side * 0.76}, 2, mark)
                shape.line(*c, {x + side * 0.42, y + side * 0.76}, {x + side * 0.86, y + side * 0.22}, 2, mark)
            }
        }
    }
    if node.kind == Kind.TextField {
        return paint_field(g, *c, face, atlas, index)
    }
    height := text_height(g, node)
    wrapped := (node.style.wrap && node.text_len > 0) || node.kind == Kind.Tooltip
    extra := node.kind == Kind.Label || node.kind == Kind.Tooltip ? f32(0) : g.palette.padding
    available := math.max(box.w - pad.x * 2 - icon_width(g, node) - 2 * extra, f32(1))
    size: vec2
    if node.text_len > 0 {
        size = wrapped ? font.wrapped_size(face, g.labels[node.text_at], height, available) : font.measure(face, g.labels[node.text_at], height)
    }
    content_x := box.x + pad.x
    if node.kind == Kind.Button || node.kind == Kind.Tab || node.kind == Kind.StepButton || node.kind == Kind.Slot || node.kind == Kind.WindowClose || node.kind == Kind.Progress {
        content_x = box.x + (box.w - size.x - icon_width(g, node)) / 2
    }
    icon_y := box.y + (box.h - node.icon_size.y) / 2
    text_y := box.y + ((node.kind == Kind.Window ? node.header : box.h) - size.y) / 2
    if node.kind == Kind.Label || node.kind == Kind.Tooltip {
        text_y = box.y + pad.y
    }
    if node.icon_below {
        gap := node.text_len > 0 ? (node.style.gap > 0 ? node.style.gap : g.palette.padding) : f32(0)
        icon_y = box.y + (box.h - node.icon_size.y - gap - size.y) / 2
        content_x = box.x + (box.w - size.x) / 2
        text_y = icon_y + node.icon_size.y + gap
    }
    if node.icon_size.x > 0 {
        icon_x := node.icon_below ? box.x + (box.w - node.icon_size.x) / 2 : content_x
        shape.image(*c, node.texture, {icon_x, icon_y, node.icon_size.x, node.icon_size.y}, {0, 0, 1, 1}, image_tint)
    }
    if node.text_len > 0 {
        text := &g.labels[node.text_at]
        x := content_x + icon_width(g, node)
        if node.kind == Kind.Dropdown {
            x += g.palette.padding
        }
        if node.kind == Kind.Toggle || node.kind == Kind.Checkbox || node.kind == Kind.Radio {
            x += g.palette.button_height + g.palette.padding
        }
        if patch := node.style.caption_skin {
            shape.nine_slice(*c, patch, {x - 3, text_y - 1, size.x + 6, size.y + 2}, image_tint)
        }
        draw_text(*c, face, atlas, {x, text_y}, text, height, available, foreground, node.style, wrapped)?
    }
    if node.kind == Kind.Slot && node.detail_len > 0 {
        text := &g.details[index]
        size := font.measure(face, text, height)
        font.text(*c, face, atlas, {box.x + box.w - size.x - 4, box.y + box.h - height - 4}, text, height, node.style.foreground.a > 0 ? foreground : vec4{1, 1, 1, node.disabled ? f32(0.5) : f32(1)})?
    }
    if g.focus == node.id {
        shape.rect_lines(*c, box, 1, g.palette.accent)
    }
    return ok
}

fun draw_text(c: *shape.Canvas, face: &font.Face, atlas: &render.Texture, at: &vec2, text: &string, height, width: f32, color: &vec4, style: &Style, wrapped: bool) -> void or string {
    if rim := style.outline {
        if style.outline_width > 0 {
            offsets: vec2[8] = {{-1, 0}, {1, 0}, {0, -1}, {0, 1}, {-0.70710678, -0.70710678}, {0.70710678, -0.70710678}, {-0.70710678, 0.70710678}, {0.70710678, 0.70710678}}
            for offset in &offsets {
                position := at + offset * style.outline_width
                if wrapped {
                    font.text_wrapped(*c, face, atlas, position, text, height, width, rim)?
                }
                else {
                    font.text(*c, face, atlas, position, text, height, rim)?
                }
            }
        }
    }
    if wrapped {
        return font.text_wrapped(*c, face, atlas, at, text, height, width, color)
    }
    return font.text(*c, face, atlas, at, text, height, color)
}
