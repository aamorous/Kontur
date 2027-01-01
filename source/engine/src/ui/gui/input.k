package gui

import "std:math"
import "viewport"

fun inside(box: &viewport.Rect, point: &vec2) -> bool {
    return box.w > 0 && box.h > 0 && point.x >= box.x && point.y >= box.y && point.x < box.x + box.w && point.y < box.y + box.h
}

fun descendant(g: &Context, index, ancestor: int) -> bool {
    at := index
    for at >= 0 {
        if at == ancestor {
            return true
        }
        at = g.nodes[at].parent
    }
    return false
}

fun focusable(kind: &Kind) -> bool {
    return kind == Kind.Button || kind == Kind.Toggle || kind == Kind.Checkbox || kind == Kind.Radio || kind == Kind.Tab || kind == Kind.ListItem || kind == Kind.Slider || kind == Kind.Dropdown || kind == Kind.StepButton || kind == Kind.WindowClose || kind == Kind.Slot || kind == Kind.TextField
}

fun target(g: *Context, point: &vec2, modal: int, only_scroll: bool = false) -> int {
    for back in 0..g.paint_order.len {
        index := g.paint_order[g.paint_order.len - 1 - back]
        node := g.nodes[index]
        allowed := !node.disabled && !node.hidden && !passthrough(*g, index) && (modal < 0 || descendant(g, index, modal))
        captures := only_scroll ? scroll_kind(node.kind) && (node.content.x > node.box.w || node.content.y > node.box.h) : focusable(node.kind) || node.style.capture || scroll_kind(node.kind) || node.kind == Kind.Modal
        if allowed && captures && inside(node.box, point) && inside(node.clip, point) {
            return index
        }
    }
    return -1
}

fun set_scroll(g: *Context, index: int, offset: &vec2) {
    node := g.nodes[index]
    next: vec2 = {math.clamp(offset.x, f32(0), math.max(node.content.x - node.box.w, f32(0))), math.clamp(offset.y, f32(0), math.max(node.content.y - node.box.h, f32(0)))}
    if next == node.scroll {
        return
    }
    g.nodes[index].scroll = next
    found := false
    for event in *g.events {
        if event.id == node.id && event.kind == EventKind.Scroll {
            event.offset = next
            found = true
            break
        }
    }
    if !found {
        g.events.push({id: node.id, kind: EventKind.Scroll, offset: next})
    }
    inherited := node.parent >= 0 ? g.nodes[node.parent].clip : viewport.Rect{0, 0, g.width, g.height}
    arrange(*g, index, node.box, inherited)
}

