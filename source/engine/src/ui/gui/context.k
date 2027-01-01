// Declarative tree, frame arena and explicit IDs. Input is resolved after layout,
// so a widget never uses a rectangle from the preceding frame.
package gui

import "std:math"
import "std:time"
import "viewport"
import "input"
import "engine:internal/render"
import "font"
import "textedit"
import "textinput"
import "shape"

pub enum Sizing {
    Fit
    Fixed
    Grow
    Percent
}

pub enum Axis {
    Column
    Row
}

pub enum Align {
    Start
    Center
    End
    Stretch
}

pub enum Anchor {
    TopLeft
    TopRight
    BottomLeft
    BottomRight
    Center
    Top
    Left
    Right
    Bottom
}

pub struct Size {
    pub kind: Sizing
    pub value, min, max: f32
}

pub struct Style {
    pub width, height: Size
    pub padding, gap: f32
    pub padding_x, padding_y: f32? // Per-axis overrides; none inherits padding.
    pub align, justify: Align
    pub background, foreground: vec4
    pub text_height: f32 // 0 inherits the theme.
    pub wrap, dismiss: bool
    pub clip, disabled, capture: bool
    pub effect: render.Effect
    pub tint: vec4? // none is white; applies to images and icons.
    pub skin: Skin? // none inherits the theme; an empty Skin disables its images.
    pub skin_disabled: bool
    pub outline: vec4?
    pub outline_width: f32
    pub keep_typing: bool
    pub progress_color: vec4?
    pub progress_inset: f32?
    pub caption_skin: shape.NineSlice?
}

pub struct Skin {
    pub panel, button, hovered, pressed: shape.NineSlice
    pub progress_track, progress_fill: shape.NineSlice
}

pub struct Theme {
    pub text, panel, button, hovered, pressed, track, accent, overlay: vec4
    pub text_height, button_height, padding, menu_height, menu_gap: f32
    pub skin: Skin
    pub progress_inset: f32
}

pub fun theme() -> Theme {
    return {
        text: {0.12, 0.14, 0.17, 1}, panel: {0.97, 0.96, 0.94, 1}, button: {0.85, 0.87, 0.89, 1}, hovered: {0.75, 0.82, 0.87, 1}, pressed: {0.55, 0.71, 0.8, 1}, track: {0.65, 0.68, 0.71, 1}, accent: {0.12, 0.45, 0.58, 1}, overlay: {0, 0, 0, 0.45}, text_height: 16, button_height: 28, padding: 6, menu_height: 24, menu_gap: 2
    }
}

pub fun px(value: f32) -> Size {
    return {
        kind: Sizing.Fixed, value: value
    }
}

pub fun grow(weight: f32 = 1, min: f32 = 0, max: f32 = 0) -> Size {
    return {
        kind: Sizing.Grow, value: weight, min: min, max: max
    }
}

pub fun percent(value: f32) -> Size {
    return {
        kind: Sizing.Percent, value: value
    }
}

enum Kind {
    Box
    Label
    Button
    Toggle
    Slider
    Progress
    Image
    Scroll
    Modal
    Checkbox
    Radio
    Tab
    ListItem
    Popup
    Window
    WindowClose
    Tooltip
    Tip
    Dropdown
    StepButton
    Slot
    TextField
}

struct Node {
    id: u64
    kind: Kind
    axis: Axis
    style: Style
    parent, first, last, next: int
    text_at, text_len: int
    preferred, allocated, content, scroll: vec2
    box, clip: viewport.Rect
    value: f32
    choice_group: u64
    choice_index: int
    texture: render.Texture
    icon_size: vec2
    icon_below, parent_anchored, selected, fit_height: bool
    slot_count, detail_len: int
    edge: vec4?
    anchor_id, owner_id: u64
    anchor: vec2
    screen_anchor: Anchor
    layer: int
    header: f32
    hidden, match_anchor, screen_anchored, wraps: bool
    integer, low, high, step: int
    payload, group: u64
    field: int
    accept: bool
    disabled, floating: bool
}

enum EventKind {
    Click
    Change
    Scroll
    Selection
    Close
    Move
    Step
    Drop
    Outside
}

struct Event {
    id: u64
    kind: EventKind
    value: f32
    offset: vec2
    index: int
    source, payload: u64
}

