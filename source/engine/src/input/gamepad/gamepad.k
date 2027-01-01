package gamepad

when build.os == "macos" {
    @c("flag", "-framework", "GameController")
}
when build.os == "ios" {
    @c("flag", "-framework", "GameController")
}

import "input"
import "std:strings"
import "std:math"
import native "./native.h"

pub enum SourceKind {
    None
    Button
    Axis
    Hat
}

pub struct Source {
    pub kind: SourceKind
    pub index, mask, half: int
    pub invert: bool
}

pub struct Raw {
    pub buttons: bool[64]
    pub axes: f32[16]
    pub hats: u8[4]
}

pub struct Mapping {
    pub buttons: Source[15]
    pub axes, positive, negative: Source[6]
}

pub struct Record {
    pub guid, name, platform: string
    pub mapping: Mapping
}

pub struct Sample {
    pub connected: bool
    pub id: u32
    pub name: u8[128]
    pub buttons: bool[15]
    pub axes: f32[6]
}

struct Entry {
    guid: string
    mapping: Mapping
}

pub struct Context {
    entries: list[Entry]
    ids: u32[4]
    maps: Mapping[4]
    mapped: bool[4]
}

pub fun empty_context() -> Context {
    return {}
}
file button_names: string[15] = {"a", "b", "x", "y", "back", "guide", "start", "leftstick", "rightstick", "leftshoulder", "rightshoulder", "dpup", "dpdown", "dpleft", "dpright"}
file axis_names: string[6] = {"leftx", "lefty", "rightx", "righty", "lefttrigger", "righttrigger"}

pub fun parse_source(text: &string) -> Source or string {
    s: Source
    t := text
    if strings.starts(t, "+") {
        s.half = 1
        t = t[1..]
    } else if strings.starts(t, "-") {
        s.half = -1
        t = t[1..]
    }
    if strings.ends(t, "~") {
        s.invert = true
        t = t[0..t.len - 1]
    }
    if t.len < 2 {
        return fail "gamepad: пустой источник"
    }
    if t[0] == u8(98) || t[0] == u8(97) {
        n := strings.parse_int(t[1..])?
        limit := t[0] == u8(98) ? 64 : 16
        if n < 0 || n >= limit {
            return fail "gamepad: индекс источника"
        }
        s.kind = t[0] == u8(98) ? SourceKind.Button : SourceKind.Axis
        s.index = n
    } else if t[0] == u8(104) {
        dot := strings.index(t, ".") or -1
        if dot < 2 {
            return fail "gamepad: hN.mask"
        }
        n := strings.parse_int(t[1..dot])?
        mask := strings.parse_int(t[dot + 1..])?
        if n < 0 || n >= 4 || mask < 1 || mask > 15 {
            return fail "gamepad: индекс или маска hat"
        }
        s.kind = SourceKind.Hat
        s.index = n
        s.mask = mask
    } else {
        return fail "gamepad: bN, aN или hN.mask"
    }
    return ok s
}

pub fun parse_mapping(line: &string) -> Record or string {
    fields := strings.split(strings.trim(line), ",")
    if fields.len < 2 || fields[0].len != 32 {
        return fail "gamepad: GUID из 32 hex цифр и имя"
    }
    for c in &fields[0] {
        if !((c >= 48 && c <= 57) || (c >= 97 && c <= 102) || (c >= 65 && c <= 70)) {
            return fail "gamepad: GUID не hex"
        }
    }
    out: Record = {guid: strings.to_lower(fields[0]), name: (fields[1]).clone()}
    for field in &fields[2..] {
        colon := strings.index(field, ":") or -1
        if colon < 1 {
            continue
        }
        target := field[0..colon]
        value := field[colon + 1..]
        if target == "platform" {
            out.platform = (value).clone()
            continue
        }
        half := 0
        if strings.starts(target, "+") {
            half = 1
            target = target[1..]
        } else if strings.starts(target, "-") {
            half = -1
            target = target[1..]
        }
        switch result_value in parse_source(value) {
        case fail:
            e := result_value

            continue

        case ok:
            source := result_value

            for i, name in &button_names {
                if target == name {
                    out.mapping.buttons[i] = source
                }
            }
            for i, name in &axis_names {
                if target == name {
                    if half > 0 {
                        out.mapping.positive[i] = source
                    } else if half < 0 {
                        out.mapping.negative[i] = source
                    } else {
                        out.mapping.axes[i] = source
                    }
                }
            }
        }
    }
    return ok out
}

// Configuration time only. First mapping wins; callers load their overrides first.
pub fun mappings(c: *Context, text: &string, platform: &string = "Linux") -> int {
    added := 0
    for line in &strings.split(text, "\n") {
        record := parse_mapping(line) or continue
        if !(record.platform == "" || record.platform == platform) {
            continue
        }
        c.entries.push({guid: (record.guid).clone(), mapping: record.mapping})
        added += 1
    }
    c.ids = {}
    return added
}