fun interact(g: *Context) {
    modal := -1
    for index in 1..g.nodes.len {
        if g.nodes[index].kind == Kind.Modal && !g.nodes[index].hidden {
            modal = index
        }
    }
    consumed := g.dismiss_capture
    if consumed {
        g.pointer.pressed = false
        g.pointer.released = false
    }
    // Open popups dismiss before hit testing; the dismissing press cannot
    // activate an unrelated widget underneath the overlay.
    for back in 0..g.paint_order.len {
        index := g.paint_order[g.paint_order.len - 1 - back]
        dismissible := g.nodes[index].kind == Kind.Popup || (g.nodes[index].style.dismiss && g.nodes[index].floating)
        if !dismissible || g.nodes[index].disabled || g.nodes[index].hidden || (modal >= 0 && !descendant(g, index, modal)) {
            continue
        }
        anchor := g.ids.get(g.nodes[index].anchor_id) or -1
        over_anchor := anchor >= 0 && inside(g.nodes[anchor].box, g.press_pos)
        if g.escape || (g.pointer.pressed && !inside(g.nodes[index].box, g.press_pos) && !over_anchor) {
            if g.pointer.pressed && !inside(g.nodes[index].box, g.press_pos) && !over_anchor {
                g.events.push({id: g.nodes[index].id, kind: EventKind.Outside})
            }
            close_popup(*g, index)
            g.active = 0
            g.dragged = 0
            if g.pointer.pressed {
                consumed = true
                g.dismiss_capture = g.pointer.down
            }
            g.pointer.pressed = false
            g.pointer.released = false
        }
        break
    }
    // Drop capture/focus when the keyed element disappears, is disabled, or
    // is covered by a modal declared this frame.
    active := g.ids.get(g.active) or -1
    focused := g.ids.get(g.focus) or -1
    if active < 0 || g.nodes[active].disabled || g.nodes[active].hidden || (modal >= 0 && !descendant(g, active, modal)) {
        g.active = 0
    }
    if focused < 0 || g.nodes[focused].disabled || g.nodes[focused].hidden || (modal >= 0 && !descendant(g, focused, modal)) {
        g.focus = 0
    }
    if g.wheel != vec2 {} {
        hit := target(*g, (g.pos).clone(), modal, true)
        if hit >= 0 {
            set_scroll(*g, hit, g.nodes[hit].scroll - g.wheel * 24)
        }
    }
    if g.dragged != 0 {
        source := g.ids.get(g.dragged) or -1
        if source < 0 || g.nodes[source].disabled || g.nodes[source].hidden || g.nodes[source].payload != g.drag_payload || (modal >= 0 && !descendant(g, source, modal)) {
            g.dragged = 0
        }
    }
    hit := target(*g, (g.pos).clone(), modal)
    g.hot = hit >= 0 && !(g.touch && !g.pointer.down) ? g.nodes[hit].id : u64(0)
    captured := g.gesture_owned || g.active != 0 || g.dragging != 0 || g.dragged != 0
    if g.pointer.pressed {
        g.pressed_at = g.clock
        g.held_hint = 0
        g.cancel_click = false
        g.repeat_id = 0
        g.dragged = 0
        g.hold_notified = false

        pressed := target(*g, (g.press_pos).clone(), modal)
        g.active = pressed >= 0 && focusable(g.nodes[pressed].kind) ? g.nodes[pressed].id : u64(0)
        retain_typing := sticky_focus(g) && !(pressed >= 0 && g.nodes[pressed].kind == Kind.TextField)
        if g.active != 0 && !retain_typing {
            g.focus = g.active
        } else if !retain_typing && !(pressed >= 0 && g.nodes[pressed].kind == Kind.Popup && g.nodes[pressed].owner_id != 0) {
            // A disabled menu row falls through to its popup; keep keyboard focus.
            g.focus = 0
        }
        candidate := target(*g, (g.press_pos).clone(), modal, true)
        g.scroll_candidate = candidate >= 0 ? g.nodes[candidate].id : u64(0)
        g.scroll_start = candidate >= 0 ? g.nodes[candidate].scroll : vec2{}
        g.dragging = 0
        captured = pressed >= 0
        g.gesture_owned = captured
        if pressed >= 0 && g.nodes[pressed].kind == Kind.Window && g.press_pos.y < g.nodes[pressed].box.y + g.nodes[pressed].header {
            g.active = g.nodes[pressed].id
            g.window_start = {g.nodes[pressed].box.x, g.nodes[pressed].box.y}
        }
        if pressed >= 0 && g.nodes[pressed].kind == Kind.Slot {
            g.drag_payload = g.nodes[pressed].payload
            g.drag_group = g.nodes[pressed].group
        }
        if pressed >= 0 && g.nodes[pressed].kind == Kind.StepButton {
            activate(*g, pressed)
            g.repeat_id = g.nodes[pressed].id
            g.repeat_at = g.clock + 0.45
        }
    }
    slop := g.touch && g.touch_slop > 0 ? g.touch_slop : f32(4)
    if (g.pointer.down || g.pointer.released) && math.length(g.pos - g.press_pos) > slop {
        g.cancel_click = true
    }
    if g.active != 0 && (g.pointer.down || g.pointer.released) {
        if at := g.ids.get(g.active) {
            if g.nodes[at].kind == Kind.Window {
                offset := g.window_start + g.pos - g.press_pos
                box := g.nodes[at].box
                box.x = math.clamp(offset.x, f32(0), math.max(g.width - box.w, f32(0)))
                box.y = math.clamp(offset.y, f32(0), math.max(g.height - box.h, f32(0)))
                if vec2 {
                    box.x, box.y
                } != vec2{g.nodes[at].box.x, g.nodes[at].box.y} {
                    g.nodes[at].anchor = {box.x, box.y}
                    arrange(*g, at, box, {0, 0, g.width, g.height})
                    g.events.push({id: g.active, kind: EventKind.Move, offset: {box.x, box.y}})
                }
            }
            if g.nodes[at].kind == Kind.Slot && g.nodes[at].payload != 0 && g.nodes[at].payload == g.drag_payload && g.cancel_click {
                g.dragged = g.active
                g.active = 0
                g.scroll_candidate = 0
            }
        }
    }
    if g.scroll_candidate != 0 && g.dragged == 0 && (g.pointer.down || g.pointer.released) {
        if index := g.ids.get(g.scroll_candidate) {
            delta := g.pos - g.press_pos
            candidate := g.nodes[index]
            motion: vec2 = {candidate.content.x > candidate.box.w ? delta.x : f32(0), candidate.content.y > candidate.box.h ? delta.y : f32(0)}
            active_index := g.ids.get(g.active) or -1
            slider_owns := active_index >= 0 && ((g.nodes[active_index].kind == Kind.Slider && math.abs(delta.x) >= math.abs(delta.y)) || g.nodes[active_index].kind == Kind.Window || (g.nodes[active_index].kind == Kind.TextField && (!g.touch || g.held_hint == g.nodes[active_index].id)))
            if !slider_owns && (g.dragging == g.scroll_candidate || math.length(motion) > slop) {
                g.dragging = g.scroll_candidate
                g.active = 0
                set_scroll(*g, index, g.scroll_start - delta)
                captured = true
            }
        }
    }
    if g.active != 0 {
        index := g.ids[g.active]
        if g.nodes[index].kind == Kind.Slider && (g.pointer.down || g.pointer.released) {
            box := g.nodes[index].box
            value := math.clamp((g.pos.x - box.x) / math.max(box.w, f32(0.00001)), f32(0), f32(1))
            if value != g.nodes[index].value {
                g.nodes[index].value = value
                g.events.push({id: g.active, kind: EventKind.Change, value: value})
            }
        }
        if g.nodes[index].kind == Kind.StepButton && g.pointer.down && g.repeat_id == g.active {
            if !inside(g.nodes[index].box, g.pos) || !inside(g.nodes[index].clip, g.pos) {
                g.repeat_id = 0
            }
            else if g.clock >= g.repeat_at && !g.nodes[index].disabled {
                step_value(*g, index)
                g.repeat_at += 0.07
            }
            g.pending = g.repeat_id != 0 && !g.nodes[index].disabled
        }
        if g.pointer.released && !g.cancel_click && g.held_hint != g.active && g.nodes[index].kind != Kind.StepButton && g.nodes[index].kind != Kind.Window && !(g.nodes[index].kind == Kind.Slot && g.clock - g.pressed_at >= 0.4) && inside(g.nodes[index].box, g.pos) && inside(g.nodes[index].clip, g.pos) {
            activate(*g, index)
        }
    }
    if g.dragged != 0 && g.pointer.released {
        from := g.ids.get(g.dragged) or -1
        to := target(*g, (g.pos).clone(), modal)
        if from >= 0 && to >= 0 && g.nodes[to].kind == Kind.Slot && g.nodes[to].accept && g.nodes[to].id != g.dragged && (g.nodes[to].group == 0 || g.nodes[to].group == g.drag_group) {
            g.events.push({id: g.nodes[to].id, kind: EventKind.Drop, source: g.dragged, payload: g.drag_payload})
        }
    }
    if g.pointer.released || (!g.pointer.down && !g.pointer.pressed) {
        g.active = 0
        g.dragging = 0
        g.scroll_candidate = 0
        g.dragged = 0
        g.repeat_id = 0
    }
    if !g.pointer.down && !g.pointer.pressed {
        g.dismiss_capture = false
    }
    keyboard(*g, modal)
    if g.escape && sticky_focus(g) {
        stop_typing(*g)
    }
    hit = target(*g, (g.pos).clone(), modal)
    g.hot = hit >= 0 && !(g.touch && !g.pointer.down) ? g.nodes[hit].id : u64(0)
    g.over = hit >= 0 || modal >= 0 || captured || consumed
    if !g.pointer.down && !g.pointer.pressed {
        g.gesture_owned = false
    }
}

