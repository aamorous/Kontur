package matchui

import "std:math"
import "input"
import "shape"
import "viewport"
import "matchlink"
import "chimes"
import hud "gamehud"
import pad "touchlayout"

// A layout lives on the device, outside both the competitive profile
// and the game's loadout slots. Landscape and portrait keep separate edits.
pub struct TouchLayout {
    pub deck: pad.Deck
    pub pattern: pad.Pattern
    pub editing: bool
    pub fixed: bool
    normal, portrait: pad.Pattern
    area: pad.Area
    captions, options: list[string]
    label: string
    saved, draft: pad.Saved
    active, mode: int
    loaded, moving, rejected, mirrored, blocked: bool
    grab: vec2
}

pub fun set_layout(c: *Client, normal, portrait: &pad.Pattern, names: &list[string], label: string = "", options: &list[string] = {}) {
    assert(normal.count == portrait.count && normal.count == names.len && names.len <= pad.MAX && names.len > 0)
    assert(normal.stick == portrait.stick && normal.stick >= 0 && normal.stick < names.len)
    c.layout = {normal: normal, portrait: portrait, captions: names.clone(), label: label, options: options.clone()}
    sync_layout(*c)
}

pub fun preference(l: &TouchLayout) -> int = l.saved.choice

fun refresh(l: *TouchLayout) {
    l.deck = pad.arrange(l.area, l.pattern, l.editing ? l.draft.modes[l.mode] : l.saved.modes[l.mode])
}

fun sync_layout(c: *Client) {
    if c.layout.normal.count == 0 {
        return
    }
    d := &c.ui
    area := pad.Area{d.left, d.top, d.right, d.bottom, d.portrait}
    mirrored := c.link.game == 1 && c.prefs.lefty
    first := !c.layout.loaded && c.link.ready
    if first {
        c.layout.saved = pad.decode(matchlink.app_data(c.link, matchlink.DataSlot.Controls), c.layout.normal.count)
        if c.layout.saved.choice < 0 || c.layout.saved.choice >= c.layout.options.len {
            c.layout.saved.choice = 0
        }
        c.layout.loaded = true
        if c.layout.editing {
            c.layout.draft = c.layout.saved
        }
    }
    if c.link.game == 2 {
        c.layout.saved.fixed = !c.prefs.touch_override
    }
    c.layout.fixed = c.layout.saved.fixed
    if !first && c.layout.pattern.count > 0 && c.layout.area == area && c.layout.mirrored == mirrored {
        return
    }
    c.layout.mode = d.portrait ? 1 : 0
    c.layout.area, c.layout.mirrored = area, mirrored
    // A touch held over a rotation belongs to the old coordinate system.
    c.layout.blocked = c.layout.blocked || c.layout.moving
    c.layout.moving, c.layout.rejected = false, false
    c.layout.pattern = d.portrait ? c.layout.portrait : c.layout.normal
    if mirrored {
        for key in *c.layout.pattern.keys {
            key.left = !key.left
        }
    }
    refresh(*c.layout)
}

fun discard_layout(c: *Client) {
    if c.layout.editing {
        c.layout.editing, c.layout.moving, c.layout.rejected = false, false, false
        refresh(*c.layout)
    }
}

fun begin_layout(c: *Client) {
    c.layout.editing, c.layout.moving, c.layout.rejected, c.layout.blocked = true, false, false, false
    c.layout.active, c.layout.draft = 0, c.layout.saved
    c.ui.clicked = false
    play(c, chimes.Cue.Tap)
}

fun apply_layout(c: *Client) {
    c.layout.saved = c.layout.draft
    c.layout.fixed = c.layout.saved.fixed
    if c.link.game == 2 && c.prefs.touch_override == c.layout.fixed {
        c.prefs.touch_override = !c.layout.fixed
        save(*c)
    }
    store_layout(*c)
    discard_layout(*c)
}

fun store_layout(c: *Client) {
    bytes := pad.encode(c.layout.saved, c.layout.pattern.count)
    if !matchlink.save_app_data(*c.link, &bytes, matchlink.DataSlot.Controls) {
        warn(*c, "Настройки управления сохранятся до выхода")
    }
}

pub fun layout_button(d: &hud.Display) -> viewport.Rect = {d.right - 148, d.top, 148, 45}

fun save_button(d: &hud.Display) -> viewport.Rect = {d.right - 116, d.top, 116, 45}

fun reset_button(d: &hud.Display) -> viewport.Rect = {d.right - 228, d.top, 103, 45}

fun size_button(d: &hud.Display, side: int) -> viewport.Rect = {d.right - 174 + f32(side) * 122, d.top + 57, 52, 43}

fun toggle_button(d: &hud.Display) -> viewport.Rect = {d.left, d.top + 57, math.min(f32(334), d.right - d.left - 189), 43}

fun size_step(l: &TouchLayout) -> int = l.deck.fallback ? 0 : l.draft.modes[l.mode].values[l.active].step

