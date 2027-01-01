package mobile

import "std:math"
import "input"
import "viewport"

// All distances are in viewport units and dt is in seconds.
pub struct Slide {
    pub value: f32
    pub opened, dragging: bool
    velocity, start, last: f32
    tracking, rejected, moved, first_tick: bool
}

pub fun present(slide: *Slide, opened: bool) {
    if slide.opened != opened || slide.dragging {
        slide.first_tick = true
    }
    if slide.dragging {
        slide.velocity = 0
    }
    slide.opened = opened
    slide.dragging = false
    slide.tracking = false
}

pub fun grab(slide: *Slide) {
    slide.start = slide.value
    slide.last = slide.value
    slide.velocity = 0
    slide.dragging = true
}

// Positive displacement reveals the surface. span is the distance between stops.
pub fun drag(slide: *Slide, displacement, span, dt: f32) {
    if !slide.dragging || span <= 0 {
        return
    }
    slide.value = math.clamp(slide.start + displacement / span, f32(0), f32(1))
    if dt > 0 {
        sample := math.clamp((slide.value - slide.last) / dt, f32(-12), f32(12))
        slide.velocity += (sample - slide.velocity) * (1 - math.exp(-40 * dt))
    }
    slide.last = slide.value
}

pub fun release(slide: *Slide, canceled: bool = false) {
    if !slide.dragging {
        return
    }
    slide.dragging = false
    slide.first_tick = true
    if canceled {
        slide.velocity = 0
    } else {
        slide.opened = slide.value + slide.velocity * 0.12 >= 0.5
    }
}

// The travel vector points from the closed position to the open position.
pub fun handle(slide: *Slide, box: &viewport.Rect, travel: vec2, s: &input.State, dt: f32) -> bool {
    span := math.length(travel)
    if interrupted(s) || span < 1 {
        slide.tracking = false
        release(*slide, true)
        return false
    }
    if s.pointer.pressed {
        slide.tracking = inside(box, s.press_pos)
        slide.rejected = false
        slide.moved = false
        if slide.tracking {
            grab(*slide)
        }
    }
    if !slide.tracking {
        return false
    }
    distance := s.pos - s.press_pos
    along := (distance.x * travel.x + distance.y * travel.y) / span
    across := (distance.x * travel.y - distance.y * travel.x) / span
    if !slide.moved && math.abs(across) > 6 && math.abs(across) > math.abs(along) {
        slide.rejected = true
    }
    if !slide.rejected && (math.abs(along) > 6 || slide.moved) {
        slide.moved = true
        drag(*slide, along, span, dt)
    }
    if s.pointer.released || !s.pointer.down {
        slide.tracking = false
        if s.pointer.released && !slide.rejected && math.length(distance) <= 6 && !slide.moved && inside(box, s.pos) {
            present(*slide, !slide.opened)
        } else {
            release(*slide, slide.rejected || !s.pointer.released || !slide.moved)
        }
    }
    return true
}

// A critically damped spring has the same trajectory at different refresh rates.
pub fun step(slide: *Slide, dt: f32, motion: bool = true) -> bool {
    if slide.dragging {
        return false
    }
    goal: f32 = slide.opened ? 1 : 0
    // On wake, dt can include the entire idle interval before the input event.
    first := slide.first_tick
    slide.first_tick = false
    if motion && (goal != slide.value || slide.velocity != 0) {
        if first || !(dt > 0) {
            return true
        }

        delta := slide.value - goal
        rate := slide.velocity + 22 * delta
        decay := math.exp(-22 * dt)
        slide.value = math.clamp(goal + (delta + rate * dt) * decay, f32(0), f32(1))
        slide.velocity = (slide.velocity - 22 * rate * dt) * decay
        if math.abs(slide.value - goal) > 0.001 || math.abs(slide.velocity) > 0.015 {
            return true
        }
    }
    slide.value = goal
    slide.velocity = 0
    return false
}

pub struct Scroll {
    pub offset: f32
    velocity, origin, last: f32
    captured, moved, interrupted: bool
}

pub struct ScrollEvent {
    pub tapped, moving: bool
}

pub fun inside(box: &viewport.Rect, point: vec2) -> bool {
    return point.x >= box.x && point.y >= box.y && point.x < box.x + box.w && point.y < box.y + box.h
}

pub fun interrupted(s: &input.State) -> bool {
    if !s.focused || s.suspended || s.pointer.canceled {
        return true
    }
    fingers := 0
    for finger in &s.touches {
        if !finger.released {
            fingers += 1
        }
    }
    return fingers > 1
}

// Own the gesture from pointer down to release, including outside the viewport.
pub fun scroll(list: *Scroll, box: &viewport.Rect, content_height: f32, s: &input.State, dt: f32,
    fling: f32 = 1) -> ScrollEvent {
    maximum := math.max(f32(0), content_height - box.h)
    list.offset = math.clamp(list.offset, f32(0), maximum)
    if interrupted(s) {
        list.captured = false
        list.velocity = 0
        return {}
    }
    seconds := math.clamp(dt, f32(0), f32(0.25))
    if s.pointer.pressed {
        list.captured = inside(box, s.press_pos)
        list.interrupted = math.abs(list.velocity) > 0
        list.origin = list.offset
        list.last = s.press_pos.y
        list.velocity = 0
        list.moved = false
    }
    if s.wheel.y != 0 && inside(box, s.pos) {
        list.offset = math.clamp(list.offset - s.wheel.y * 40, f32(0), maximum)
        list.velocity = 0
        list.captured = false
    }
    if list.captured {
        distance := s.press_pos.y - s.pos.y
        list.moved = list.moved || math.length(s.pos - s.press_pos) > 6
        if list.moved {
            list.offset = math.clamp(list.origin + distance, f32(0), maximum)
            if seconds > 0 {
                speed := math.clamp((list.last - s.pos.y) / seconds, f32(-5000), f32(5000))
                list.velocity += (speed - list.velocity) * (1 - math.exp(-30 * seconds))
            }
        }
        list.last = s.pos.y
        if s.pointer.released || !s.pointer.down {
            list.captured = false
            if s.pointer.released {
                list.velocity *= fling
            }
            return {tapped: s.pointer.released && !list.moved && !list.interrupted && inside(box, s.pos), moving: list.velocity != 0}
        }
    } else if list.velocity != 0 {
        decay := math.exp(-6 * seconds)
        list.offset = math.clamp(list.offset + list.velocity * (1 - decay) / 6, f32(0), maximum)
        list.velocity *= decay
        if math.abs(list.velocity) < 12 || list.offset <= 0 || list.offset >= maximum {
            list.velocity = 0
        }
    }
    return {moving: !list.captured && list.velocity != 0}
}