pub struct Context {
    memory: arena
    nodes: list[Node] in memory
    stack: list[int] in memory
    events: list[Event] in memory
    paint_order: list[int] in memory
    labels: list[string]
    details: list[string]
    fields: list[Field]
    field_of: map[u64, int]
    edit_commands: textedit.Commands
    edit_text: string
    native: textinput.Session
    text_used: int
    ids: map[u64, int]
    limit, text_limit: int
    width, height: f32
    pos, press_pos, wheel: vec2
    pointer: input.Button
    tab, enter, space, backwards: bool
    navigation: int[2]
    text_capture: u64
    active, focus, scroll_candidate, dragging: u64
    scroll_start: vec2
    hot: u64
    over, building, ready, gesture_owned: bool
    escape, pending, cancel_click, dismiss_capture, hold_notified, touch: bool
    drag_payload, drag_group, menu_focus: u64
    clock, hot_since, repeat_at, pressed_at: f64
    last_ns: i64
    hover_id, held_hint, repeat_id, dragged: u64
    window_start: vec2
    pub palette: Theme
    pub scale: f32
    // Finger movement allowed before a tap becomes a drag, in logical UI
    // units. Zero preserves the four-unit default used by mouse controls.
    pub touch_slop: f32
    fit_size: vec2
    scale_base, last_scale: f32
    auto_options: AutoScale?
    requested_focus: u64
    focus_next_requested, keep_next_requested: bool
}

pub fun open(nodes: int = 1024, text_bytes: int = 16384) -> Context {
    g: Context = {limit: math.max(nodes, 2), text_limit: math.max(text_bytes, 1), palette: theme(), scale: 1, scale_base: 1, last_scale: 1, pointer: input.empty_button(), native: textinput.empty_session()}
    g.ids.reserve(g.limit)
    g.nodes.reserve(g.limit)
    g.stack.reserve(g.limit)
    g.events.reserve(g.limit * 2)
    g.paint_order.reserve(g.limit)
    g.native = textinput.open(g.text_limit)
    g.field_of.reserve(g.limit)
    g.fields.reserve(math.min(g.limit, 32))
    g.edit_text.reserve(g.text_limit)
    g.labels.reserve(g.limit)
    g.details.reserve(g.limit)
    for index in 0..g.limit {
        g.labels.push("")
        g.details.push("")
    }
    return g
}

pub fun begin(g: *Context, width, height: f32, controls: &input.State, dt: f32 = -1) -> void or string {
    if !(g.scale > 0 && g.scale <= 64 && width > 0 && height > 0 && width < 1e8 && height < 1e8) || g.limit < 2 {
        return fail "gui.begin: неверный размер/масштаб или не вызван gui.open"
    }
    if !(dt == -1 || (dt >= 0 && dt < 1e8)) {
        return fail "gui.begin: неверный dt"
    }
    update_scale(*g, width, height)
    now := time.now()
    elapsed := dt >= 0 ? f64(dt) : g.last_ns > 0 ? f64(now - g.last_ns) / 1e9 : f64(0)
    g.clock += math.clamp(elapsed, f64(0), f64(1))
    g.last_ns = now
    g.pending = false
    if controls.text.len > g.text_limit {
        return fail "gui.begin: ввод превышает ёмкость текста"
    }
    g.edit_commands = textedit.commands(controls)
    g.edit_text.clear()
    for code in &controls.text {
        if code >= 32 {
            g.edit_text.push(code)
        }
    }
    g.escape = controls.keys[int(input.Key.Escape)].pressed
    g.memory.reset()
    g.nodes.reserve(g.limit)
    g.stack.reserve(g.limit)
    g.events.reserve(g.limit * 2)
    g.paint_order.reserve(g.limit)
    g.ids.clear()
    g.text_used = 0
    g.focus_next_requested = false
    g.keep_next_requested = false
    g.width = width / g.scale
    g.height = height / g.scale
    if controls.touches.len > 0 {
        g.touch = true
    }
    else if controls.mouse[0].pressed || controls.mouse[1].pressed || controls.mouse[2].pressed || controls.delta != vec2 {} || controls.wheel != vec2 {} {
        g.touch = false
    }
    g.pos = input.gesture_pos(controls) / g.scale
    g.press_pos = controls.press_pos / g.scale
    g.wheel = controls.wheel
    g.pointer = controls.pointer
    g.tab = controls.keys[int(input.Key.Tab)].pressed
    g.enter = controls.keys[int(input.Key.Enter)].pressed
    g.space = controls.keys[int(input.Key.Space)].pressed
    g.navigation = { (controls.keys[int(input.Key.Right)].pressed ? 1 : 0) - (controls.keys[int(input.Key.Left)].pressed ? 1 : 0),
        (controls.keys[int(input.Key.Down)].pressed ? 1 : 0) - (controls.keys[int(input.Key.Up)].pressed ? 1 : 0)}
    g.backwards = input.shift_for(controls, input.Key.Tab)
    if !g.pointer.down && !g.pointer.pressed && !g.pointer.released {
        g.text_capture = 0
    }
    if controls.pointer.canceled {
        g.text_capture = 0
        g.gesture_owned = false
        g.active = 0
        g.dragged = 0
        g.dragging = 0
        g.scroll_candidate = 0
        g.repeat_id = 0
        g.dismiss_capture = false
    }
    if !controls.focused || controls.suspended {
        g.text_capture = 0
        g.gesture_owned = false
        g.active = 0
        g.dragging = 0
        g.dragged = 0
        g.repeat_id = 0
        g.dismiss_capture = false
        g.focus = 0
        g.pointer = input.empty_button()
    }
    g.nodes.push({parent: -1, first: -1, last: -1, next: -1})
    g.stack.push(0)
    g.building = true
    g.ready = false
    g.over = false
    g.hot = 0
    return ok
}

