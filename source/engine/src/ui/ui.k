// Immediate controls use rectangles from the current call. Automatic Fit/Grow
// layout and overlapping interactive layers belong to engine:gui instead.
package ui

import "std:math"
import "std:time"
import "ui/motion"
import "input"
import "viewport"
import "shape"
import "font"
import "engine:internal/render"
import "gui"

pub enum Axis {
    Column
    Row
}

pub struct Cursor {
    pub area: viewport.Rect
    pub axis: Axis
    pub gap: f32
    at: f32
}

pub struct Style {
    pub padding, text_height: f32
    pub foreground, background: vec4
    pub disabled, wrap: bool
    // Viewport in the same logical units as the control. Paint and initial
    // pointer input use its intersection; layout and slider mapping keep box.
    pub clip: viewport.Rect?
    // Zero preserves the original slider artwork. Positive dimensions affect
    // paint only; the caller's full rectangle still owns touch and keyboard input.
    pub slider_track_height, slider_thumb_height: f32
    pub slider_thumb_width, slider_track_radius, slider_thumb_radius: f32
}

enum Kind {
    Label
    Button
    Checkbox
    Slider
    Tab
    Drag
    Panel
}

struct Item {
    id: u64
    kind: Kind
    box, clip: viewport.Rect
    style: Style
    value: f32
    text_at: int
    press: f32
    clicked: bool
}

struct ControlMotion {
    id: u64
    press: motion.Transition
}

pub struct Context {
    memory: arena
    items: list[Item] in memory
    ids: map[u64, int]
    labels: list[string]
    motions: list[ControlMotion]
    limit, text_limit, text_used: int
    width, height: f32
    pos, press_pos, delta: vec2
    pointer: input.Button
    navigation: int
    active, focus, first, last, previous: u64
    tab, backwards, enter, space, tab_pending, tab_wrap: bool
    building, ready, press_claimed, gesture_owned, owned_snapshot, over, cancel_click: bool
    pending, motion_allowed: bool
    last_ns: i64
    pub palette: gui.Theme
    pub scale: f32
    // Snap visual feedback immediately; never changes activation or hit boxes.
    pub reduced_motion: bool
}

pub fun empty_context() -> Context {
    return {
        pointer: input.empty_button()
    }
}

pub fun open(controls: int = 128, text_bytes: int = 8192) -> Context {
    c: Context = {limit: math.max(controls, 1), text_limit: math.max(text_bytes, 1), palette: gui.theme(), scale: 1, pointer: input.empty_button()}
    c.items.reserve(c.limit)
    c.ids.reserve(c.limit)
    c.labels.reserve(c.limit)
    c.motions.reserve(c.limit)
    for i in 0..c.limit {
        c.labels.push("")
        c.motions.push({press: motion.open()})
    }
    return c
}

pub fun reserve_text(c: *Context, bytes_per_control: int) {
    assert(!c.building && bytes_per_control >= 0 && bytes_per_control <= c.text_limit)
    for i in 0..c.labels.len {
        c.labels[i].reserve(bytes_per_control)
    }
}

