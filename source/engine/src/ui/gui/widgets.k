// Stateful results belong to the caller; the frame tree only keeps keyed values.
package gui

import "std:math"
import "viewport"
import "engine:internal/render"
import "font"
import "shape"

pub struct Window {
    pub rect: viewport.Rect
    pub open: bool
    pub fit_height: bool // Retained by window_value after rect.h=0 resolves.
}

pub struct Dropdown {
    pub selected: int
    pub open: bool
    pub scroll: vec2
}

pub struct Drop {
    pub source, payload: u64
}

pub fun part(id, tag: u64) -> u64 {
    value := (id ^ u64(0x9e3779b97f4a7c15)) *% u64(0xbf58476d1ce4e5b9) +% tag
    return value == 0 ? u64(1) : value
}

fun container_kind(kind: &Kind) -> bool {
    return kind == Kind.Box || scroll_kind(kind) || kind == Kind.Modal || kind == Kind.Window || kind == Kind.Tip
}

fun floating_kind(kind: &Kind) -> bool {
    return kind == Kind.Modal || kind == Kind.Popup || kind == Kind.Window || kind == Kind.WindowClose || kind == Kind.Tooltip || kind == Kind.Tip
}

fun scroll_kind(kind: &Kind) -> bool {
    return kind == Kind.Scroll || kind == Kind.Popup
}

fun passthrough(g: *Context, index: int) -> bool {
    current := index
    for current >= 0 {
        if g.nodes[current].kind == Kind.Tooltip || g.nodes[current].kind == Kind.Tip {
            return true
        }
        current = g.nodes[current].parent
    }
    return false
}

fun order_nodes(g: *Context) {
    for i in 1..g.nodes.len {
        g.paint_order.push(i)
        at := g.paint_order.len - 1
        for at > 0 && g.nodes[g.paint_order[at - 1]].layer > g.nodes[i].layer {
            g.paint_order[at] = g.paint_order[at - 1]
            at -= 1
        }
        g.paint_order[at] = i
    }
}

fun floating_box(g: *Context, index: int) -> viewport.Rect {
    n := g.nodes[index]
    if n.kind == Kind.Modal {
        return {0, 0, g.width, g.height}
    }
    if n.kind == Kind.WindowClose {
        parent := g.nodes[n.parent]
        return {parent.box.x + parent.box.w - parent.header, parent.box.y, parent.header, parent.header}
    }
    width := math.min(n.style.width.kind == Sizing.Grow ? g.width : wanted(n.style.width, n.preferred.x, g.width), g.width)
    height := math.min(n.style.height.kind == Sizing.Grow ? g.height : wanted(n.style.height, n.preferred.y, g.height), g.height)
    at := n.anchor
    if n.screen_anchored {
        area: viewport.Rect = {0, 0, g.width, g.height}
        if n.parent_anchored && n.parent >= 0 && g.nodes[n.parent].box.w > 0 && g.nodes[n.parent].box.h > 0 {
            area = g.nodes[n.parent].box
        }
        width = math.min(width, area.w)
        height = math.min(height, area.h)
        switch n.screen_anchor {
        case TopLeft:
            at = {n.anchor.x, n.anchor.y}
        case Top:
            at = { (area.w - width) / 2 + n.anchor.x, n.anchor.y}
        case TopRight:
            at = {area.w - width - n.anchor.x, n.anchor.y}
        case Left:
            at = {n.anchor.x, (area.h - height) / 2 + n.anchor.y}
        case Center:
            at = { (area.w - width) / 2 + n.anchor.x, (area.h - height) / 2 + n.anchor.y}
        case Right:
            at = {area.w - width - n.anchor.x, (area.h - height) / 2 + n.anchor.y}
        case BottomLeft:
            at = {n.anchor.x, area.h - height - n.anchor.y}
        case Bottom:
            at = { (area.w - width) / 2 + n.anchor.x, area.h - height - n.anchor.y}
        case BottomRight:
            at = {area.w - width - n.anchor.x, area.h - height - n.anchor.y}
        }
        at += vec2{area.x, area.y}
    }
    if n.anchor_id != 0 {
        if anchor := g.ids.get(n.anchor_id) {
            box := g.nodes[anchor].box
            at += vec2{box.x, box.y + box.h}
            if n.match_anchor {
                width = math.min(math.max(width, box.w), g.width)
            }
            if at.y + height > g.height && box.y >= height {
                at.y = box.y - height
            }
        }
    }
    if n.kind == Kind.Tip {
        at = {g.pos.x - width / 2, g.pos.y > g.height * 0.3 ? g.pos.y - height - 30 : g.pos.y + 30}
    }
    return {
        math.clamp(at.x, f32(0), math.max(g.width - width, f32(0))), math.clamp(at.y, f32(0), math.max(g.height - height, f32(0))), width, height
    }
}