fun valid_size(s: &Size) -> bool {
    return s.value == s.value && math.abs(s.value) < 1e8 && s.min >= 0 && s.min < 1e8 && s.max >= 0 && s.max < 1e8 && (s.max == 0 || s.max >= s.min)
}

fun add(g: *Context, id: u64, kind: &Kind, text: &string, style: &Style, axis: &Axis = Axis.Column, value: f32 = 0, texture: &render.Texture = {}, size: &vec2 = {}, scroll: &vec2 = {}) -> void or string {
    if !g.building || id == 0 || g.ids.has(id) {
        return fail "gui: нужен уникальный ненулевой id внутри begin/finish"
    }
    if g.nodes.len >= g.limit || text.len > g.text_limit - g.text_used {
        return fail "gui: превышена подготовленная ёмкость узлов/текста"
    }
    if !valid_size(style.width) || !valid_size(style.height) || !(style.padding >= 0 && style.padding < 1e6 && style.gap >= 0 && style.gap < 1e6 && style.text_height >= 0 && style.text_height < 1e5) {
        return fail "gui: неверные размеры элемента"
    }
    pad := padding(style)
    if !(pad.x >= 0 && pad.x < 1e6 && pad.y >= 0 && pad.y < 1e6 && style.outline_width >= 0 && style.outline_width <= 64) || !render.valid_effect(style.effect) {
        return fail "gui: неверные отступы, обводка или эффект"
    }
    if value := style.padding_x {
        if !(value >= 0 && value < 1e6) {
            return fail "gui: неверный padding_x"
        }
    }
    if value := style.padding_y {
        if !(value >= 0 && value < 1e6) {
            return fail "gui: неверный padding_y"
        }
    }
    if tint := style.tint {
        if !valid_color(tint) {
            return fail "gui: неверный tint"
        }
    }
    if color := style.outline {
        if !valid_color(color) {
            return fail "gui: неверная обводка"
        }
    }
    if color := style.progress_color {
        if !valid_color(color) {
            return fail "gui: неверный цвет progress"
        }
    }
    if inset := style.progress_inset {
        if !(inset >= 0 && inset < 1e6) {
            return fail "gui: неверный inset"
        }
    }
    if container_kind(kind) && g.stack.len >= 64 {
        return fail "gui: глубина контейнеров больше 63"
    }
    if value != value || math.abs(value) > 1e8 || !(size.x >= 0 && size.x < 1e8 && size.y >= 0 && size.y < 1e8) || scroll.x != scroll.x || scroll.y != scroll.y || math.abs(scroll.x) >= 1e8 || math.abs(scroll.y) >= 1e8 {
        return fail "gui: неверное значение/размер/смещение"
    }
    parent := kind == Kind.Modal ? 0 : g.stack[g.stack.len - 1]
    index := g.nodes.len
    floating := floating_kind(kind)
    layer := kind == Kind.Modal ? index * (g.limit + 1) : floating ? (g.nodes[parent].layer / (g.limit + 1)) * (g.limit + 1) + index : g.nodes[parent].layer
    g.text_used += text.len
    if g.labels[index] != text {
        g.labels[index].clear()
        g.labels[index].push(text)
    }
    g.nodes.push({id: id, kind: kind, axis: axis, style: style, parent: parent, first: -1, last: -1, next: -1, text_at: index, text_len: text.len, value: value, texture: texture, preferred: size, scroll: scroll, disabled: style.disabled || g.nodes[parent].disabled, floating: floating, layer: layer, hidden: g.nodes[parent].hidden})
    previous := g.nodes[parent].last
    if previous < 0 {
        g.nodes[parent].first = index
    } else {
        g.nodes[previous].next = index
    }
    g.nodes[parent].last = index
    g.ids[id] = index
    if container_kind(kind) {
        g.stack.push(index)
    }
    return ok
}

pub fun column(g: *Context, id: u64, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Box, "", style)
}

pub fun row(g: *Context, id: u64, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Box, "", style, Axis.Row)
}

pub fun scroll(g: *Context, id: u64, offset: &vec2, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Scroll, "", style, scroll: offset)
}