pub fun begin(c: *Context, width, height: f32, controls: &input.State, dt: f32 = -1) -> void or string {
    if c.limit < 1 || !(c.scale > 0 && c.scale <= 64 && width > 0 && width < 1e8 && height > 0 && height < 1e8) {
        return fail "ui.begin: неверный размер/масштаб или не вызван ui.open"
    }
    if !(c.palette.text_height > 0 && c.palette.text_height < 1e5 && c.palette.padding >= 0 && c.palette.padding < 1e6) {
        return fail "ui.begin: неверные размеры темы"
    }
    if !(dt == -1 || (dt >= 0 && dt < 1e8)) {
        return fail "ui.begin: неверный dt"
    }
    now := time.now()
    elapsed := dt >= 0 ? dt : c.last_ns > 0 ? f32(f64(now - c.last_ns) / 1e9) : f32(0)
    c.last_ns = now
    c.pending = false
    c.motion_allowed = controls.focused && !controls.suspended && !controls.pointer.canceled && controls.touches.len <= 1
    for slot in *c.motions {
        if slot.id != 0 {
            _ = motion.step(*slot.press, math.clamp(elapsed, f32(0), f32(0.25)))
        }
    }
    c.memory.reset()
    c.items.reserve(c.limit)
    c.ids.clear()
    c.text_used = 0
    c.width = width / c.scale
    c.height = height / c.scale
    c.pos = controls.pos / c.scale
    c.press_pos = controls.press_pos / c.scale
    c.delta = controls.delta / c.scale
    c.pointer = controls.pointer
    c.tab = controls.keys[int(input.Key.Tab)].pressed
    c.backwards = input.shift_for(controls, input.Key.Tab)
    c.enter = controls.keys[int(input.Key.Enter)].pressed
    c.space = controls.keys[int(input.Key.Space)].pressed
    c.navigation = (controls.keys[int(input.Key.Right)].pressed ? 1 : 0) - (controls.keys[int(input.Key.Left)].pressed ? 1 : 0)
    c.first = 0
    c.last = 0
    c.previous = 0
    c.tab_pending = c.tab
    c.tab_wrap = false
    c.press_claimed = false
    c.over = false
    // Retain the previous capture for this frame's release/cancellation, even
    // when lifecycle handling below clears its active control immediately.
    c.owned_snapshot = c.gesture_owned
    c.ready = false
    c.building = true
    if c.pointer.canceled || !controls.focused || controls.suspended {
        c.active = 0
        c.gesture_owned = false
        c.focus = 0
        c.pointer = input.empty_button()
        c.tab = false
        c.tab_pending = false
        c.enter = false
        c.space = false
        c.navigation = 0
    }
    if c.pointer.pressed {
        c.active = 0
        c.cancel_click = false
        c.tab = false
        c.tab_pending = false
    }
    if (c.pointer.down || c.pointer.released) && math.length(c.pos - c.press_pos) > 4 {
        c.cancel_click = true
    }
    return ok
}

fun valid_rect(rect: &viewport.Rect) -> bool {
    return math.abs(rect.x) < 1e8 && math.abs(rect.y) < 1e8 && rect.w > 0 && rect.w < 1e8 && rect.h > 0 && rect.h < 1e8
}

fun valid_clip(rect: &viewport.Rect) -> bool {
    return math.abs(rect.x) < 1e8 && math.abs(rect.y) < 1e8 && rect.w >= 0 && rect.w < 1e8 && rect.h >= 0 && rect.h < 1e8
}

fun inside(rect: &viewport.Rect, point: &vec2) -> bool {
    return rect.w > 0 && rect.h > 0 && point.x >= rect.x && point.y >= rect.y && point.x < rect.x + rect.w && point.y < rect.y + rect.h
}

fun interactive(kind: Kind) -> bool {
    return kind == Kind.Button || kind == Kind.Checkbox || kind == Kind.Slider || kind == Kind.Tab || kind == Kind.Drag
}