fun hide_tree(g: *Context, root: int) {
    for i in root..g.nodes.len {
        if descendant(g, i, root) {
            g.nodes[i].hidden = true
        }
    }
    if active := g.ids.get(g.active) {
        if descendant(g, active, root) {
            g.active = 0
        }
    }
}

fun close_popup(g: *Context, index: int) {
    owner := g.nodes[index].owner_id
    if owner != 0 {
        if at := g.ids.get(owner) {
            g.nodes[at].value = 0
            g.focus = owner
        }
    } else {
        g.events.push({id: g.nodes[index].id, kind: EventKind.Close})
    }
    hide_tree(*g, index)
    g.pending = true
    g.menu_focus = 0
}

pub fun popup(g: *Context, id, anchor: u64, style: &Style = {}, offset: &vec2 = {}, scroll: &vec2 = {}) -> void or string {
    if anchor != 0 && !g.ids.has(anchor) {
        return fail "gui.popup: anchor должен быть объявлен раньше"
    }
    if !(math.abs(offset.x) < 1e8 && math.abs(offset.y) < 1e8) {
        return fail "gui.popup: неверное положение"
    }
    s := style
    s.clip = true
    s.capture = true
    add(*g, id, Kind.Popup, "", s, scroll: scroll)?
    at := g.nodes.len - 1
    g.nodes[at].anchor_id = anchor
    g.nodes[at].anchor = offset
    return ok
}

pub fun window(g: *Context, id: u64, title: &string, state: &Window, style: &Style = {}) -> bool or string {
    if !state.open {
        return ok false
    }
    b := state.rect
    if !(math.abs(b.x) < 1e8 && math.abs(b.y) < 1e8 && b.w > 0 && b.h >= 0 && b.w < 1e8 && b.h < 1e8) {
        return fail "gui.window: неверный прямоугольник"
    }
    s := style
    s.width = px(b.w)
    if b.h > 0 && !state.fit_height {
        s.height = px(b.h)
    } else {
        s.height = {}
    }
    s.clip = true
    s.capture = true
    add(*g, id, Kind.Window, title, s)?
    at := g.nodes.len - 1
    g.nodes[at].anchor = {b.x, b.y}
    g.nodes[at].fit_height = state.fit_height || b.h == 0
    g.nodes[at].header = math.max(g.palette.button_height, text_height(g, g.nodes[at]) + 2 * g.palette.padding)
    add(*g, part(id, 1), Kind.WindowClose, "", {width: px(g.palette.button_height), height: px(g.palette.button_height)})?
    g.nodes[g.nodes.len - 1].owner_id = id
    return ok true
}

pub fun window_value(g: *Context, id: u64) -> Window? {
    if !g.ready {
        return none
    }
    if at := g.ids.get(id) {
        if g.nodes[at].kind == Kind.Window {
            return {rect: g.nodes[at].box, open: !g.nodes[at].hidden, fit_height: g.nodes[at].fit_height}
        }
    }
    return none
}

pub fun closed(g: *Context, id: u64) -> bool {
    if !g.ready {
        return false
    }
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Close {
            return true
        }
    }
    return false
}

pub fun outside_clicked(g: *Context, id: u64) -> bool {
    if !g.ready {
        return false
    }
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Outside {
            return true
        }
    }
    return false
}

pub fun moved(g: *Context, id: u64) -> vec2? {
    if !g.ready {
        return none
    }
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Move {
            return event.offset
        }
    }
    return none
}

pub fun tooltip(g: *Context, id, anchor: u64, text: &string, width: f32 = 200, delay: f32 = -1) -> void or string {
    if !g.ids.has(anchor) || !(width > 0 && width < 1e8 && (delay == -1 || (delay >= 0 && delay < 1e8))) {
        return fail "gui.tooltip: неверный anchor/размер/задержка"
    }
    style: Style = {width: px(math.min(width, g.width)), padding: g.palette.padding, clip: true}
    add(*g, id, Kind.Tooltip, text, style)?
    at := g.nodes.len - 1
    g.nodes[at].anchor_id = anchor
    g.nodes[at].value = delay >= 0 ? delay : g.touch ? f32(0.45) : f32(0.6)
    g.nodes[at].hidden = true
    return ok
}

