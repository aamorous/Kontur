// UTF-8 editor state: byte positions at code-point boundaries, bounded history.
package textedit

import "std:math"
import "input"

pub struct Commands {
    pub left, right, home, end, backspace, delete, all, undo, redo, enter, copy, cut, paste: bool
    pub shift, control: bool
}

struct Snapshot {
    value: string
    caret, anchor: int
}

pub struct State {
    pub value: string
    pub caret, anchor: int
    pub changed, submitted: bool
    scratch: string
    history: list[Snapshot]
    max_bytes, head, count, cursor: int
}

pub fun valid(text: &string) -> bool {
    i := 0
    for i < text.len {
        a := int(text[i])
        n := a < 128 ? 1 : a >= 194 && a <= 223 ? 2 : a >= 224 && a <= 239 ? 3 : a >= 240 && a <= 244 ? 4 : 0
        if n == 0 || n > text.len - i {
            return false
        }
        for k in 1..n {
            b := int(text[i + k])
            if b < 128 || b > 191 {
                return false
            }
        }
        if n >= 3 {
            b := int(text[i + 1])
            if (a == 224 && b < 160) || (a == 237 && b >= 160) || (a == 240 && b < 144) || (a == 244 && b >= 144) {
                return false
            }
        }
        i += n
    }
    return true
}

pub fun previous(text: &string, at: int) -> int {
    i := math.clamp(at, 0, text.len)
    if i == 0 {
        return 0
    }
    i -= 1
    for i > 0 && text[i] >= 128 && text[i] < 192 {
        i -= 1
    }
    return i
}

pub fun next(text: &string, at: int) -> int {
    i := math.clamp(at, 0, text.len)
    if i == text.len {
        return i
    }
    i += 1
    for i < text.len && text[i] >= 128 && text[i] < 192 {
        i += 1
    }
    return i
}

pub fun boundary(text: &string, at: int) -> int {
    i := math.clamp(at, 0, text.len)
    for i > 0 && i < text.len && text[i] >= 128 && text[i] < 192 {
        i -= 1
    }
    return i
}

pub fun set_selection(s: *State, caret, anchor: int) {
    s.caret = boundary(s.value, caret)
    s.anchor = boundary(s.value, anchor)
}

pub fun selected(s: &State) -> string {
    return (s.value[math.min(s.caret, s.anchor)..math.max(s.caret, s.anchor)]).clone()
}

pub fun byte_limit(s: &State) -> int = s.max_bytes

file fun snapshot(s: *State) {
    s.count = s.cursor + 1
    if s.count == s.history.len {
        s.head = (s.head + 1) % s.history.len
        s.count -= 1
    }
    at := (s.head + s.count) % s.history.len
    s.history[at].value.clear()
    s.history[at].value.push(s.value)
    s.history[at].caret = s.caret
    s.history[at].anchor = s.anchor
    s.count += 1
    s.cursor = s.count - 1
}

pub fun make(value: &string = "", max_bytes: int = 4096, history: int = 16) -> State or string {
    if max_bytes < 1 || max_bytes > 1048576 || history < 2 || history > 256 || value.len > max_bytes || !valid(value) {
        return fail "textedit.make: неверные UTF-8, длина или ёмкость"
    }
    s: State = {max_bytes: max_bytes, cursor: -1}
    s.value.reserve(max_bytes)
    s.scratch.reserve(max_bytes)
    s.history.reserve(history)
    for i in 0..history {
        entry: Snapshot
        entry.value.reserve(max_bytes)
        s.history.push(entry)
    }
    s.value.push(value)
    s.caret = value.len
    s.anchor = s.caret
    snapshot(*s)
    return ok s
}

pub fun set(s: *State, value: &string) -> void or string {
    if value.len > s.max_bytes || !valid(value) {
        return fail "textedit.set: неверный UTF-8 или превышена ёмкость"
    }
    if s.value == value {
        return ok
    }
    s.scratch.clear()
    s.scratch.push(value)
    s.value.clear()
    s.value.push(s.scratch)
    s.caret = s.value.len
    s.anchor = s.caret
    s.head = 0
    s.count = 0
    s.cursor = -1
    snapshot(*s)
    return ok
}