fun adjust_layout(c: *Client, state: &input.State, back: bool) {
    d := &c.ui
    // A secondary release can otherwise be reported as a click on Save
    // while the first contact is still moving a button. Wait for all up.
    if !d.back {
        if state.pointer.canceled || state.suspended || state.touches.len > 1 {
            c.layout.moving, c.layout.blocked = false, true
            return
        }
        if c.layout.blocked {
            c.layout.blocked = state.pointer.down || state.touches.len > 0
            if c.layout.blocked || state.pointer.released {
                return
            }
        }
    }
    if back || hud.tap(d, save_button(d)) {
        if back {
            discard_layout(*c)
        } else {
            apply_layout(*c)
        }
        c.ui.clicked, c.ui.back = false, false
        play(c, chimes.Cue.Tap)
        return
    }
    if hud.tap(d, reset_button(d)) {
        c.layout.draft.modes[c.layout.mode] = {}
        c.layout.active, c.layout.moving, c.layout.rejected = 0, false, false
        refresh(*c.layout)
        play(c, chimes.Cue.Tap)
        return
    }
    id := c.layout.active
    mode := c.layout.mode
    step := size_step(c.layout)
    if id == c.layout.pattern.stick && hud.tap(d, toggle_button(d)) {
        c.layout.draft.fixed = !c.layout.draft.fixed
        play(c, chimes.Cue.Tap)
        return
    }
    for i in 0..2 {
        if hud.tap(d, size_button(d, i)) {
            l := &c.layout
            desired := math.clamp(step + i * 2 - 1, pad.MIN_STEP, pad.MAX_STEP)
            c.layout.rejected = !pad.change(*c.layout.draft.modes[mode], l.area, l.pattern, id, l.deck.keys[id].p, desired)
            refresh(*c.layout)
            play(c, chimes.Cue.Tap)
            return
        }
    }
    if state.pointer.pressed {
        pick := pad.hit(c.layout.deck, d.start)
        c.layout.moving, c.layout.rejected = pick >= 0, false
        if pick >= 0 {
            c.layout.active = pick
            c.layout.grab = c.layout.deck.keys[pick].p - d.start
        }
    }
    if c.layout.moving && (state.pointer.down || state.pointer.released) {
        pos := (state.release_pos or state.pos) / d.scale + c.layout.grab
        k := c.layout.active
        l := &c.layout
        amount := size_step(l)
        c.layout.rejected = !pad.change(*c.layout.draft.modes[mode], l.area, l.pattern, k, pos, amount)
        refresh(*c.layout)
    }
    if state.pointer.released || !state.pointer.down {
        c.layout.moving = false
    }
}

pub fun layout_backdrop(c: *shape.Canvas, client: &Client) {
    d := &client.ui
    backdrop(*c, d, 0.72)
    area := client.layout.area
    y := area.top + math.max(client.layout.pattern.header, area.portrait ? f32(164) : f32(127))
    h := area.bottom - y
    // Short tick marks outline the usable space without obscuring the icons.
    for sx in &f32[2] {
        -1, 1
    } {
        for sy in &f32[2] {
            -1, 1
        } {
            p := vec2{sx < 0 ? d.right : d.left, sy < 0 ? d.bottom : y}
            shape.line_aa(*c, p, p + vec2{sx * 14, 0}, 1.5, hud.FAINT)
            shape.line_aa(*c, p, p + vec2{0, sy * 14}, 1.5, hud.FAINT)
        }
    }
    x := (area.left + area.right) * 0.5
    for j in 0..12 {
        edge := y + h * (0.021 + f32(j) / 12)
        shape.line_aa(*c, {x, edge}, {x, edge + 5}, 1, hud.alpha(hud.WHITE, 0.16))
    }
    selected := &client.layout.deck.keys[client.layout.active]
    shape.circle_gradient(*c, selected.p, selected.r + 28, hud.alpha(d.accent, 0.47), hud.alpha(d.accent, 0), 44)
}

fun layout_overlay(c: *shape.Canvas, client: &Client) -> void or string {
    d := &client.ui
    l := &client.layout
    id := l.active
    p := l.deck.keys[id].p
    radius := l.deck.keys[id].r + 5
    tint := l.rejected ? hud.RED : d.accent
    for j in 0..4 {
        a := f32(j) * 90
        shape.ring(*c, p, radius, radius + 2.6, a + 14, a + 76, tint, 15)
    }
    hud.plate(*c, hud.back_box(d), hud.alpha(hud.INK, 0.86))
    hud.arrow(*c, hud.center(hud.back_box(d)), 13, -1)
    hud.text(*c, d, {d.left + 67, d.top + 22}, "Раскладка", 24, hud.WHITE, 0, false, d.right - d.left - 308)?
    hud.button(*c, d, reset_button(d), "Сброс")?
    hud.button(*c, d, save_button(d), "Готово", true, size: 21, display: false)?
    action := toggle_button(d)
    if id == l.pattern.stick {
        hud.button(*c, d, action, l.draft.fixed ? "Джойстик закреплён" : "Плавающий джойстик", selected: true)?
    } else {
        hud.text(*c, d, {d.left + 3, d.top + 79}, l.captions[id], 21, d.accent, 0, false, action.w)?
    }
    for i in 0..2 {
        rect := size_button(d, i)
        hud.plate(*c, rect, {0.073, 0.114, 0.144, 0.934}, 7)
        mid := hud.center(rect)
        shape.rect(*c, hud.box(mid, 18, 2.3), hud.WHITE)
        if i == 1 {
            shape.rect(*c, hud.box(mid, 2.3, 18), hud.WHITE)
        }
    }
    percent := 100 + size_step(l) * 5
    hud.text(*c, d, {d.right - 87, d.top + 78}, "{percent}%", 20, hud.WHITE, 0.5, false, 64)?
    hint := l.rejected ? "Кнопки перекрываются" : l.deck.fallback ? "Для этого экрана включена стандартная схема" : id == l.pattern.stick ? "Нажмите на название для смены режима" : "Тяните значок или меняйте размер кнопками − и +"
    at := d.portrait ? vec2{d.w * 0.5, d.top + 142} : vec2{ (d.left + d.right) * 0.5, d.top + 78}
    hud.text(*c, d, at, hint, 17, l.rejected ? hud.RED : hud.MUTED, 0.5, limit: d.portrait ? d.right - d.left - 12 : d.right - d.left - 527)?
    return ok
}
