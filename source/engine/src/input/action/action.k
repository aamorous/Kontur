package action

import "std:math"
import "input"

pub struct Binding {
    pub keys: input.Key[4]
    pub count: int
    pub tap: bool
    pub pads: input.PadButton[4]
    pub pad_count: int
    pub axis: input.PadAxis?
    pub direction, deadzone: f32
    pub slot: int
}

pub struct State {
    pub down, pressed, released: bool
    pub strength: f32
}

pub struct Capture {
    pub pointer, keyboard, analog: bool
}

pub struct Saved {
    pub name: string
    pub keys: list[input.Key]
    pub tap: bool
    pub pads: list[input.PadButton]
    pub axis: input.PadAxis?
    pub direction, deadzone: f32
    pub slot: int
}

struct Entry {
    name: string
    original, current: Binding
    state: State
    feed: f32
}

pub distinct Id: handle[Entry]

pub struct Context {
    entries: pool[Entry]
    names: map[string, Id]
    order: list[Id]
    capacity: int
    tap_owned: bool
    listening: Id
}

// Internal handles refer to this pool. Moving is valid; cloning a context
// would retain foreign handles in its name index. Fields are dropped normally.
@drop
file fun release(c: *Context) {}

pub fun open(capacity: int = 32) -> Context or string {
    if capacity < 1 || capacity > 4096 {
        return fail "action.open: вместимость от 1 до 4096"
    }
    c: Context = {capacity: capacity}
    c.names.reserve(capacity)
    c.order.reserve(capacity)
    for i in 0..capacity {
        c.order.push(Id(c.entries.add({})))
    }
    for id in &c.order {
        c.entries.remove(id)
    }
    c.order.clear()
    return ok c
}

file fun configuration(keys: &list[input.Key], tap: bool, pads: &list[input.PadButton] = {}, axis: &input.PadAxis? = none, direction: f32 = 1, deadzone: f32 = 0.15, slot: int = -1) -> Binding or string {
    if keys.len > 4 {
        return fail "action.bind: не больше четырёх клавиш"
    }
    if pads.len > 4 || slot < -1 || slot > 3 || !(deadzone >= 0 && deadzone < 1) || (axis != none && !(direction == 1 || direction == -1)) {
        return fail "action.bind: не больше 4 pad buttons, slot -1..3, deadzone 0..<1, direction -1/1"
    }
    b: Binding = {count: keys.len, tap: tap, pad_count: pads.len, pads: {}, axis: axis, direction: direction, deadzone: deadzone, slot: slot}
    for i, button in &pads {
        b.pads[i] = button
    }
    for i, key in &keys {
        if int(key) <= 0 || int(key) >= 512 {
            return fail "action.bind: неизвестная клавиша"
        }
        b.keys[i] = key
    }
    return ok b
}

file fun compact(c: *Context) {
    count := 0
    for i in 0..c.order.len {
        id := c.order[i]
        if c.entries.has(id) {
            c.order[count] = id
            count += 1
        }
    }
    for c.order.len > count {
        c.order.pop()
    }
}

pub fun bind(c: *Context, name: &string, keys: &list[input.Key] = {}, tap: bool = false, pads: &list[input.PadButton] = {}, axis: &input.PadAxis? = none, direction: f32 = 1, deadzone: f32 = 0.15, slot: int = -1) -> Id or string {
    if name == "" {
        return fail "action.bind: имя не пустое"
    }
    b := configuration(keys, tap, pads, axis, direction, deadzone, slot)?
    if id := c.names.get(name) {
        c.entries[id].original = b
        c.entries[id].current = b
        return ok id
    }
    if c.entries.len >= c.capacity {
        return fail "action.bind: закончились действия"
    }
    if c.order.len == c.capacity {
        compact(*c)
    }
    id := Id(c.entries.add({name: (name).clone(), original: b, current: b}))
    c.names[name] = id
    c.order.push(id)
    return ok id
}

pub fun find(c: &Context, name: &string) -> Id? {
    return c.names.get(name)
}

pub fun count(c: &Context) -> int {
    return c.entries.len
}

pub fun state(c: &Context, id: &Id) -> State {
    if c.entries.has(id) {
        return c.entries[id].state
    }
    return {}
}

pub fun pressed(c: &Context, id: &Id) -> bool {
    return state(c, id).pressed
}

pub fun held(c: &Context, id: &Id) -> bool {
    return state(c, id).down
}

pub fun released(c: &Context, id: &Id) -> bool {
    return state(c, id).released
}

pub fun strength(c: &Context, id: &Id) -> f32 {
    return state(c, id).strength
}

pub fun axis(c: &Context, negative, positive: &Id) -> f32 {
    return strength(c, positive) - strength(c, negative)
}

pub fun binding(c: &Context, id: &Id) -> Binding? {
    if c.entries.has(id) {
        return c.entries[id].current
    }
    return none
}

pub fun rebind(c: *Context, id: &Id, keys: &list[input.Key], tap: bool = false, pads: &list[input.PadButton] = {}, axis: &input.PadAxis? = none, direction: f32 = 1, deadzone: f32 = 0.15, slot: int = -1) -> void or string {
    if !c.entries.has(id) {
        return fail "action.rebind: устаревшее действие"
    }
    b := configuration(keys, tap, pads, axis, direction, deadzone, slot)?
    c.entries[id].current = b
    return ok
}

pub fun reset(c: *Context, id: &Id) {
    if c.entries.has(id) {
        c.entries[id].current = c.entries[id].original
    }
}

