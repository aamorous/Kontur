package gui

import "std:math"
import "textedit"
import "textinput"
import "viewport"
import "font"
import "shape"
import "engine:internal/render"

struct Field {
    state: textedit.State
    offset: f32
    readonly: bool
    max_bytes: int
}

pub fun text_field(g: *Context, id: u64, value: &string, placeholder: &string = "", style: &Style = {}, max_bytes: int = 4096, readonly: bool = false) -> void or string {
    if max_bytes > g.text_limit || !textedit.valid(value) || value.len > max_bytes {
        return fail "gui.text_field: неверный UTF-8 или превышена ёмкость"
    }
    // State is keyed by ID, so inserting or reordering other widgets keeps history.
    index := g.field_of.get(id) or -1
    if index < 0 {
        if g.fields.len >= g.limit {
            return fail "gui.text_field: превышена ёмкость состояний полей"
        }
        state := textedit.make(value, max_bytes)?
        index = g.fields.len
        g.fields.push({state: state, max_bytes: max_bytes})
        g.field_of[id] = index
    } else {
        if max_bytes != g.fields[index].max_bytes {
            return fail "gui.text_field: ёмкость уже созданного поля изменилась"
        }
        textedit.set(*g.fields[index].state, value)?
    }
    g.fields[index].readonly = readonly
    g.fields[index].state.changed = false
    g.fields[index].state.submitted = false
    s := style
    s.clip = true
    s.keep_typing = s.keep_typing || g.keep_next_requested
    g.keep_next_requested = false
    add(*g, id, Kind.TextField, placeholder, s)?
    g.nodes[g.nodes.len - 1].field = index
    if g.focus_next_requested && !g.nodes[g.nodes.len - 1].disabled {
        g.requested_focus = id
        g.focus_next_requested = false
    }
    return ok
}

// Copy into the caller's reusable buffer after finish; the return value means edit.
pub fun text_result(g: *Context, id: u64, out: *string) -> bool {
    if !g.ready {
        return false
    }
    if at := g.ids.get(id) {
        if g.nodes[at].kind == Kind.TextField {
            index := g.nodes[at].field
            if g.fields[index].state.changed {
                out.clear()
                out.push(g.fields[index].state.value)
                return true
            }
        }
    }
    return false
}

pub fun submitted(g: *Context, id: u64) -> bool {
    if !g.ready {
        return false
    }
    if at := g.ids.get(id) {
        if g.nodes[at].kind == Kind.TextField {
            return g.fields[g.nodes[at].field].state.submitted
        }
    }
    return false
}

pub fun typing(g: *Context) -> bool {
    if at := g.ids.get(g.focus) {
        return g.nodes[at].kind == Kind.TextField
    }
    return false
}