// Resolve a pointer's new focus before this frame's keyboard actions. OS event
// batches can contain the click and its following arrow/Space together.
file fun keyboard(g: *Context, modal: int) {
    if g.menu_focus != 0 {
        focus_dropdown(*g, (g.menu_focus).clone(), modal)
    }
    focused := g.ids.get(g.focus) or -1
    if focused >= 0 && g.nodes[focused].kind == Kind.Dropdown && g.navigation[1] != 0 {
        if g.nodes[focused].value <= 0 {
            g.nodes[focused].value = 1
            g.menu_focus = g.focus
            g.pending = true
        }
        else {
            focus_dropdown(*g, (g.focus).clone(), modal)
        }
        g.navigation[1] = 0
    }
    if g.tab {
        next, previous, first, last := -1, -1, -1, -1
        for index in 1..g.nodes.len {
            if !g.nodes[index].disabled && !g.nodes[index].hidden && !passthrough(*g, index) && focusable(g.nodes[index].kind) && (modal < 0 || descendant(g, index, modal)) {
                if first < 0 {
                    first = index
                }
                last = index
                if focused >= 0 && index < focused {
                    previous = index
                }
                if (focused < 0 || index > focused) && next < 0 {
                    next = index
                }
            }
        }
        choice := g.backwards ? (previous >= 0 ? previous : last) : (next >= 0 ? next : first)
        g.focus = choice >= 0 ? g.nodes[choice].id : u64(0)
    }
    navigate_choices(*g)
    reveal_focus(*g)
    if (g.enter || g.space) && g.focus != 0 {
        if index := g.ids.get(g.focus) {
            if focusable(g.nodes[index].kind) && g.nodes[index].kind != Kind.Slider && g.nodes[index].kind != Kind.TextField {
                activate(*g, index)
            }
        }
    }
}
