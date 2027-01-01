package gui

import "textedit"
import "textinput"

// Request a field by stable ID, before finish (it may be declared afterwards).
pub fun focus(g: *Context, id: u64) {
    g.requested_focus = id
}

pub fun focus_next(g: *Context) {
    g.focus_next_requested = true
}

// Applies to the next field in this frame. Style.keep_typing is the explicit
// per-field equivalent and must also be requested each frame.
pub fun keep_typing(g: *Context) {
    g.keep_next_requested = true
}

pub fun stop_typing(g: *Context) {
    g.focus = 0
    g.requested_focus = 0
    g.focus_next_requested = false
    g.text_capture = 0
    textinput.close(*g.native)
}

fun sticky_focus(g: &Context) -> bool {
    if at := g.ids.get(g.focus) {
        return g.nodes[at].kind == Kind.TextField && g.nodes[at].style.keep_typing && !g.nodes[at].disabled && !g.nodes[at].hidden
    }
    return false
}

fun apply_focus(g: *Context) {
    id := g.requested_focus
    g.requested_focus = 0
    if id == 0 {
        return
    }
    if at := g.ids.get(id) {
        node := g.nodes[at]
        if node.kind != Kind.TextField || node.disabled || node.hidden || !visible_node(g, id) {
            return
        }
        for index, parent in &g.nodes {
            if parent.kind == Kind.Modal && !parent.hidden && !descendant(g, at, index) {
                return
            }
        }
        g.focus = id
        textedit.set_selection(*g.fields[node.field].state, g.fields[node.field].state.value.len, g.fields[node.field].state.value.len)
        textinput.focus(*g.native, node.field, g.fields[node.field].state, g.fields[node.field].readonly)
    }
}