pub fun modal(g: *Context, id: u64) -> void or string {
    return add(*g, id, Kind.Modal, "", {align: Align.Center, justify: Align.Center, capture: true})
}

pub fun end(g: *Context) -> void or string {
    if !g.building || g.stack.len <= 1 {
        return fail "gui.end: нет открытого контейнера"
    }
    g.stack.pop()
    return ok
}

pub fun label(g: *Context, id: u64, text: &string, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Label, text, style)
}

pub fun button(g: *Context, id: u64, text: &string, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Button, text, style)
}

pub fun toggle(g: *Context, id: u64, text: &string, on: bool, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Toggle, text, style, value: on ? f32(1) : f32(0))
}

pub fun slider(g: *Context, id: u64, value: f32, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Slider, "", style, value: math.clamp(value, f32(0), f32(1)))
}

pub fun progress(g: *Context, id: u64, value: f32, style: &Style = {}, label: &string = "", color: &vec4? = none) -> void or string {
    s := style
    if tint := color {
        s.progress_color = tint
    }
    return add(*g, id, Kind.Progress, label, s, value: math.clamp(value, f32(0), f32(1)))
}

pub fun image(g: *Context, id: u64, texture: &render.Texture, size: &vec2, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Image, "", style, texture: texture, size: size)
}

fun text_height(g: &Context, node: &Node) -> f32 {
    return node.style.text_height > 0 ? node.style.text_height : g.palette.text_height
}

fun icon_width(g: &Context, node: &Node) -> f32 {
    return node.icon_size.x > 0 && !node.icon_below ? node.icon_size.x + (node.text_len > 0 ? (node.style.gap > 0 ? node.style.gap : g.palette.padding) : f32(0)) : f32(0)
}

pub fun icon_label(g: *Context, id: u64, texture: &render.Texture, text: &string, size: &vec2 = {20, 20}, style: &Style = {}, caption_below: bool = false) -> void or string {
    if !(size.x > 0 && size.x < 1e8 && size.y > 0 && size.y < 1e8) {
        return fail "gui.icon_label: неверный размер значка"
    }
    add(*g, id, Kind.Label, text, style, texture: texture)?
    g.nodes[g.nodes.len - 1].icon_size = size
    g.nodes[g.nodes.len - 1].icon_below = caption_below
    return ok
}

pub fun icon_button(g: *Context, id: u64, texture: &render.Texture, text: &string, size: &vec2 = {20, 20}, style: &Style = {}, caption_below: bool = false) -> void or string {
    if !(size.x > 0 && size.x < 1e8 && size.y > 0 && size.y < 1e8) {
        return fail "gui.icon_button: неверный размер значка"
    }
    add(*g, id, Kind.Button, text, style, texture: texture)?
    g.nodes[g.nodes.len - 1].icon_size = size
    g.nodes[g.nodes.len - 1].icon_below = caption_below
    return ok
}

pub fun clicked(g: *Context, id: u64) -> bool {
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Click {
            return true
        }
    }
    return false
}

pub fun changed(g: *Context, id: u64) -> f32? {
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Change {
            return event.value
        }
    }
    return none
}

pub fun scrolled(g: *Context, id: u64) -> vec2? {
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Scroll {
            return event.offset
        }
    }
    return none
}

pub fun bounds(g: *Context, id: u64) -> viewport.Rect? {
    if !g.ready {
        return none
    }
    if index := g.ids.get(id) {
        return g.nodes[index].box
    }
    return none
}

pub fun pointer_over(g: *Context) -> bool {
    return g.over
}

// Custom button painters should highlight just the original, still-armed
// target. The control underneath a moving finger may be a different one.
pub fun pressing(g: *Context, id: u64) -> bool {
    return id != 0 && g.ready && g.pointer.down && !g.cancel_click && g.active == id && g.hot == id
}

pub fun focused(g: *Context, id: u64 = 0) -> bool {
    return id == 0 ? g.focus != 0 : g.focus == id
}

// Optional loading-time reservation for changing labels (FPS, counters). Each
// slot keeps its owned string buffer across frame-arena resets.
pub fun reserve_text(g: *Context, bytes_per_label: int) {
    assert(!g.building && bytes_per_label >= 0 && bytes_per_label <= g.text_limit)
    for index in 0..g.labels.len {
        g.labels[index].reserve(bytes_per_label)
        g.details[index].reserve(bytes_per_label)
    }
}

pub fun visible(g: *Context, id: u64) -> bool {
    if !g.ready {
        return false
    }
    if at := g.ids.get(id) {
        box := viewport.intersect(g.nodes[at].box, g.nodes[at].clip)
        return !g.nodes[at].hidden && box.w > 0 && box.h > 0
    }
    return false
}
