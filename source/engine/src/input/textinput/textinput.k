// Native IME session. Text and caret positions on the host are Unicode points.
package textinput

import native "./native.h"

when build.os == "android" {
    import android "../../../platform/android/jni.h"
}
import "textedit"
import "viewport"
import "std:math"
import "std:temp"

pub struct Session {
    owner: u32
    buffer: list[u8]
    state: i32[6]
    capacity: int
    pub active: int
    pub readonly: bool
    sensitive: bool
}

pub struct Result {
    pub field: int
    pub active, changed, submitted, closed: bool
}

pub fun open(capacity: int = 4096) -> Session {
    n := math.clamp(capacity, 1, 1048576)
    s: Session = {capacity: n, active: -1}
    s.buffer.reserve(n + 1)
    for i in 0..n + 1 {
        s.buffer.push(0)
    }
    unsafe {
        s.owner = u32(native.kt_text_owner())
    }
    return s
}

pub fun begin(s: &Session) {
    unsafe {
        native.kt_text_begin(s.owner)
    }
}

pub fun field(s: &Session, index: int, rect, clip: &viewport.Rect, width, height: f32, value: &string, max_bytes: int, readonly: bool = false) {
    if width <= 0 || height <= 0 {
        return
    }
    b := viewport.intersect(rect, clip)
    unsafe {
        native.kt_text_field(s.owner, i32(index), rect.x / width, rect.y / height, b.w > 0 ? rect.w / width : f32(0), b.h > 0 ? rect.h / height : f32(0), math.max(b.y - rect.y, f32(0)) / height, math.max(rect.x + rect.w - b.x - b.w, f32(0)) / width, math.max(rect.y + rect.h - b.y - b.h, f32(0)) / height, math.max(b.x - rect.x, f32(0)) / width, ptr[u8](value), value.len, math.min(max_bytes, s.capacity), readonly ? 1 : 0)
    }
}

pub fun end(s: &Session) {
    unsafe {
        native.kt_text_end(s.owner)
    }
}

file fun characters(text: &string, at: int) -> int {
    n := 0
    for index, code in &text {
        if index >= at {
            break
        }
        n += 1
    }
    return n
}

file fun byte_at(text: &string, index: int) -> int {
    n := 0
    for at, code in &text {
        if n >= index {
            return at
        }
        n += 1
    }
    return text.len
}

// Android can use a multiline or password input connection for the same text field.
pub fun focus(s: *Session, index: int, state: &textedit.State, readonly: bool = false, multiline: bool = false, secret: bool = false, auto_indent: bool = false, refresh: bool = false) {
    clear_sensitive(*s)
    s.sensitive = secret
    unsafe {
        native.kt_text_focus(s.owner, index, ptr[u8](state.value), state.value.len, characters(state.value, state.caret), characters(state.value, state.anchor), math.min(s.capacity, textedit.byte_limit(state)), readonly ? 1 : 0, multiline ? 1 : 0, secret ? 1 : 0, auto_indent ? 1 : 0, refresh ? 1 : 0)
    }
    s.active = index
}

pub fun poll(s: *Session) -> Result {
    s.state = {-1, -1, -1, 0, -1, 0}
    flags := 0
    unsafe {
        flags = int(native.kt_text_poll(s.owner, ptr[u8](s.buffer), s.capacity + 1, addr(s.state[0])))
    }
    return {
        field: int(s.state[0]), active: flags & 1 != 0, changed: flags & 2 != 0, submitted: flags & 4 != 0, closed: flags & 8 != 0
    }
}

pub fun inserted_line_break(s: &Session) -> bool {
    return s.state[3] == 1 && s.buffer[0] == '\n'
}

when build.os == "android" {
    // Includes a visible floating IME or a pending show, even at zero cover.
    pub fun keyboard_active(s: &Session) -> bool {
        unsafe {
            return native.kt_text_keyboard_active(s.owner) != 0
        }
    }

    pub fun relay(s: *Session, index: int, multiline: bool = false, secret: bool = false) {
        clear_sensitive(*s)
        s.sensitive = secret
        unsafe {
            native.kt_text_relay(s.owner, i32(index), multiline ? 1 : 0, secret ? 1 : 0)
        }
        s.active = index
    }

    pub fun forwarded(s: &Session) -> string {
        unsafe {
            return string(ptr[u8](s.buffer)).clone()
        }
    }
}

// Byte range of the host's pending edit, or the whole value for a full update.
pub fun replacement_range(s: &Session, value: &string) -> int, int {
    if s.state[4] < 0 {
        return 0, value.len
    }
    return byte_at(value, int(s.state[4])), byte_at(value, int(s.state[4] + s.state[5]))
}

pub fun apply(s: &Session, state: *textedit.State) -> void or string {
    if s.state[3] < 0 || s.state[3] > s.capacity {
        return fail "textinput: неверная длина ответа"
    }
    data: string
    unsafe {
        data = (string(ptr[u8](s.buffer))).clone()
    }
    lo, hi := replacement_range(s, state.value)
    caret, anchor := state.caret, state.anchor
    textedit.set_selection(*state, hi, lo)
    switch reason in textedit.replace(*state, &data) {
    case ok:
    case fail:
        textedit.set_selection(*state, caret, anchor)
        return fail reason
    }
    selection(s, *state)
    return ok
}

pub fun selection(s: &Session, state: *textedit.State) {
    if s.state[1] >= 0 && s.state[2] >= 0 {
        textedit.set_selection(*state, byte_at(state.value, int(s.state[1])), byte_at(state.value, int(s.state[2])))
    }
}

pub fun place(s: &Session, state: &textedit.State) {
    unsafe {
        native.kt_text_selection(s.owner, characters(state.value, state.caret), characters(state.value, state.anchor))
    }
}

file fun clear_sensitive(s: *Session) {
    if s.sensitive {
        for byte in *s.buffer {
            byte = 0
        }
        s.sensitive = false
    }
}

pub fun close(s: *Session) {
    clear_sensitive(*s)
    unsafe {
        native.kt_text_close(s.owner)
    }
    s.active = -1
}

pub fun cover(s: &Session) -> f32 {
    unsafe {
        return f32(native.kt_text_cover(s.owner))
    }
}

@drop
file fun release(s: *Session) {
    clear_sensitive(*s)
    unsafe {
        native.kt_text_destroy(s.owner)
    }
    s.owner = 0
    s.active = -1
}

pub fun dispose(s: *Session) {
    release(*s)
}

pub fun clipboard() -> string {
    unsafe {
        p := native.kt_text_clipboard()
        if p == {} {
            return ""
        }
        return (string(p)).clone()
    }
}

pub fun copy(value: &string) {
    unsafe {
        native.kt_text_copy(temp.cstr(value))
    }
}

pub fun menu(s: &Session, rect: &viewport.Rect, width, height: f32) {
    if width <= 0 || height <= 0 {
        return
    }
    unsafe {
        native.kt_text_menu(s.owner, rect.x / width, rect.y / height, rect.w / width, rect.h / height)
    }
}