fun add(c: *Context, id: u64, kind: Kind, rect: &viewport.Rect, text: &string, style: &Style, value: f32 = 0) -> int or string {
    if !c.building || id == 0 || c.ids.has(id) {
        return fail "ui: нужен уникальный ненулевой id внутри begin/finish"
    }
    if !valid_rect(rect) || !(style.padding >= 0 && style.padding < 1e6 && style.text_height >= 0 && style.text_height < 1e5 &&
        style.slider_track_height >= 0 && style.slider_track_height < 1e5 && style.slider_thumb_height >= 0 && style.slider_thumb_height < 1e5 &&
        style.slider_thumb_width >= 0 && style.slider_thumb_width < 1e5 && style.slider_track_radius >= 0 && style.slider_track_radius < 1e5 &&
        style.slider_thumb_radius >= 0 && style.slider_thumb_radius < 1e5) || value != value {
        return fail "ui: неверные размеры или значение элемента"
    }
    if c.items.len >= c.limit || text.len > c.text_limit - c.text_used {
        return fail "ui: превышена подготовленная ёмкость элементов/текста"
    }
    clip := viewport.intersect(rect, {0, 0, c.width, c.height})
    if region := style.clip {
        if !valid_clip(region) {
            return fail "ui: неверный прямоугольник отсечения"
        }
        clip = viewport.intersect(clip, region)
    }
    if interactive(kind) {
        for item in &c.items {
            overlap := viewport.intersect(clip, item.clip)
            if interactive(item.kind) && overlap.w > 0 && overlap.h > 0 {
                return fail "ui: интерактивные прямоугольники пересекаются; для слоёв используйте engine:gui"
            }
        }
    }
    index := c.items.len
    if c.labels[index] != text {
        c.labels[index].clear()
        c.labels[index].push(text)
    }
    c.items.push({id: id, kind: kind, box: rect, clip: clip, style: style, text_at: index, value: value})
    c.ids[id] = index
    c.text_used += text.len
    if interactive(kind) {
        c.over = c.over || inside(clip, c.pos)
        if style.disabled && c.pointer.pressed && !c.press_claimed && inside(clip, c.press_pos) {
            c.press_claimed = true
            c.gesture_owned = true
            c.focus = 0
        }
    }
    if interactive(kind) && !style.disabled && clip.w > 0 && clip.h > 0 {
        if kind != Kind.Drag && c.first == 0 {
            c.first = id
        }
        if kind != Kind.Drag && c.tab_pending {
            if c.focus == 0 {
                c.focus = id
                c.tab_pending = false
                c.tab_wrap = c.backwards
            } else if c.backwards && id == c.focus {
                if c.previous != 0 {
                    c.focus = c.previous
                } else {
                    c.tab_wrap = true
                }
                c.tab_pending = false
            } else if !c.backwards && c.previous == c.focus {
                c.focus = id
                c.tab_pending = false
            }
        }
        if kind != Kind.Drag {
            c.previous = id
            c.last = id
        }
        c.over = c.over || inside(clip, c.pos)
        if c.pointer.pressed && !c.press_claimed && inside(clip, c.press_pos) {
            c.active = id
            c.press_claimed = true
            c.gesture_owned = true
            if kind != Kind.Drag {
                c.focus = id
            } else {
                c.focus = 0
            }
        }
    }
    return ok index
}

fun activated(c: &Context, item: &Item) -> bool {
    if item.style.disabled || item.clip.w <= 0 || item.clip.h <= 0 {
        return false
    }
    pointer := c.active == item.id && c.pointer.released && !c.cancel_click && inside(item.clip, c.pos)
    keyboard := !c.tab && !c.pointer.pressed && c.focus == item.id && (c.enter || c.space)
    return pointer || keyboard
}

pub fun button(c: *Context, id: u64, rect: &viewport.Rect, text: &string, style: &Style = {}) -> bool or string {
    index := add(*c, id, Kind.Button, rect, text, style)?
    c.items[index].clicked = activated(c, c.items[index])
    return ok c.items[index].clicked
}

pub fun tab(c: *Context, id: u64, rect: &viewport.Rect, text: &string, selected: bool, style: &Style = {}) -> bool or string {
    index := add(*c, id, Kind.Tab, rect, text, style, selected ? f32(1) : f32(0))?
    c.items[index].clicked = activated(c, c.items[index])
    return ok c.items[index].clicked
}

pub fun checkbox(c: *Context, id: u64, rect: &viewport.Rect, text: &string, checked: bool, style: &Style = {}) -> bool ? or string {
    index := add(*c, id, Kind.Checkbox, rect, text, style, checked ? f32(1) : f32(0))?
    if activated(c, c.items[index]) {
        c.items[index].clicked = true
        c.items[index].value = checked ? f32(0) : f32(1)
        return ok !checked
    }
    return ok none
}

