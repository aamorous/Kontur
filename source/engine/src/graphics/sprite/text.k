// World text uses the same generation-checked handles, parents and signed z as images.
package sprite

import "font"
import "engine:internal/render"
import "shape"
import "std:math"

pub struct TextStyle {
    pub height, wrap: f32
    pub align: font.Align
}

struct TextData {
    // One-based free list. Zero ends the list and -1 denotes a live label.
    next_free: i32
    value, scratch: string
    layout: font.Layout
    atlas: render.Texture
    style: TextStyle
}

fun release_text(s: *Store, index: int) {
    s.texts[index].value.clear()
    s.texts[index].scratch.clear()
    s.texts[index].layout.glyphs.clear()
    s.texts[index].next_free = s.first_free_text
    s.first_free_text = i32(index + 1)
    s.active_texts -= 1
}

pub fun text_create(s: *Store, face: &font.Face, atlas: &render.Texture, value: &string, x: f32 = 0, y: f32 = 0, style: &TextStyle = {}) -> Handle or string {
    if s.items.len >= s.capacity {
        return fail "sprite.text_create: пул заполнен"
    }
    if s.first_free_text == 0 {
        data: TextData = {layout: font.empty_layout()}
        data.value.reserve(256)
        data.scratch.reserve(256)
        data.layout.glyphs.reserve(64)
        s.texts.push(data)
        s.first_free_text = i32(s.texts.len)
    }
    // Keep the slot linked until both layout and handle creation succeed.
    index := int(s.first_free_text) - 1
    settings := style
    if settings.height == 0 {
        settings.height = 16
    }
    s.texts[index].style = settings
    s.texts[index].atlas = atlas
    font.layout_into(*s.texts[index].layout, face, value, settings.height, settings.wrap, settings.align)?
    s.texts[index].value.clear()
    s.texts[index].value.push(value)
    size := s.texts[index].layout.size
    h := create(*s, {texture: atlas, size: size}, x, y)?
    s.first_free_text = s.texts[index].next_free
    s.texts[index].next_free = -1
    s.active_texts += 1
    s.items[h].text = i32(index + 1)
    return ok h
}

pub fun is_text(s: &Store, h: &Handle) -> bool {
    key := h
    return s.items.has(key) && s.items[key].text > 0
}

pub fun text_count(s: &Store) -> int = s.active_texts

pub fun text_get(s: &Store, h: &Handle) -> string {
    key := h
    if !is_text(s, key) {
        return ""
    }
    return (s.texts[s.items[key].text - 1].value).clone()
}

pub fun text_reserve(s: *Store, h: &Handle, bytes: int) -> void or string {
    key := h
    if !is_text(s, key) || bytes < 0 || bytes > 1048576 {
        return fail "sprite.text_reserve: нужна ручка текста и размер до 1 МиБ"
    }
    i := s.items[key].text - 1
    s.texts[i].value.reserve(bytes)
    s.texts[i].scratch.reserve(bytes)
    s.texts[i].layout.glyphs.reserve(bytes)
    return ok
}

pub fun text_set(s: *Store, h: &Handle, face: &font.Face, value: &string) -> void or string {
    key := h
    if !is_text(s, key) {
        return fail "sprite.text_set: устаревшая ручка текста"
    }
    i := s.items[key].text - 1
    if value == s.texts[i].value {
        return ok
    }
    settings := s.texts[i].style
    s.texts[i].scratch.clear()
    s.texts[i].scratch.push(value)
    font.layout_into(*s.texts[i].layout, face, s.texts[i].scratch, settings.height, settings.wrap, settings.align)?
    s.texts[i].value.clear()
    s.texts[i].value.push(s.texts[i].scratch)
    s.items[key].w = s.texts[i].layout.size.x
    s.items[key].h = s.texts[i].layout.size.y
    return ok
}

pub fun text_style(s: *Store, h: &Handle, face: &font.Face, style: &TextStyle) -> void or string {
    key := h
    if !is_text(s, key) {
        return fail "sprite.text_style: устаревшая ручка текста"
    }
    i := s.items[key].text - 1
    settings := style
    if settings.height == 0 {
        settings.height = 16
    }
    font.layout_into(*s.texts[i].layout, face, s.texts[i].value, settings.height, settings.wrap, settings.align)?
    s.texts[i].style = settings
    s.items[key].w = s.texts[i].layout.size.x
    s.items[key].h = s.texts[i].layout.size.y
    return ok
}

fun draw_text(s: &Store, c: *shape.Canvas, v: &Sprite, w: &World) {
    t := &s.texts[v.text - 1]
    if t.next_free >= 0 || v.color.a <= 0 || t.value == "" || !(math.abs(v.scale) < 1e10) {
        return
    }
    shape.save(*c)
    shape.translate(*c, w.position)
    shape.rotate(*c, w.rotation * 0.017453292519943295)
    // The original parent affects the offset and turn, while text size stays local.
    shape.scale(*c, {v.flip_x ? -v.scale : v.scale, v.flip_y ? -v.scale : v.scale})
    shape.blend(*c, v.blend)
    if v.effect.kind != render.EffectKind.None {
        switch result_status in shape.effect_data(*c, effect_value(s, v.effect)) {
        case fail:

            _ = shape.restore(*c)
            return

        case ok:
        }
    }
    _ = font.draw_layout(*c, t.layout, t.atlas, {-v.w * v.pivot_x, -v.h * v.pivot_y}, v.color)
    _ = shape.restore(*c)
}

pub fun destroy_owner(s: *Store, owner: u32) -> int {
    before := s.items.len
    if s.extra.len > 0 {
        compact(*s)
    }
    for i in 0..s.order.len {
        h := s.order[i]
        if s.items.has(h) && s.items[h].owner == owner {
            _ = destroy(*s, h)
        }
    }
    return before - s.items.len
}
