// Composite controls keep explicit stable IDs; no hidden address-based state.
package gui

pub struct Option {
    pub id: u64
    pub text: string
    pub disabled: bool
}

pub fun checkbox(g: *Context, id: u64, text: &string, on: bool, style: &Style = {}) -> void or string {
    return add(*g, id, Kind.Checkbox, text, style, value: on ? f32(1) : f32(0))
}

fun options(g: *Context, id: u64, entries: &list[Option], selected: int, kind: &Kind, row_height: f32 = 0) -> void or string {
    for i, option in &entries {
        style: Style = {width: grow(), disabled: option.disabled, padding: kind == Kind.ListItem ? g.palette.padding : f32(0)}
        if kind == Kind.ListItem {
            style.height = px(row_height > 0 ? row_height : g.palette.button_height)
        }
        add(*g, option.id, kind, option.text, style, value: i == selected ? f32(1) : f32(0))?
        at := g.nodes.len - 1
        g.nodes[at].choice_group = id
        g.nodes[at].choice_index = i
    }
    return end(*g)
}

pub fun tabs(g: *Context, id: u64, entries: &list[Option], selected: int, style: &Style = {width: {kind: Sizing.Grow, value: 1}, gap: 4}) -> void or string {
    row(*g, id, style)?
    return options(*g, id, entries, selected, Kind.Tab)
}

pub fun radio(g: *Context, id: u64, entries: &list[Option], selected: int, style: &Style = {width: {kind: Sizing.Grow, value: 1}, gap: 2}) -> void or string {
    column(*g, id, style)?
    return options(*g, id, entries, selected, Kind.Radio)
}

pub fun list(g: *Context, id: u64, entries: &list[Option], selected: int, offset: &vec2, style: &Style) -> void or string {
    scroll(*g, id, offset, style)?
    return options(*g, id, entries, selected, Kind.ListItem)
}

pub fun selected(g: *Context, id: u64) -> int? {
    for event in &g.events {
        if event.id == id && event.kind == EventKind.Selection {
            return event.index
        }
    }
    return none
}

pub fun checked(g: *Context, id: u64) -> bool? {
    if !clicked(*g, id) {
        return none
    }
    if index := g.ids.get(id) {
        if g.nodes[index].kind == Kind.Toggle || g.nodes[index].kind == Kind.Checkbox {
            return g.nodes[index].value > 0
        }
    }
    return none
}

file fun choose(g: *Context, index: int) {
    node := g.nodes[index]
    if node.choice_group == 0 {
        return
    }
    if node.value > 0 {
        if group := g.ids.get(node.choice_group) {
            finish_dropdown(*g, group, index)
        }
        return
    }
    for item in *g.nodes {
        if item.choice_group == node.choice_group {
            item.value = item.choice_index == node.choice_index ? f32(1) : f32(0)
        }
    }
    if group := g.ids.get(node.choice_group) {
        finish_dropdown(*g, group, index)
    }
    for event in *g.events {
        if event.id == node.choice_group && event.kind == EventKind.Selection {
            event.index = node.choice_index
            return
        }
    }
    g.events.push({id: node.choice_group, kind: EventKind.Selection, index: node.choice_index})
}

fun activate(g: *Context, index: int) {
    id := g.nodes[index].id
    if g.nodes[index].kind == Kind.WindowClose {
        if owner := g.ids.get(g.nodes[index].owner_id) {
            g.events.push({id: g.nodes[owner].id, kind: EventKind.Close})
            hide_tree(*g, owner)
            g.pending = true
        }
        return
    }

    for event in &g.events {
        if event.id == id && event.kind == EventKind.Click {
            return
        }
    }
    g.events.push({id: id, kind: EventKind.Click})
    if g.nodes[index].kind == Kind.Dropdown {
        g.nodes[index].value = 1 - g.nodes[index].value
        g.pending = true
        if g.nodes[index].value > 0 {
            g.menu_focus = id
        } else {
            g.menu_focus = 0
        }
        if g.nodes[index].value == 0 {
            if panel := g.ids.get(part(id, 2)) {
                hide_tree(*g, panel)
            }
        }
    }
    if g.nodes[index].kind == Kind.StepButton {
        step_value(*g, index)
    }
    if g.nodes[index].kind == Kind.Toggle || g.nodes[index].kind == Kind.Checkbox {
        g.nodes[index].value = 1 - g.nodes[index].value
    }
    choose(*g, index)
}

fun navigate_choices(g: *Context) {
    focused := g.ids.get(g.focus) or -1
    if focused < 0 || g.nodes[focused].choice_group == 0 {
        return
    }
    group := g.ids.get(g.nodes[focused].choice_group) or -1
    if group < 0 {
        return
    }
    direction := g.nodes[group].axis == Axis.Row ? g.navigation[0] : g.navigation[1]
    if direction == 0 {
        return
    }
    first, last, previous, next := -1, -1, -1, -1
    for i in 1..g.nodes.len {
        if g.nodes[i].choice_group != g.nodes[focused].choice_group || g.nodes[i].disabled || g.nodes[i].hidden {
            continue
        }
        if first < 0 {
            first = i
        }
        last = i
        if i < focused {
            previous = i
        }
        if i > focused && next < 0 {
            next = i
        }
    }
    at := direction < 0 ? (previous >= 0 ? previous : last) : (next >= 0 ? next : first)
    if at < 0 {
        return
    }
    g.focus = g.nodes[at].id
    if g.nodes[group].kind != Kind.Dropdown {
        choose(*g, at)
    }
}

// Work from the inner viewport outwards. A clipped/hidden inner scroll still
// uses its own box; ancestors then reveal that viewport without losing its row.
fun reveal_focus(g: *Context, force: bool = false) {
    if !force && !g.tab && g.navigation == int[2] {} {
        return
    }
    focused := g.ids.get(g.focus) or -1
    if focused < 0 {
        return
    }
    parent := g.nodes[focused].parent
    for parent >= 0 {
        if scroll_kind(g.nodes[parent].kind) {
            box := g.nodes[focused].box
            view := g.nodes[parent].box
            offset := g.nodes[parent].scroll
            if box.w > view.w || box.x < view.x {
                offset.x += box.x - view.x
            }
            else if box.x + box.w > view.x + view.w {
                offset.x += box.x + box.w - view.x - view.w
            }
            if box.h > view.h || box.y < view.y {
                offset.y += box.y - view.y
            }
            else if box.y + box.h > view.y + view.h {
                offset.y += box.y + box.h - view.y - view.h
            }
            set_scroll(*g, parent, offset)
        }
        parent = g.nodes[parent].parent
    }
}