pub fun tip(g: *Context, id: u64, width: f32 = 200, style: &Style = {}) -> void or string {
    if !(width > 0 && width < 1e8) {
        return fail "gui.tip: неверная ширина"
    }
    s := style
    s.width = px(width)
    s.clip = true
    return add(*g, id, Kind.Tip, "", s)
}

pub fun needs_frame(g: &Context) -> bool {
    return g.pending
}

fun update_overlays(g: *Context) {
    hover := g.hot
    hit := g.ids.get(g.hot) or -1
    for i in &g.paint_order {
        if g.nodes[i].kind != Kind.Tooltip || (g.touch && !g.pointer.down) {
            continue
        }
        anchor := g.ids.get(g.nodes[i].anchor_id) or -1
        if anchor >= 0 && !g.nodes[anchor].hidden && !g.nodes[anchor].disabled && inside(g.nodes[anchor].box, g.pos) && inside(g.nodes[anchor].clip, g.pos) && (hit < 0 || hit == anchor || descendant(g, anchor, hit)) {
            hover = g.nodes[anchor].id
        }
    }
    if g.touch && !g.pointer.down {
        hover = 0
    }
    if g.hover_id != hover {
        g.hover_id = hover
        g.hot_since = g.clock
    }
    for i in 1..g.nodes.len {
        if g.nodes[i].kind != Kind.Tooltip {
            continue
        }
        anchor := g.ids.get(g.nodes[i].anchor_id) or -1
        on := anchor >= 0 && !g.nodes[anchor].disabled && !g.nodes[anchor].hidden && hover == g.nodes[i].anchor_id
        elapsed := g.clock - g.hot_since
        g.nodes[i].hidden = !on || elapsed < f64(g.nodes[i].value)
        if on && g.nodes[i].hidden {
            g.pending = true
        }
        if on && !g.nodes[i].hidden && g.pointer.down && g.clock - g.pressed_at >= 0.4 {
            g.held_hint = g.nodes[i].anchor_id
        }
    }
    if g.active != 0 && g.pointer.down {
        if at := g.ids.get(g.active) {
            if g.nodes[at].kind == Kind.Slot && g.nodes[at].payload != 0 {
                if g.clock - g.pressed_at < 0.4 {
                    g.pending = true
                }
                else if !g.hold_notified {
                    g.hold_notified = true
                    g.pending = true
                }
            }
        }
    }
}

pub fun dropdown(g: *Context, id: u64, entries: &list[Option], state: &Dropdown, style: &Style = {width: {kind: Sizing.Grow, value: 1}}, rows: int = 6) -> void or string {
    if rows < 1 || rows > 1000 {
        return fail "gui.dropdown: rows от 1 до 1000"
    }
    caption: &string = "—"
    if state.selected >= 0 && state.selected < entries.len {
        caption = entries[state.selected].text
    }
    s := style
    s.clip = true
    add(*g, id, Kind.Dropdown, caption, s, value: state.open ? f32(1) : f32(0))?
    root := g.nodes.len - 1
    g.nodes[root].integer = state.selected
    g.nodes[root].scroll = state.scroll
    if g.nodes[root].disabled {
        g.nodes[root].value = 0
        return ok
    }
    if !state.open {
        return ok
    }
    height := g.palette.menu_height > 0 ? g.palette.menu_height : g.palette.button_height
    visible_rows := math.min(rows, math.max(entries.len, 1))
    popup(*g, part(id, 2), id, {height: px(height * f32(visible_rows) + g.palette.menu_gap * f32(visible_rows - 1) + 4), padding: 2, gap: g.palette.menu_gap}, scroll: state.scroll)?
    at := g.nodes.len - 1
    g.nodes[at].owner_id = id
    g.nodes[at].match_anchor = true
    return options(*g, id, entries, state.selected, Kind.ListItem, height)
}

pub fun dropdown_value(g: *Context, id: u64) -> Dropdown? {
    if !g.ready {
        return none
    }
    if at := g.ids.get(id) {
        if g.nodes[at].kind != Kind.Dropdown {
            return none
        }
        offset := g.nodes[at].scroll
        if panel := g.ids.get(part(id, 2)) {
            offset = g.nodes[panel].scroll
        }
        return {selected: g.nodes[at].integer, open: g.nodes[at].value > 0, scroll: offset}
    }
    return none
}

