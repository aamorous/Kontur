// Thumb controls use the same resolved circles for drawing and input.
// Offsets are safe-area points from the chosen bottom corner. Mirroring
// swaps corners and leaves the distance from the edge intact.
package touchlayout

import "std:math"
import "std:binary"

pub const MAX = 12
pub const DEFAULT_RADIUS: f32 = 57
pub const MIN_STEP = -3
pub const MAX_STEP = 7

pub struct Button {
    pub offset: vec2
    pub radius: f32
    pub left: bool
}

pub struct Pattern {
    pub keys: Button[MAX]
    pub count, stick: int
    pub bottom, header: f32
    // Extra hit area while a gesture is active, e.g. an ability cancel target.
    pub clearance: f32[MAX]
    // Optional space attached to key zero, for a target portrait.
    pub badge: bool
}

pub struct Area {
    pub left, top, right, bottom: f32
    pub portrait: bool
}

pub struct Change {
    pub x, y, step: int
}

pub struct Layout {
    pub values: Change[MAX]
}

pub struct Saved {
    pub modes: Layout[2]
    pub fixed: bool
    pub choice: int
}

pub struct Circle {
    pub p: vec2
    pub r: f32
}

pub struct Deck {
    pub keys: Circle[MAX]
    pub badge: Circle
    pub count: int
    pub fallback: bool
}

struct Record {
    version, count: int
    saved: Saved
}

pub fun encode(saved: &Saved, count: int) -> string {
    return binary.encode_compact(Record{version: 1, count: count, saved: saved})
}

pub fun decode(bytes: &string, count: int) -> Saved {
    record: Record
    switch binary.decode_compact(bytes, *record, max_alloc: 1024) {
    case fail:
        return {}
    case ok:
        if record.version != 1 || record.count != count || count < 1 || count > MAX {
            return {}
        }
        for mode in &record.saved.modes {
            for delta in &mode.values {
                if delta.step < MIN_STEP || delta.step > MAX_STEP || delta.x < -2048 || delta.x > 2048 || delta.y < -2048 || delta.y > 2048 {
                    return {}
                }
            }
        }
        return record.saved
    }
}

pub fun scale(step: int) -> f32 = 1 + f32(math.clamp(step, MIN_STEP, MAX_STEP)) * 0.05

pub fun corner(area: &Area, left: bool, p: vec2) -> vec2 = {left ? area.left + p.x : area.right - p.x, area.bottom - p.y}

pub fun badge_for(key: Circle) -> Circle {
    return {p: key.p + vec2{-1.405, -0.115} * key.r, r: key.r * 0.371 + 3.4}
}

fun resolve(area: &Area, pattern: &Pattern, id: int, delta: Change) -> Circle {
    key := pattern.keys[id]
    r := math.max(f32(16.5), key.radius * scale(delta.step))
    offset := key.offset + vec2{f32(delta.x), f32(delta.y)}
    width := area.right - area.left
    reserve := id == pattern.stick ? r + 7 : r + 2
    // Keep space for the score, map and pause control at the top.
    top := math.max(pattern.header, id == pattern.stick ? f32(211) : area.portrait ? f32(164) : f32(126))
    max_y := math.max(key.offset.y, area.bottom - area.top - top - r)
    min_y := pattern.bottom + r + 1
    inner := width * (area.portrait ? f32(0.607) : f32(0.465))
    edge := id == pattern.stick ? math.min(width * 0.423, f32(326)) : inner
    if pattern.badge && id == 0 {
        edge -= 0.792 * r + 4
    }
    max_x := math.max(key.offset.x, edge - r)
    if id == pattern.stick {
        // Both a fixed pad and its floating alternative must start out
        // of reach of the shop and mini-map, even on a tablet.
        max_y = math.min(max_y, area.portrait ? f32(357) : f32(254))
    }
    offset.x = math.clamp(offset.x, reserve, math.max(reserve, max_x))
    offset.y = math.clamp(offset.y, min_y, math.max(min_y, max_y))
    return {p: corner(area, key.left, offset), r: r}
}

pub fun overlaps(a, b: Circle, pad: f32 = 4) -> bool {
    delta := a.p - b.p
    span := a.r + b.r + pad
    return math.dot(delta, delta) < span * span
}

pub fun fits(d: &Deck, pattern: &Pattern) -> bool {
    for k in 0..d.count {
        p := d.keys[k]
        for j in 0..k {
            gap := math.max(f32(4), pattern.clearance[k] + pattern.clearance[j])
            if overlaps(p, d.keys[j], gap) {
                return false
            }
        }
        if pattern.badge && k != 0 && overlaps(p, d.badge, math.max(f32(1), pattern.clearance[k])) {
            return false
        }
    }
    return true
}

fun resolve_all(area: &Area, pattern: &Pattern, layout: &Layout) -> Deck {
    d := Deck{count: pattern.count}
    for k in 0..d.count {
        d.keys[k] = resolve(area, pattern, k, layout.values[k])
    }
    if pattern.badge {
        d.badge = badge_for(d.keys[0])
    }
    return d
}

pub fun arrange(area: &Area, pattern: &Pattern, layout: &Layout) -> Deck {
    d := resolve_all(area, pattern, layout)
    if fits(d, pattern) {
        return d
    }
    // When a narrower safe area cannot contain a saved spread, use the
    // standard arrangement without erasing the original from storage.
    standard := resolve_all(area, pattern, {})
    standard.fallback = true
    return standard
}

pub fun hit(d: &Deck, p: vec2, skip: int = -1, other: int = -1, margin: f32 = 5.01) -> int {
    best, found := margin, -1
    for k in 0..d.count {
        if k == skip || k == other {
            continue
        }
        distance := math.length(p - d.keys[k].p) - d.keys[k].r
        if distance < best {
            found, best = k, distance
        }
    }
    return found
}

// Move and resize as one transaction. A rejected change does not steal
// another action's input. Store the clamped position, not the overshoot.
pub fun change(layout: *Layout, area: &Area, pattern: &Pattern, id: int, pos: vec2, step: int) -> bool {
    if id < 0 || id >= pattern.count || step < MIN_STEP || step > MAX_STEP {
        return false
    }
    key := pattern.keys[id]
    local := vec2{key.left ? pos.x - area.left : area.right - pos.x, area.bottom - pos.y} - key.offset
    requested := Change{int(math.round(local.x)), int(math.round(local.y)), step}
    circle := resolve(area, pattern, id, requested)
    real := vec2{key.left ? circle.p.x - area.left : area.right - circle.p.x, area.bottom - circle.p.y} - key.offset
    // A smaller window may show a fallback. The first successful edit
    // must start from those visible circles. Rejection keeps the old save.
    trial := fits(resolve_all(area, pattern, layout), pattern) ? layout : Layout{}
    trial.values[id] = {int(math.round(real.x)), int(math.round(real.y)), step}
    candidate := resolve_all(area, pattern, trial)
    if !fits(candidate, pattern) {
        return false
    }
    layout = trial
    return true
}