pub fun slider(c: *Context, id: u64, rect: &viewport.Rect, value: f32, style: &Style = {}) -> f32 ? or string {
    if value != value || math.abs(value) > 1e8 {
        return fail "ui.slider: неверное значение"
    }
    index := add(*c, id, Kind.Slider, rect, "", style, math.clamp(value, f32(0), f32(1)))?
    visible := c.items[index].clip.w > 0 && c.items[index].clip.h > 0
    if !style.disabled && visible && c.active == id && (c.pointer.down || c.pointer.released) {
        next := math.clamp((c.pos.x - rect.x) / rect.w, f32(0), f32(1))
        if next != value {
            c.items[index].value = next
            return ok next
        }
    }
    if !style.disabled && visible && c.focus == id && !c.tab && !c.pointer.pressed && c.navigation != 0 {
        next := math.clamp(value + f32(c.navigation) * 0.05, f32(0), f32(1))
        if next != value {
            c.items[index].value = next
            return ok next
        }
    }
    return ok none
}

pub fun drag(c: *Context, id: u64, rect: &viewport.Rect, style: &Style = {}) -> vec2 ? or string {
    index := add(*c, id, Kind.Drag, rect, "", style)?
    if !style.disabled && c.items[index].clip.w > 0 && c.items[index].clip.h > 0 && c.active == id && (c.pointer.down || c.pointer.released) && c.delta != vec2 {} {
        return ok c.delta
    }
    return ok none
}

pub fun label(c: *Context, id: u64, rect: &viewport.Rect, text: &string, style: &Style = {}) -> void or string {
    _ = add(*c, id, Kind.Label, rect, text, style)?
    return ok
}

pub fun panel(c: *Context, id: u64, rect: &viewport.Rect, style: &Style = {}) -> void or string {
    _ = add(*c, id, Kind.Panel, rect, "", style)?
    return ok
}

fun button_kind(kind: Kind) -> bool {
    return kind == Kind.Button || kind == Kind.Checkbox || kind == Kind.Tab
}

fun motion_slot(c: *Context, id: u64) -> int {
    for i, slot in &c.motions {
        if slot.id == id {
            return i
        }
    }
    for i, slot in *c.motions {
        if slot.id == 0 {
            slot = {id: id, press: motion.open()}
            return i
        }
    }
    // finish prunes old IDs before assigning slots to this frame's items.
    assert(false)
    return 0
}

fun press_target(press: *motion.Transition, value, seconds: f32, delay: f32 = 0) {
    switch motion.to(*press, value, seconds, delay) {
    case ok:
        {}
    case fail:
        assert(false)
    }
}

fun update_motion(c: *Context) {
    for slot in *c.motions {
        if slot.id == 0 {
            continue
        }
        if index := c.ids.get(slot.id) {
            item := &c.items[index]
            if button_kind(item.kind) && !item.style.disabled && item.clip.w > 0 && item.clip.h > 0 {
                continue
            }
        }
        slot = {press: motion.open()}
    }
    canceled := !c.motion_allowed || (c.cancel_click && (c.pointer.down || c.pointer.released))
    for item in *c.items {
        if !button_kind(item.kind) || item.style.disabled || item.clip.w <= 0 || item.clip.h <= 0 {
            continue
        }
        index := motion_slot(*c, item.id)
        held := c.active == item.id && c.pointer.down && inside(item.clip, c.pos) && !canceled
        if canceled || c.reduced_motion {
            motion.reset(*c.motions[index].press, !canceled && held ? f32(1) : f32(0))
        } else if item.clicked {
            motion.reset(*c.motions[index].press, 1)
            press_target(*c.motions[index].press, 0, 0.14, 0.04)
        } else {
            press_target(*c.motions[index].press, held ? f32(1) : f32(0), held ? f32(0.10) : f32(0.14))
        }
        item.press = c.motions[index].press.value
        c.pending = motion.running(c.motions[index].press) || c.pending
    }
}

