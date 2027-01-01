package input

import "viewport"

// The values match window.h so the input model can remain independent of C headers.
pub enum Kind {
    Invalid
    KeyDown
    KeyUp
    Char
    MouseDown
    MouseUp
    MouseScroll
    MouseMove
    MouseEnter
    MouseLeave
    TouchBegin
    TouchMove
    TouchEnd
    TouchCancel
    Resize
    Iconify
    Restore
    Focus
    Unfocus
    Suspend
    Resume
    Quit
    Paste
}

pub struct Finger {
    pub id: u64
    pub pos: vec2
    pub changed: bool
    pub pressure, tilt, orientation: f32
    pub stylus, eraser: bool
}

pub struct Event {
    pub kind: Kind
    pub key: int
    pub repeat: bool
    pub character: u32
    pub button: int
    pub pos, delta, scroll: vec2
    pub fingers: list[Finger]
    pub time_ns: i64 // source-clock sample time, zero if unknown
}

pub struct Button {
    pub down, pressed, released, canceled, repeated: bool
    // Capture modifiers at KeyDown before a possible KeyUp in the same frame.
    pub control, shift: bool
    captured: bool
}

pub struct Touch {
    pub id: u64
    pub pos, previous, start: vec2
    pub pressed, released: bool
    pub pressure, tilt, orientation: f32
    pub stylus, eraser: bool
}

// All changed contacts since next_frame, in event order. Unlike the last
// positions in touches this includes historical pen samples and cancellation.
pub struct TouchSample {
    pub id: u64
    pub pos: vec2
    pub kind: Kind
    pub pressure, tilt, orientation: f32
    pub stylus, eraser: bool
    pub time_ns: i64
}

// Ordered keyboard/text events preserve commands typed between frames.
pub struct Keystroke {
    pub kind: Kind
    pub key: int
    pub repeat: bool
    pub character: u32
    pub control, shift, alt: bool
    pub insert_text: bool
}

pub struct State {
    pub keyboard: list[Keystroke]
    pub gamepads: Gamepad[4]
    pub keys: Button[512]
    pub mouse: Button[3]
    // Only motion accumulated while each button was down, including an
    // entire press, drag and release between two rendered frames.
    pub drag_delta: vec2[3]
    pub pointer: Button
    pub pos, delta, wheel: vec2
    pub press_pos: vec2 // start of the primary gesture, even if release arrived before this frame
    pub release_pos: vec2? // end of the gesture before any later movement in this frame
    // Time between the primary press and release, if reported by the platform.
    pub held_ns: i64?
    // Largest squared displacement during that gesture, including historical samples.
    pub reach_sq: f32
    pub touches: list[Touch]
    pub samples: list[TouchSample]
    pub text: string
    pub focused, suspended, quit: bool
    primary: u64
    have_primary: bool
    press_ns: i64
}

pub fun empty_button() -> Button {
    return {}
}

pub fun empty_state() -> State {
    return {}
}

pub fun button(down: bool = false, pressed: bool = false, released: bool = false, canceled: bool = false, repeated: bool = false, control: bool = false, shift: bool = false) -> Button {
    return {
        down: down, pressed: pressed, released: released, canceled: canceled, repeated: repeated, control: control, shift: shift
    }
}

pub fun state(gamepads: Gamepad[4] = {}, keys: Button[512] = {}, mouse: Button[3] = {}, pointer: Button = {}, pos: vec2 = {}, delta: vec2 = {}, wheel: vec2 = {}, press_pos: vec2 = {}, touches: list[Touch] = {}, text: string = "", focused: bool = false, suspended: bool = false, quit: bool = false) -> State {
    return {
        gamepads: gamepads, keys: keys, mouse: mouse, pointer: pointer, pos: pos, delta: delta, wheel: wheel, press_pos: press_pos, touches: touches, text: text, focused: focused, suspended: suspended, quit: quit
    }
}

// Prepare event storage once. UTF-8 bytes and the eight tracked touch slots
// remain available across next_frame instead of being reallocated per key.
pub fun reserve(s: *State, text_bytes: int = 256) {
    s.text.reserve(text_bytes)
    s.keyboard.reserve(64)
    s.touches.reserve(8)
    s.samples.reserve(64)
}

// A viewport change must keep held gestures at the same physical pixel.
pub fun rescale(s: *State, factor: f32) {
    s.pos *= factor
    s.delta *= factor
    for d in *s.drag_delta {
        d *= factor
    }
    s.press_pos *= factor
    s.reach_sq *= factor * factor
    if end := s.release_pos {
        s.release_pos = end * factor
    }
    for point in *s.samples {
        point.pos *= factor
    }
    for t in *s.touches {
        t.pos *= factor
        t.previous *= factor
        t.start *= factor
    }
}