pub fun replace(s: *State, text: &string) -> void or string {
    if !valid(text) {
        return fail "textedit.replace: неверный UTF-8"
    }
    set_selection(*s, (s.caret).clone(), s.anchor)
    lo, hi := math.min(s.caret, s.anchor), math.max(s.caret, s.anchor)
    if text.len > s.max_bytes - (s.value.len - (hi - lo)) {
        return fail "textedit.replace: превышена ёмкость {s.max_bytes} байт"
    }
    if s.value[lo..hi] == text {
        set_selection(*s, hi, hi)
        return ok
    }
    current := (s.head + s.cursor) % s.history.len
    s.history[current].caret = s.caret
    s.history[current].anchor = s.anchor
    s.scratch.clear()
    s.scratch.push(s.value[0..lo])
    s.scratch.push(text)
    s.scratch.push(s.value[hi..])
    s.value.clear()
    s.value.push(s.scratch)
    s.caret = lo + text.len
    s.anchor = s.caret
    s.changed = true
    snapshot(*s)
    return ok
}

file fun restore(s: *State) {
    at := (s.head + s.cursor) % s.history.len
    s.value.clear()
    s.value.push(s.history[at].value)
    s.caret = s.history[at].caret
    s.anchor = s.history[at].anchor
    s.changed = true
}

pub fun undo(s: *State) -> bool {
    if s.cursor <= 0 {
        return false
    }
    s.cursor -= 1
    restore(*s)
    return true
}

pub fun redo(s: *State) -> bool {
    if s.cursor + 1 >= s.count {
        return false
    }
    s.cursor += 1
    restore(*s)
    return true
}