pub fun finish(c: *Context) -> void or string {
    if !c.building {
        return fail "ui.finish: сначала ui.begin"
    }
    if c.tab_pending || c.tab_wrap {
        c.focus = c.backwards ? c.last : c.first
    }
    if c.pointer.pressed && !c.press_claimed {
        c.focus = 0
    }
    if active := c.ids.get(c.active) {
        if c.items[active].style.disabled || c.items[active].clip.w <= 0 || c.items[active].clip.h <= 0 {
            c.active = 0
        }
    } else {
        c.active = 0
    }
    if focused := c.ids.get(c.focus) {
        if c.items[focused].style.disabled || c.items[focused].clip.w <= 0 || c.items[focused].clip.h <= 0 {
            c.focus = 0
        }
    } else {
        c.focus = 0
    }
    c.owned_snapshot = c.owned_snapshot || c.gesture_owned
    c.over = c.over || c.gesture_owned
    update_motion(*c)
    if c.pointer.released || (!c.pointer.down && !c.pointer.pressed) {
        c.active = 0
        c.gesture_owned = false
    }
    c.building = false
    c.ready = true
    return ok
}

pub fun pointer_over(c: &Context) -> bool {
    return c.over || c.gesture_owned
}

// Gesture routing excludes hover. A release or cancellation still belongs to
// the control that captured its press, including when that control disappeared.
pub fun pointer_owned(c: &Context) -> bool {
    return c.owned_snapshot || c.gesture_owned
}

pub fun focused(c: &Context, id: u64 = 0) -> bool {
    return id == 0 ? c.focus != 0 : c.focus == id
}

// Query after finish. Event-driven hosts only request frames while a visible
// transition is unfinished; paint itself never consumes time.
pub fun animating(c: &Context) -> bool {
    return c.ready && c.pending
}

pub fun column(area: &viewport.Rect, gap: f32 = 6) -> Cursor {
    return {
        area: area, axis: Axis.Column, gap: gap
    }
}

pub fun row(area: &viewport.Rect, gap: f32 = 6) -> Cursor {
    return {
        area: area, axis: Axis.Row, gap: gap
    }
}

pub fun next(cursor: *Cursor, size: &vec2) -> viewport.Rect or string {
    if !valid_rect(cursor.area) || !(cursor.gap >= 0 && cursor.gap < 1e8 && size.x >= 0 && size.x < 1e8 && size.y >= 0 && size.y < 1e8) {
        return fail "ui.next: неверный прямоугольник, размер или интервал"
    }
    width := size.x > 0 ? size.x : cursor.area.w
    height := size.y > 0 ? size.y : cursor.area.h
    rect := viewport.Rect{cursor.area.x + (cursor.axis == Axis.Row ? cursor.at : f32(0)), cursor.area.y + (cursor.axis == Axis.Column ? cursor.at : f32(0)), width, height}
    if !valid_rect(rect) {
        return fail "ui.next: координаты вышли за допустимый диапазон"
    }
    cursor.at += (cursor.axis == Axis.Row ? width : height) + cursor.gap
    return ok rect
}

pub fun paint(c: &Context, canvas: *shape.Canvas, face: &font.Face, atlas: &render.Texture) -> void or string {
    if !c.ready {
        return fail "ui.paint: сначала ui.finish"
    }
    shape.save(*canvas)
    shape.screen_space(*canvas)
    shape.scale(*canvas, {c.scale, c.scale})
    defer _ = shape.restore(*canvas)
    for item in &c.items {
        if item.kind == Kind.Drag || item.clip.w <= 0 || item.clip.h <= 0 {
            continue
        }
        shape.save(*canvas)
        failure := paint_item(c, *canvas, face, atlas, item)
        _ = shape.restore(*canvas)
        switch reason in failure {
        case ok:
            {}
        case fail:
            return fail reason
        }
    }
    return ok
}