fun edit_fields(g: *Context, face: &font.Face) -> void or string {
    if g.pointer.pressed {
        g.text_capture = 0
    }
    modal := -1
    for index, n in &g.nodes {
        if n.kind == Kind.Modal && !n.hidden {
            modal = index
        }
    }
    textinput.begin(g.native)
    for index, n in &g.nodes {
        if n.kind == Kind.TextField && !n.disabled && !n.hidden && visible_node(g, n.id) && (modal < 0 || descendant(g, index, modal)) {
            textinput.field(g.native, n.field, n.box, n.clip, g.width, g.height, g.fields[n.field].state.value, g.fields[n.field].max_bytes, g.fields[n.field].readonly)
        }
    }
    textinput.end(g.native)
    result := textinput.poll(*g.native)
    native_index := -1
    if result.active {
        for index, n in &g.nodes {
            if n.kind == Kind.TextField && n.field == result.field && !n.disabled && !n.hidden && visible_node(g, n.id) && (modal < 0 || descendant(g, index, modal)) {
                native_index = n.field
                if (!g.pointer.pressed && g.text_capture == 0) || g.focus == n.id {
                    g.focus = n.id
                }
            }
        }
        if native_index >= 0 {
            if result.changed && !g.fields[native_index].readonly {
                switch e in textinput.apply(g.native, *g.fields[native_index].state) {
                case fail:

                    textinput.close(*g.native)
                    g.fields[native_index].state.changed = false
                    native_index = -1

                case ok:
                }
            } else {
                textinput.selection(g.native, *g.fields[native_index].state)
            }
            if native_index >= 0 {
                g.fields[native_index].state.submitted = result.submitted
            }
        }
        if result.closed && result.submitted && sticky_focus(g) && native_index >= 0 {
            textinput.focus(*g.native, native_index, g.fields[native_index].state, g.fields[native_index].readonly)
        }
        if result.closed && !(result.submitted && sticky_focus(g)) {
            if at := g.ids.get(g.focus) {
                if g.nodes[at].kind == Kind.TextField && g.nodes[at].field == result.field {
                    g.focus = 0
                }
            }
            textinput.close(*g.native)
        }
    }

    if at := g.ids.get(g.focus) {
        if g.nodes[at].kind == Kind.TextField {
            n := g.nodes[at]
            index := n.field
            inset := g.palette.padding + padding(n.style).x
            height := text_height(g, n)
            if g.touch && g.text_capture == n.id && g.pointer.released && g.cancel_click && g.held_hint != n.id {
                g.focus = 0
                g.text_capture = 0
                textinput.close(*g.native)
                return ok
            }
            if g.pointer.pressed && inside(n.box, g.press_pos) && inside(n.clip, g.press_pos) {
                g.text_capture = n.id
            }
            if (g.pointer.pressed && inside(n.box, g.press_pos) && inside(n.clip, g.press_pos)) || (g.text_capture == n.id && (!g.touch || g.held_hint == n.id) && (g.pointer.down || g.pointer.released)) {
                x := g.pos.x - n.box.x - inset + g.fields[index].offset
                caret := font.hit_x(face, g.fields[index].state.value, height, x)
                anchor := g.pointer.pressed && !g.backwards ? caret : g.fields[index].state.anchor
                textedit.set_selection(*g.fields[index].state, caret, anchor)
            }
            if native_index != index {
                selection := textedit.selected(g.fields[index].state)
                if (g.edit_commands.copy || g.edit_commands.cut) && selection != "" {
                    textinput.copy(&selection)
                }
                if g.edit_commands.cut && !g.fields[index].readonly {
                    _ = textedit.replace(*g.fields[index].state, "")
                }
                if g.edit_commands.paste && !g.fields[index].readonly {
                    clipboard := textinput.clipboard()
                    g.edit_text.clear()
                    if clipboard.len <= g.text_limit {
                        for code in &clipboard {
                            if code >= 32 && code != 127 {
                                g.edit_text.push(code)
                            }
                        }
                    }
                }
                edited := g.fields[index].state.changed
                switch e in textedit.apply(*g.fields[index].state, g.edit_commands, g.edit_text, g.fields[index].readonly) {
                case fail:

                    g.fields[index].state.changed = edited

                case ok:

                    g.fields[index].state.changed = g.fields[index].state.changed || edited
                }
            }
            if !(g.touch && g.pointer.down && g.native.active != index) {
                if g.native.active != index || g.native.readonly != g.fields[index].readonly {
                    textinput.focus(*g.native, index, g.fields[index].state, g.fields[index].readonly)
                }
                else if native_index != index || g.pointer.pressed {
                    textinput.place(g.native, g.fields[index].state)
                }
            }
            if g.touch && g.text_capture == n.id && g.pointer.down && !g.cancel_click && g.held_hint != n.id {
                if g.clock - g.pressed_at >= 0.45 {
                    textedit.select_word(*g.fields[index].state)
                    textinput.focus(*g.native, index, g.fields[index].state, g.fields[index].readonly)
                    textinput.place(g.native, g.fields[index].state)
                    textinput.menu(g.native, n.box, g.width, g.height)
                    g.held_hint = n.id
                    g.cancel_click = true
                } else {
                    g.pending = true
                }
            }
            if g.pointer.released {
                g.text_capture = 0
            }

            g.pending = g.pending || g.fields[index].state.changed || g.fields[index].state.submitted
            caret := g.fields[index].state.caret
            position := font.measure(face, g.fields[index].state.value[0..caret], height).x
            visible := math.max(n.box.w - inset * 2 - 2, f32(1))
            offset := g.fields[index].offset
            g.fields[index].offset = math.max(position < offset ? position : position > offset + visible ? position - visible : offset, f32(0))
        }
    }
    if g.native.active >= 0 {
        at := g.ids.get(g.focus) or -1
        if at < 0 || g.nodes[at].kind != Kind.TextField || g.nodes[at].field != g.native.active {
            textinput.close(*g.native)
        }
    }
    return ok
}

fun visible_node(g: &Context, id: u64) -> bool {
    if at := g.ids.get(id) {
        b := viewport.intersect(g.nodes[at].box, g.nodes[at].clip)
        return b.w > 0 && b.h > 0
    }
    return false
}

pub fun keyboard_cover(g: &Context) -> f32 {
    return textinput.cover(g.native) / g.scale
}

fun paint_field(g: &Context, c: *shape.Canvas, face: &font.Face, atlas: &render.Texture, index: int) -> void or string {
    n := g.nodes[index]
    field := &g.fields[n.field]
    box := n.box
    focused := g.focus == n.id
    height := text_height(g, n)
    shape.rect(*c, box, n.style.background.a > 0 ? n.style.background : g.palette.panel)
    shape.rect_lines(*c, box, 1, focused ? g.palette.accent : g.palette.track)
    pad := g.palette.padding + padding(n.style).x
    x := box.x + pad - field.offset
    y := box.y + (box.h - height) / 2
    lo, hi := math.min(field.state.caret, field.state.anchor), math.max(field.state.caret, field.state.anchor)
    if focused && hi > lo {
        start := font.measure(face, field.state.value[0..lo], height).x
        end := font.measure(face, field.state.value[0..hi], height).x
        color := g.palette.accent
        color.a = 0.3
        shape.rect(*c, {x + start, y, end - start, height}, color)
    }
    inner := viewport.intersect(n.clip, {box.x + pad, box.y, math.max(box.w - pad * 2, f32(0)), box.h})
    shape.clip(*c, {inner.x * g.scale, inner.y * g.scale, inner.w * g.scale, inner.h * g.scale})
    text := &field.state.value
    color := n.style.foreground.a > 0 ? n.style.foreground : g.palette.text
    if text == "" {
        text = g.labels[n.text_at]
        color.a *= 0.5
    }
    if n.disabled {
        color.a *= 0.5
    }
    font.text(*c, face, atlas, {x, y}, text, height, color)?
    if focused {
        caret := font.measure(face, field.state.value[0..field.state.caret], height).x
        shape.rect(*c, {x + caret, y, 1, height}, g.palette.text)
    }
    return ok
}

pub fun text_changed(g: *Context, id: u64) -> bool {
    if !g.ready {
        return false
    }
    if at := g.ids.get(id) {
        if g.nodes[at].kind == Kind.TextField {
            return g.fields[g.nodes[at].field].state.changed
        }
    }
    return false
}