fun finish_dropdown(g: *Context, group, chosen: int) {
    if g.nodes[group].kind != Kind.Dropdown {
        return
    }
    g.nodes[group].integer = g.nodes[chosen].choice_index
    g.nodes[group].text_at = g.nodes[chosen].text_at
    g.nodes[group].text_len = g.nodes[chosen].text_len
    g.nodes[group].value = 0
    g.focus = g.nodes[group].id
    g.menu_focus = 0
    if popup := g.ids.get(part(g.nodes[group].id, 2)) {
        hide_tree(*g, popup)
    }
    g.pending = true
}

file fun integer_text(text: *string, value: int) {
    text.clear()
    text.push("{value}")
}

pub fun stepper(g: *Context, id: u64, value, low, high: int, step: int = 1, style: &Style = {gap: 4}) -> void or string {
    if low > high || step <= 0 {
        return fail "gui.stepper: low <= high, step > 0"
    }
    row(*g, id, style)?
    root := g.nodes.len - 1
    current := math.clamp(value, low, high)
    g.nodes[root].integer = current
    g.nodes[root].low = low
    g.nodes[root].high = high
    g.nodes[root].step = step
    signs: int[2] = {-1, 1}
    for sign in &signs {
        if sign > 0 {
            label(*g, part(id, 4), "", {width: px(g.palette.button_height * 2), height: px(g.palette.button_height)})?
            index := g.nodes.len - 1
            integer_text(*g.labels[index], current)
            if g.labels[index].len > g.text_limit - g.text_used {
                return fail "gui: превышена подготовленная ёмкость текста"
            }
            g.nodes[index].text_len = g.labels[index].len
            g.text_used += g.labels[index].len
        }
        add(*g, part(id, sign < 0 ? u64(3) : u64(5)), Kind.StepButton, sign < 0 ? "−" : "+", {width: px(g.palette.button_height), height: px(g.palette.button_height), disabled: sign < 0 ? current <= low : current >= high})?
        at := g.nodes.len - 1
        g.nodes[at].owner_id = id
        g.nodes[at].choice_index = sign
    }
    return end(*g)
}

pub fun stepped(g: *Context, id: u64) -> int? {
    if !g.ready {
        return none
    }
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Step {
            return event.index
        }
    }
    return none
}

fun step_value(g: *Context, index: int) {
    owner := g.ids.get(g.nodes[index].owner_id) or -1
    if owner < 0 || g.nodes[index].disabled {
        return
    }
    n := g.nodes[owner]
    value := n.integer
    // Unsigned distance covers MIN..MAX without overflowing a signed subtraction.
    if g.nodes[index].choice_index > 0 {
        distance := n.high -% value
        value = distance >= 0 && distance < n.step ? n.high : value + n.step
    }
    else {
        distance := value -% n.low
        value = distance >= 0 && distance < n.step ? n.low : value - n.step
    }
    if value == n.integer {
        return
    }
    g.nodes[owner].integer = value
    if label := g.ids.get(part(n.id, 4)) {
        integer_text(*g.labels[g.nodes[label].text_at], value)
    }
    children: int[2] = {g.ids[part(n.id, 3)], g.ids[part(n.id, 5)]}
    for child in &children {
        g.nodes[child].disabled = n.disabled || (g.nodes[child].choice_index < 0 ? value <= n.low : value >= n.high)
    }
    for event in *g.events {
        if event.id == n.id && event.kind == EventKind.Step {
            event.index = value
            return
        }
    }
    g.events.push({id: n.id, kind: EventKind.Step, index: value})
}

pub fun slot(g: *Context, id: u64, payload: u64 = 0, texture: &render.Texture = {}, caption: &string = "", group: u64 = 0, accept: bool = true, style: &Style = {width: {kind: Sizing.Fixed, value: 48}, height: {kind: Sizing.Fixed, value: 48}, clip: true}, selected: bool = false, count: int = 0, edge: &vec4? = none) -> void or string {
    if count < 0 {
        return fail "gui.slot: count должен быть неотрицательным"
    }
    if color := edge {
        if !valid_color(color) {
            return fail "gui.slot: неверная рамка"
        }
    }
    add(*g, id, Kind.Slot, caption, style, texture: texture)?
    at := g.nodes.len - 1
    g.nodes[at].payload = payload
    g.nodes[at].group = group
    g.nodes[at].accept = accept
    g.nodes[at].selected = selected
    g.nodes[at].slot_count = count
    g.nodes[at].edge = edge
    if count > 0 {
        integer_text(*g.details[at], count)
        if g.details[at].len > g.text_limit - g.text_used {
            return fail "gui.slot: превышена ёмкость текста"
        }
        g.nodes[at].detail_len = g.details[at].len
        g.text_used += g.details[at].len
    }
    return ok
}