pub fun remove(c: *Context, id: &Id) -> bool {
    if !c.entries.has(id) {
        return false
    }
    c.names.remove(c.entries[id].name)
    c.entries.remove(id)
    if c.listening == id {
        c.listening = {}
    }
    return true
}

pub fun clear(c: *Context) {
    c.names.clear()
    c.entries.clear()
    c.order.clear()
    c.listening = {}
    c.tap_owned = false
}

// An analog/gameplay/UI source can contribute strength before update. Feeds
// combine by max and expire after the frame; keys and taps remain independent.
pub fun feed(c: *Context, id: &Id, value: f32) {
    if c.entries.has(id) && value >= 0 && value <= 1 {
        c.entries[id].feed = math.max(c.entries[id].feed, value)
    }
}

pub fun listen(c: *Context, id: &Id) -> void or string {
    if !c.entries.has(id) {
        return fail "action.listen: устаревшее действие"
    }
    c.listening = id
    return ok
}

pub fun listening(c: &Context) -> bool {
    return c.entries.has(c.listening)
}

pub fun cancel_rebind(c: *Context) {
    c.listening = {}
}

// Configuration-time snapshots integrate with std:json and std:os. No file I/O
// or persistence policy is duplicated inside the input frame path.
pub fun snapshot(c: &Context) -> list[Saved] {
    records: list[Saved]
    records.reserve(c.entries.len)
    for id in &c.order {
        if c.entries.has(id) {
            b := c.entries[id].current
            records.push({name: (c.entries[id].name).clone(), keys: b.keys[0..b.count].clone(), tap: b.tap, pads: b.pads[0..b.pad_count].clone(), axis: b.axis, direction: b.direction, deadzone: b.deadzone, slot: b.slot})
        }
    }
    return records
}

pub fun restore(c: *Context, records: &list[Saved]) -> void or string {
    seen: map[string, bool]
    for record in &records {
        if record.name == "" || record.keys.len > 4 || seen.has(record.name) {
            return fail "action.restore: неверная или повторная привязка"
        }
        for key in &record.keys {
            code := int(key)
            if code <= 0 || code >= 512 {
                return fail "action.restore: неизвестная клавиша"
            }
        }
        _ = configuration(record.keys, record.tap, record.pads, record.axis, record.direction, record.deadzone, record.slot)?
        seen[record.name] = true
    }
    for record in &records {
        if id := c.names.get(record.name) {
            c.entries[id].current = configuration(record.keys, record.tap, record.pads, record.axis, record.direction, record.deadzone, record.slot)?
        }
    }
    return ok
}

pub fun update(c: *Context, controls: &input.State, capture: &Capture = {}) {
    focused := controls.focused && !controls.suspended
    if controls.pointer.pressed {
        c.tap_owned = focused && !capture.pointer
    }
    if !focused {
        c.tap_owned = false
    }
    suppressed := c.entries.has(c.listening)
    if suppressed && focused {
        if !capture.keyboard && input.pressed(controls, input.Key.Escape) {
            c.listening = {}
        }
        else {
            for key in &input.Key {
                if !capture.keyboard && input.pressed(controls, key) {
                    c.entries[c.listening].current.keys = {key}
                    c.entries[c.listening].current.count = 1
                    c.listening = {}
                    break
                }
            }
            if !capture.analog && c.entries.has(c.listening) {
                for slot, pad in &controls.gamepads {
                    if !pad.connected || (c.entries[c.listening].current.slot >= 0 && c.entries[c.listening].current.slot != slot) {
                        continue
                    }
                    for button in &input.PadButton {
                        if input.pad_pressed(pad, button) {
                            c.entries[c.listening].current.pads = {button}
                            c.entries[c.listening].current.pad_count = 1
                            c.listening = {}
                            break
                        }
                    }
                    if !c.entries.has(c.listening) {
                        break
                    }
                }
            }
        }
    }
    for id in &c.order {
        if !c.entries.has(id) {
            continue
        }
        b := c.entries[id].current
        was := c.entries[id].state.down
        down, press, release: bool
        value: f32
        if focused && !suppressed {
            value = capture.analog ? f32(0) : c.entries[id].feed
            down = value >= 0.5
            if !capture.keyboard {
                for i in 0..b.count {
                    key := controls.keys[int(b.keys[i])]
                    down = down || key.down
                    press = press || key.pressed
                    release = release || key.released
                    if key.down {
                        value = 1
                    }
                }
            }
            if !capture.analog {
                for slot, pad in &controls.gamepads {
                    if !pad.connected || (b.slot >= 0 && b.slot != slot) {
                        continue
                    }
                    for i in 0..b.pad_count {
                        button := pad.buttons[int(b.pads[i])]
                        down = down || button.down
                        press = press || button.pressed
                        release = release || button.released
                        if button.down {
                            value = 1
                        }
                    }
                    if axis := b.axis {
                        value = math.max(value, math.max(input.pad_axis(pad, axis, b.deadzone) * b.direction, 0))
                        down = down || value >= 0.5
                    }
                }
            }
            if b.tap && c.tap_owned {
                down = down || controls.pointer.down
                press = press || controls.pointer.pressed
                release = release || controls.pointer.released
                if controls.pointer.down {
                    value = 1
                }
            }
        }
        // Edges belong to the logical action. Releasing one alternative key
        // must not release an action still held by another key. A complete
        // press/release delivered in one frame retains both edges.
        c.entries[id].state = {down: down, pressed: !was && (down || press), released: !down && (was || (press && release)), strength: value}
        c.entries[id].feed = 0
    }
    if controls.pointer.released || (!controls.pointer.down && !controls.pointer.pressed) {
        c.tap_owned = false
    }
}