// Keep the latest hover cursor in pos, even if the gesture ended elsewhere.
// A synthetic State without release_pos uses pos for both.
pub fun gesture_pos[T: has release_pos](s: &T) -> vec2 {
    if s.pointer.released && !s.pointer.down && !s.pointer.canceled {
        return s.release_pos or s.pos
    }
    return s.pos
}

fun start_pointer(s: *State, ns: i64) {
    s.press_pos = s.pos
    s.press_ns = ns
    s.release_pos, s.held_ns, s.reach_sq = none, none, 0
    press(*s.pointer, false)
}

fun track_pointer(s: *State) {
    d := s.pos - s.press_pos
    square := d.x * d.x + d.y * d.y
    if square > s.reach_sq {
        s.reach_sq = square
    }
}

fun end_pointer(s: *State, ns: i64) {
    if s.pointer.down {
        track_pointer(*s)
        s.release_pos = s.pos
        if s.press_ns > 0 && ns >= s.press_ns {
            s.held_ns = ns - s.press_ns
        }
    }
    release(*s.pointer)
    s.press_ns = 0
}

fun cancel_pointer(s: *State) {
    s.pointer = {canceled: true}
    s.release_pos, s.held_ns = none, none
    s.press_ns, s.reach_sq = 0, 0
}

fun press(b: *Button, repeat: bool) {
    b.canceled = false
    b.repeated = b.repeated || repeat
    if !b.down && !repeat {
        b.pressed = true
    }
    b.down = true
}

fun release(b: *Button) {
    if b.down {
        b.released = true
    }
    b.down = false
}

fun cancel_contacts(s: *State) {
    for t in *s.touches {
        if !t.released {
            s.samples.push({id: t.id, pos: t.pos, kind: Kind.TouchCancel, pressure: t.pressure,
                tilt: t.tilt, orientation: t.orientation, stylus: t.stylus, eraser: t.eraser})
            t.released = true
        }
    }
}

fun cancel(s: *State) {
    for k in *s.keys {
        release(*k)
        k.pressed = false
        k.canceled = true
        k.repeated = false
        k.control = false
        k.shift = false
        k.captured = false
    }
    for b in *s.mouse {
        b = {canceled: true}
    }
    cancel_pointer(*s)
    s.drag_delta = {}
    cancel_contacts(*s)
    s.have_primary = false
}