pub fun dropped(g: *Context, id: u64) -> Drop? {
    if !g.ready {
        return none
    }
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Drop {
            return {source: event.source, payload: event.payload}
        }
    }
    return none
}

pub fun holding(g: *Context) -> u64? {
    if g.active == 0 || g.dragged != 0 || g.clock - g.pressed_at < 0.4 {
        return none
    }
    if at := g.ids.get(g.active) {
        if g.nodes[at].kind == Kind.Slot && g.nodes[at].payload != 0 {
            return g.active
        }
    }
    return none
}

fun paint_drag(g: &Context, c: *shape.Canvas, face: &font.Face, atlas: &render.Texture) -> void or string {
    at := g.ids.get(g.dragged) or -1
    if at < 0 {
        return ok
    }
    n := g.nodes[at]
    box := n.box
    box.x = g.pos.x - box.w / 2
    box.y = g.pos.y - box.h / 2
    shape.save(*c)
    defer _ = shape.restore(*c)
    if n.style.effect.kind != render.EffectKind.None {
        shape.effect_data(*c, n.style.effect)?
    }
    shape.clip(*c, {0, 0, g.width * g.scale, g.height * g.scale})
    shape.rect(*c, box, {0.2, 0.4, 0.6, 0.5})
    if n.texture != (render.Texture{}) {
        tint := n.style.tint or vec4{1, 1, 1, 1}
        tint.a *= 0.75
        shape.image(*c, n.texture, box, {0, 0, 1, 1}, tint)
    }
    if n.text_len > 0 {
        font.text(*c, face, atlas, {box.x + 4, box.y + 4}, g.labels[n.text_at], text_height(g, n), g.palette.text)?
    }
    return ok
}

fun focus_dropdown(g: *Context, id: u64, modal: int = -1) {
    owner := g.ids.get(id) or -1
    if owner < 0 || g.nodes[owner].disabled || g.nodes[owner].hidden || (modal >= 0 && !descendant(g, owner, modal)) {
        g.menu_focus = 0
        return
    }
    first := -1
    chosen := -1
    for i in 1..g.nodes.len {
        if g.nodes[i].choice_group != id || g.nodes[i].disabled || g.nodes[i].hidden {
            continue
        }
        if first < 0 {
            first = i
        }
        if g.nodes[i].choice_index == g.nodes[owner].integer {
            chosen = i
        }
    }
    next := chosen >= 0 ? chosen : first
    if next >= 0 {
        g.focus = g.nodes[next].id
        g.menu_focus = 0
        reveal_focus(*g, true)
    }
}

// Positioned container without a title bar. Style.dismiss opts into outside
// press/Escape dismissal, reported by closed/outside_clicked after finish.
pub fun panel(g: *Context, id: u64, rect: &viewport.Rect, style: &Style = {}) -> void or string {
    if !(math.abs(rect.x) < 1e8 && math.abs(rect.y) < 1e8 && rect.w >= 0 && rect.w < 1e8 && rect.h >= 0 && rect.h < 1e8) {
        return fail "gui.panel: неверный прямоугольник"
    }
    s := style
    if rect.w > 0 {
        s.width = px(rect.w)
    }
    if rect.h > 0 {
        s.height = px(rect.h)
    }
    add(*g, id, Kind.Box, "", s)?
    at := g.nodes.len - 1
    g.nodes[at].floating = true
    g.nodes[at].anchor = {rect.x, rect.y}
    parent := g.nodes[at].parent
    g.nodes[at].layer = (g.nodes[parent].layer / (g.limit + 1)) * (g.limit + 1) + at
    return ok
}

// Offsets point inward from a screen corner; Center uses a signed offset.
// Screen and size are in the same logical UI units as bounds().
pub fun anchored_panel(g: *Context, id: u64, anchor: &Anchor, size: &vec2, offset: &vec2 = {}, style: &Style = {}) -> void or string {
    if int(anchor) > int(Anchor.Bottom) || !(math.abs(offset.x) < 1e8 && math.abs(offset.y) < 1e8) {
        return fail "gui.anchored_panel: неверный якорь или отступ"
    }
    panel(*g, id, {0, 0, size.x, size.y}, style)?
    index := g.nodes.len - 1
    g.nodes[index].screen_anchored = true
    g.nodes[index].screen_anchor = anchor
    g.nodes[index].anchor = offset
    return ok
}