fun paint_item(c: &Context, canvas: *shape.Canvas, face: &font.Face, atlas: &render.Texture, item: &Item) -> void or string {
    box := item.box
    clip := item.clip
    shape.clip(*canvas, {clip.x * c.scale, clip.y * c.scale, clip.w * c.scale, clip.h * c.scale})
    color := item.style.foreground.a > 0 ? item.style.foreground : c.palette.text
    background := item.style.background
    if item.kind == Kind.Button || item.kind == Kind.Checkbox || item.kind == Kind.Tab {
        background = background.a > 0 ? background : inside(clip, c.pos) ? c.palette.hovered : c.palette.button
        if item.kind == Kind.Tab && item.value > 0 {
            background = c.palette.accent
        }
        pressed := c.palette.pressed
        pressed.a = background.a
        background += (pressed - background) * item.press * 0.65
    } else if item.kind == Kind.Panel && background.a <= 0 {
        background = c.palette.panel
    }
    if item.style.disabled {
        color.a *= 0.5
        background.a *= 0.5
    }
    if background.a > 0 {
        shape.rect(*canvas, box, background)
    }
    if item.kind == Kind.Slider {
        track_height := item.style.slider_track_height > 0 ? math.min(item.style.slider_track_height, box.h) : box.h * 0.3
        thumb_height := item.style.slider_thumb_height > 0 ? math.min(item.style.slider_thumb_height, box.h) : box.h
        thumb_width := math.min(item.style.slider_thumb_width > 0 ? item.style.slider_thumb_width : f32(8), box.w)
        track, accent := c.palette.track, c.palette.accent
        if item.style.disabled {
            track.a *= 0.5
            accent.a *= 0.5
        }
        y := box.y + (box.h - track_height) / 2
        thumb: viewport.Rect = {box.x + (box.w - thumb_width) * item.value,
            box.y + (box.h - thumb_height) / 2, thumb_width, thumb_height}
        if item.style.slider_track_radius > 0 {
            shape.rounded_rect(*canvas, {box.x, y, box.w, track_height}, item.style.slider_track_radius, track)
            shape.rounded_rect(*canvas, {box.x, y, thumb.x + thumb.w / 2 - box.x, track_height}, item.style.slider_track_radius, accent)
        } else {
            shape.rect(*canvas, {box.x, y, box.w, track_height}, track)
            shape.rect(*canvas, {box.x, y, box.w * item.value, track_height}, accent)
        }
        if item.style.slider_thumb_radius > 0 {
            shape.rounded_rect(*canvas, thumb, item.style.slider_thumb_radius, accent)
            if c.focus == item.id {
                ring := accent
                ring.a *= 0.5
                shape.rounded_rect_lines(*canvas, {thumb.x - 3, thumb.y - 3, thumb.w + 6, thumb.h + 6}, item.style.slider_thumb_radius + 3, 1, ring)
            }
        } else {
            shape.rect(*canvas, thumb, accent)
        }
    }
    padding := item.style.padding > 0 ? item.style.padding : c.palette.padding
    height := item.style.text_height > 0 ? item.style.text_height : c.palette.text_height
    x := box.x + padding
    offset := button_kind(item.kind) && !c.reduced_motion ? item.press : f32(0)
    if item.kind == Kind.Checkbox {
        side := math.min(math.max(box.h - padding * 2, f32(0)), height)
        mark := viewport.Rect{x, box.y + (box.h - side) / 2 + offset, side, side}
        shape.rect_lines(*canvas, mark, 1, c.palette.track)
        if item.value > 0 {
            shape.rect(*canvas, {mark.x + 3, mark.y + 3, math.max(side - 6, f32(0)), math.max(side - 6, f32(0))}, c.palette.accent)
        }
        x += side + padding
    }
    text := &c.labels[item.text_at]
    if text.len > 0 {
        if item.style.wrap {
            font.text_wrapped(*canvas, face, atlas, {x, box.y + padding + offset}, text, height, math.max(box.x + box.w - padding - x, f32(1)), color)?
        } else {
            if item.kind == Kind.Button || item.kind == Kind.Tab {
                x = box.x + (box.w - font.measure(face, text, height).x) / 2
            }
            font.text(*canvas, face, atlas, {x, box.y + (box.h - height) / 2 + offset}, text, height, color)?
        }
    }
    if c.focus == item.id && !(item.kind == Kind.Slider && item.style.slider_thumb_radius > 0) {
        shape.rect_lines(*canvas, box, 1, c.palette.accent)
    }
    return ok
}
