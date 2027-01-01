package input

import "std:math"

fun pair[T: has touches](s: &T) -> Touch, Touch, bool {
    first := -1
    for i in 0..s.touches.len {
        if s.touches[i].released {
            continue
        }
        if first < 0 {
            first = i
        }
        else {
            return s.touches[first], s.touches[i], true
        }
    }
    return {}, {}, false
}

pub fun pinch[T: has touches](s: &T) -> f32 {
    a, b, ok := pair(s)
    if !ok || a.pressed || b.pressed {
        return 1
    }
    prev := b.previous - a.previous
    next := b.pos - a.pos
    d0 := math.sqrt(prev.x * prev.x + prev.y * prev.y)
    d1 := math.sqrt(next.x * next.x + next.y * next.y)
    return d0 > 1 ? d1 / d0 : 1
}

pub fun pan[T: has touches](s: &T) -> vec2 {
    a, b, ok := pair(s)
    if !ok || a.pressed || b.pressed {
        return {}
    }
    return (a.pos + b.pos - a.previous - b.previous) / 2
}

pub fun pinch_center[T: has touches, has pos](s: &T) -> vec2 {
    a, b, ok := pair(s)
    return ok ? (a.pos + b.pos) / 2 : s.pos
}

pub struct PinchMotion {
    pub center, pan: vec2
    pub factor: f32
    // Directed separation of the same two contacts at each end of the interval.
    pub before, after: vec2
}

fun pair_motion(a, b, end_a, end_b: vec2) -> PinchMotion? {
    if a == end_a && b == end_b {
        return none
    }
    center := (end_a + end_b) * 0.5
    before, after := b - a, end_b - end_a
    span := math.length(before)
    factor := span > 1 ? math.length(after) / span : f32(1)
    return PinchMotion{center: center, pan: center - (a + b) * 0.5, factor: factor, before: before, after: after}
}

// A slow frame may contain a complete pinch. Use the interval in which
// both fingers were on the screen, excluding any one-finger lead or tail.
pub fun pinch_motion(s: &State) -> PinchMotion? {
    if s.touches.len != 2 || s.pointer.canceled || s.suspended {
        return none
    }
    a, b := s.touches[0], s.touches[1]
    if !a.pressed && !b.pressed && !a.released && !b.released {
        return pair_motion(a.previous, b.previous, a.pos, b.pos)
    }
    live: bool[2] = {!a.pressed, !b.pressed}
    current: vec2[2] = {a.previous, b.previous}
    origin := current
    paired := live[0] && live[1]
    for sample in &s.samples {
        if sample.kind == Kind.TouchCancel {
            return none
        }
        i := sample.id == a.id ? 0 : sample.id == b.id ? 1 : -1
        if i < 0 {
            continue
        }
        current[i] = sample.pos
        if sample.kind == Kind.TouchBegin {
            live[i] = true
            if live[1 - i] {
                origin = current
                paired = true
            }
        } else if sample.kind == Kind.TouchEnd {
            if paired {
                break
            }
            live[i] = false
        }
    }
    if !paired {
        return none
    }
    return pair_motion(origin[0], origin[1], current[0], current[1])
}