file fun source_value(source: &Source, raw: &Raw) -> f32 {
    switch source.kind {
    case None:
        return 0
    case Button:
        return source.index >= 0 && source.index < 64 && raw.buttons[source.index] ? f32(1) : f32(0)
    case Hat:
        return source.index >= 0 && source.index < 4 && (int(raw.hats[source.index]) & source.mask) != 0 ? f32(1) : f32(0)
    case Axis:
        if source.index < 0 || source.index >= 16 {
            return 0
        }
        v := raw.axes[source.index]
        if !(v >= -3.402823466e38 && v <= 3.402823466e38) {
            v = 0
        }
        if source.invert {
            v = -v
        }
        if source.half > 0 {
            return math.max(v, 0)
        }
        if source.half < 0 {
            return math.max(-v, 0)
        }
        return v
    }
    return 0
}

pub fun apply(mapping: &Mapping, raw: &Raw) -> Sample {
    out: Sample = {connected: true, id: 1}
    for i, source in &mapping.buttons {
        v := source_value(source, raw)
        out.buttons[i] = source.kind == SourceKind.Axis && source.half == 0 ? v > 0 : v > 0.5
    }
    for i, source in &mapping.axes {
        v := source_value(source, raw)
        trigger := i >= 4
        if trigger && source.kind == SourceKind.Axis && source.half == 0 {
            v = (v + 1) / 2
        }
        v += source_value(mapping.positive[i], raw) - source_value(mapping.negative[i], raw)
        out.axes[i] = math.clamp(v, trigger ? f32(0) : f32(-1), f32(1))
    }
    return out
}

// Custom hosts use the same transition rules as native polling. Disconnect emits
// releases, replacement never inherits held buttons, NaN/Inf axes become zero.
pub fun sample(pad: *input.Gamepad, value: &Sample, accumulate: bool = false) -> bool {
    changed := pad.connected != value.connected || pad.id != (value.connected ? value.id : u32(0))
    same := pad.connected && value.connected && pad.id == value.id
    for i in 0..15 {
        before := pad.buttons[i].down
        after := value.connected && value.buttons[i]
        pad.buttons[i] = input.button(down: after, pressed: (accumulate && pad.buttons[i].pressed) || (after && (!before || !same)), released: (accumulate && pad.buttons[i].released) || (before && (!after || !same)))
        changed = changed || before != after
    }
    for i in 0..6 {
        v := value.connected ? value.axes[i] : f32(0)
        if !(v >= -3.402823466e38 && v <= 3.402823466e38) {
            v = 0
        }
        v = math.clamp(v, i >= 4 ? f32(0) : f32(-1), f32(1))
        changed = changed || v != pad.axes[i]
        pad.axes[i] = v
    }
    pad.connected = value.connected
    pad.id = value.connected ? value.id : 0
    pad.name = value.connected ? value.name : u8[128]{}
    pad.name_len = 0
    for pad.name_len < 127 && pad.name[pad.name_len] != 0 {
        pad.name_len += 1
    }
    return changed
}

file fun resolve(c: *Context, slot: int, guid: &string, id: u32) {
    c.ids[slot] = id
    c.mapped[slot] = false
    // SDL GUIDs ignore CRC; prefer the same firmware version before fallback.
    if guid.len != 32 {
        return
    }
    for relaxed in 0..2 {
        for entry in &c.entries {
            g := (entry.guid).clone()
            if g[0..4] == guid[0..4] && g[8..12] == guid[8..12] && g[16..20] == guid[16..20] && (relaxed == 1 || g[24..28] == guid[24..28]) {
                c.maps[slot] = entry.mapping
                c.mapped[slot] = true
                return
            }
        }
    }
}

pub fun poll(c: *Context, state: *input.State, accumulate: bool = false) -> bool {
    changed := false
    unsafe {
        native.kg_pad_poll()
        for slot in 0..4 {
            p: native.kg_pad
            native.kg_pad_read(slot, addr(p))
            value: Sample = {connected: p.connected != 0, id: p.generation, name: p.name}
            if p.connected != 0 && p.raw != 0 {
                if c.ids[slot] != p.generation {
                    resolve(*c, slot, string(ptr[u8](addr(p.guid))), p.generation)
                }
                if c.mapped[slot] {
                    raw: Raw
                    for i in 0..64 {
                        raw.buttons[i] = p.buttons[i] != 0
                    }
                    raw.axes = p.axes
                    raw.hats = p.hats
                    value = apply(c.maps[slot], raw)
                    value.id = p.generation
                    value.name = p.name
                }
                else {
                    for i in 0..15 {
                        value.buttons[i] = p.state[i] > 0.5
                    }
                    for i in 0..6 {
                        value.axes[i] = p.state[15 + i]
                    }
                }
            } else {
                for i in 0..15 {
                    value.buttons[i] = p.state[i] > 0.5
                }
                for i in 0..6 {
                    value.axes[i] = p.state[15 + i]
                }
            }
            changed = sample(*state.gamepads[slot], value, accumulate) || changed
        }
    }
    return changed
}

pub fun close(c: *Context) {
    unsafe {
        native.kg_pad_close()
    }
    c.ids = {}
    c.mapped = {}
}