file fun category(text: &string, at: int) -> int {
    if at >= text.len {
        return 0
    }
    b := int(text[at])
    if b == 32 || b == 9 || b == 10 || b == 13 {
        return 0
    }
    return b >= 128 || (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 ? 1 : 2
}

file fun word(text: &string, at: int, direction: int) -> int {
    pos := at
    if direction < 0 {
        for pos > 0 && category(text, previous(text, pos)) == 0 {
            pos = previous(text, pos)
        }
        kind := category(text, previous(text, pos))
        for pos > 0 && category(text, previous(text, pos)) == kind {
            pos = previous(text, pos)
        }
    }
    else {
        kind := category(text, pos)
        for pos < text.len && category(text, pos) == kind {
            pos = next(text, pos)
        }
        for pos < text.len && category(text, pos) == 0 {
            pos = next(text, pos)
        }
    }
    return pos
}

file fun shortcut(s: &input.State, key: input.Key) -> bool {
    if !s.keys[int(key)].pressed || !input.control_for(s, key) {
        return false
    }
    captured := false
    for event in &s.keyboard {
        if event.kind == input.Kind.KeyDown && event.key == int(key) {
            if event.control && !event.alt {
                return true
            }
            captured = true
        }
    }
    return !captured && !input.held(s, input.Key.LeftAlt) && !input.held(s, input.Key.RightAlt)
}

pub fun commands(s: &input.State) -> Commands {
    c: Commands
    c.shift = s.keys[int(input.Key.LeftShift)].down || s.keys[int(input.Key.RightShift)].down
    c.control = s.keys[int(input.Key.LeftCtrl)].down || s.keys[int(input.Key.RightCtrl)].down
    c.left = s.keys[int(input.Key.Left)].pressed || s.keys[int(input.Key.Left)].repeated
    c.right = s.keys[int(input.Key.Right)].pressed || s.keys[int(input.Key.Right)].repeated
    c.home = s.keys[int(input.Key.Home)].pressed
    c.end = s.keys[int(input.Key.End)].pressed
    c.backspace = s.keys[int(input.Key.Backspace)].pressed || s.keys[int(input.Key.Backspace)].repeated
    c.delete = s.keys[int(input.Key.Delete)].pressed || s.keys[int(input.Key.Delete)].repeated
    c.all = shortcut(s, input.Key.A)
    z := shortcut(s, input.Key.Z)
    c.undo = z && !input.shift_for(s, input.Key.Z)
    c.redo = shortcut(s, input.Key.Y) || (z && input.shift_for(s, input.Key.Z))
    c.copy = shortcut(s, input.Key.C)
    c.cut = shortcut(s, input.Key.X)
    c.paste = shortcut(s, input.Key.V)
    key := c.home ? input.Key.Home : c.end ? input.Key.End : c.left ? input.Key.Left : c.right ? input.Key.Right : c.backspace ? input.Key.Backspace : c.delete ? input.Key.Delete : input.Key.Left
    c.control = input.control_for(s, key)
    c.shift = input.shift_for(s, key)
    c.enter = s.keys[int(input.Key.Enter)].pressed
    return c
}

// Handle one key in a stream that interleaves key presses and text.
pub fun command(event: &input.Keystroke) -> Commands {
    c := Commands{control: event.control, shift: event.shift}
    if event.kind != input.Kind.KeyDown {
        return c
    }
    press := !event.repeat
    chord := press && event.control && !event.alt
    switch event.key {
    case int(input.Key.Left):
        c.left = true
    case int(input.Key.Right):
        c.right = true
    case int(input.Key.Home):
        c.home = press
    case int(input.Key.End):
        c.end = press
    case int(input.Key.Backspace):
        c.backspace = true
    case int(input.Key.Delete):
        c.delete = true
    case int(input.Key.Enter):
        c.enter = press
    case int(input.Key.A):
        c.all = chord
    case int(input.Key.Z):
        c.undo = chord && !event.shift
        c.redo = chord && event.shift
    case int(input.Key.Y):
        c.redo = chord
    case int(input.Key.C):
        c.copy = chord
    case int(input.Key.X):
        c.cut = chord
    case int(input.Key.V):
        c.paste = chord
    default:
    }
    return c
}

pub fun apply(s: *State, c: &Commands, text: &string = "", readonly: bool = false) -> void or string {
    s.changed = false
    s.submitted = c.enter
    set_selection(*s, (s.caret).clone(), s.anchor)
    if c.all {
        s.caret = s.value.len
        s.anchor = 0
    }
    if c.left || c.right || c.home || c.end {
        at := s.caret
        if c.home {
            at = 0
        } else if c.end {
            at = s.value.len
        }
        else if !c.shift && s.caret != s.anchor && !c.control {
            at = c.left ? math.min(s.caret, s.anchor) : math.max(s.caret, s.anchor)
        }
        else if c.control {
            at = word(s.value, at, c.left ? -1 : 1)
        } else {
            at = c.left ? previous(s.value, at) : next(s.value, at)
        }
        s.caret = at
        if !c.shift {
            s.anchor = at
        }
    }
    if readonly {
        return ok
    }
    if c.undo {
        _ = undo(*s)
        return ok
    }
    if c.redo {
        _ = redo(*s)
        return ok
    }
    if c.backspace || c.delete {
        if s.caret == s.anchor {
            s.anchor = c.backspace ? (c.control ? word(s.value, s.caret, -1) : previous(s.value, s.caret)) : (c.control ? word(s.value, s.caret, 1) : next(s.value, s.caret))
        }
        replace(*s, "")?
    }
    if text != "" {
        replace(*s, text)?
    }
    return ok
}

pub fun select_word(s: *State) {
    at := boundary(s.value, s.caret)
    if at == s.value.len && at > 0 {
        at = previous(s.value, at)
    }
    lo, hi := at, at
    kind := category(s.value, at)
    for lo > 0 && category(s.value, previous(s.value, lo)) == kind {
        lo = previous(s.value, lo)
    }
    for hi < s.value.len && category(s.value, hi) == kind {
        hi = next(s.value, hi)
    }
    set_selection(*s, hi, lo)
}