pub fun apply(s: *State, e: &Event, view: &viewport.View) {
    control := held(s, Key.LeftCtrl) || held(s, Key.RightCtrl)
    // AltGr can arrive as Ctrl+RightAlt. Keep all characters in the ordered
    // stream for shortcut/terminal handling, including those that aren't text.
    insert_text := e.kind == Kind.Char && (!control || held(s, Key.RightAlt)) && e.character > 0 &&
    e.character <= 0x10ffff && !(e.character >= 0xd800 && e.character <= 0xdfff)
    if e.kind == Kind.KeyDown || e.kind == Kind.KeyUp || e.kind == Kind.Char || e.kind == Kind.Unfocus {
        s.keyboard.push({kind: e.kind, key: e.key, repeat: e.repeat, character: e.character,
            control: control, shift: held(s, Key.LeftShift) || held(s, Key.RightShift),
            alt: held(s, Key.LeftAlt) || held(s, Key.RightAlt), insert_text: insert_text})
    }
    switch e.kind {
    case KeyDown:
        if e.key > 0 && e.key < 512 {
            shift := s.keys[int(Key.LeftShift)].down || s.keys[int(Key.RightShift)].down
            press(*s.keys[e.key], e.repeat)
            s.keys[e.key].control = s.keys[e.key].control || control
            s.keys[e.key].shift = s.keys[e.key].shift || shift
            s.keys[e.key].captured = true
        }
    case KeyUp:
        if e.key > 0 && e.key < 512 {
            release(*s.keys[e.key])
        }
    case Char:
        if insert_text {
            s.text.push(rune(e.character))
        }
    case MouseDown, MouseUp:
        s.pos = viewport.point(view, e.pos)
        if e.button >= 0 && e.button < 3 {
            if e.kind == Kind.MouseDown {
                press(*s.mouse[e.button], false)
            }
            else {
                release(*s.mouse[e.button])
            }
            if e.button == 0 {
                if e.kind == Kind.MouseDown {
                    start_pointer(*s, e.time_ns)
                }
                else {
                    end_pointer(*s, e.time_ns)
                }
            }
        }
    case MouseMove:
        s.pos = viewport.point(view, e.pos)
        if s.mouse[0].down {
            track_pointer(*s)
        }
        motion := viewport.point(view, e.delta)
        s.delta += motion
        for i, button in &s.mouse {
            if button.down {
                s.drag_delta[i] += motion
            }
        }
    case MouseScroll:
        s.wheel += e.scroll
    case TouchBegin, TouchMove, TouchEnd, TouchCancel:
        if e.kind == Kind.TouchCancel && e.fingers.len == 0 {
            cancel_contacts(*s)
            if s.have_primary {
                cancel_pointer(*s)
                s.have_primary = false
            }
        }
        for f in &e.fingers {
            at := -1
            for i in 0..s.touches.len {
                if s.touches[i].id == f.id {
                    at = i
                    break
                }
            }
            fresh := at < 0
            if at >= 0 {
                fresh = s.touches[at].released
            }
            if fresh && e.kind == Kind.TouchBegin && f.changed && (at >= 0 || s.touches.len < 8) {
                p := viewport.point(view, f.pos)
                if at < 0 {
                    s.touches.push({id: f.id, pos: p, previous: p, start: p, pressed: true})
                    at = s.touches.len - 1
                } else {
                    // OS/browser identifiers can be reused before next_frame removes
                    // the ended touch. Reset its lifecycle and retain its pool slot.
                    s.touches[at] = {id: f.id, pos: p, previous: p, start: p, pressed: true}
                }
                if !s.have_primary {
                    s.primary = f.id
                    s.have_primary = true
                    s.pos = p
                    start_pointer(*s, e.time_ns)
                }
            }
            if at < 0 || s.touches[at].released {
                continue
            }
            p := viewport.point(view, f.pos)
            s.touches[at].pos = p
            s.touches[at].pressure = f.pressure
            s.touches[at].tilt = f.tilt
            s.touches[at].orientation = f.orientation
            s.touches[at].stylus = f.stylus
            s.touches[at].eraser = f.eraser
            if f.changed {
                s.samples.push({id: f.id, pos: p, kind: e.kind, time_ns: e.time_ns, pressure: f.pressure,
                    tilt: f.tilt, orientation: f.orientation, stylus: f.stylus, eraser: f.eraser})
            }
            if s.have_primary && s.primary == f.id {
                s.delta += p - s.pos
                s.pos = p
                track_pointer(*s)
            }
            if f.changed && (e.kind == Kind.TouchEnd || e.kind == Kind.TouchCancel) {
                s.touches[at].released = true
                if s.have_primary && s.primary == f.id {
                    if e.kind == Kind.TouchCancel {
                        cancel_pointer(*s)
                    } else {
                        end_pointer(*s, e.time_ns)
                    }
                    s.have_primary = false
                }
            }
        }
    case Focus:
        s.focused = true
    case Unfocus:
        s.focused = false
        cancel(*s)
    case Suspend, Iconify:
        s.suspended = true
        cancel(*s)
    case Resume, Restore:
        s.suspended = false
    case Quit:
        s.quit = true
    case Invalid, MouseEnter, MouseLeave, Resize, Paste:
    }
}

// Call after update and draw so events received before the frame remain visible to it.
pub fun next_frame(s: *State) {
    for pad in *s.gamepads {
        for button in *pad.buttons {
            button.pressed = false
            button.released = false
            button.canceled = false
        }
    }

    for k in *s.keys {
        k.pressed = false
        k.released = false
        k.control = false
        k.shift = false
        k.captured = false
        k.canceled = false
        k.repeated = false
    }
    for b in *s.mouse {
        b.pressed = false
        b.released = false
        b.canceled = false
        b.control = false
        b.shift = false
        b.captured = false
    }
    s.pointer.control = false
    s.pointer.shift = false
    s.pointer.captured = false
    s.pointer.pressed = false
    s.pointer.released = false
    s.pointer.canceled = false
    s.release_pos, s.held_ns = none, none
    if !s.pointer.down {
        s.reach_sq = 0
    }
    s.delta = {}
    s.drag_delta = {}
    s.wheel = {}
    s.text.clear()
    s.keyboard.clear()
    s.samples.clear()
    i := 0
    for i < s.touches.len {
        if s.touches[i].released {
            _ = s.touches.remove(i)
        } else {
            s.touches[i].pressed = false
            s.touches[i].previous = s.touches[i].pos
            i += 1
        }
    }
}
