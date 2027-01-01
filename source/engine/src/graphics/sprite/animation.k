package sprite

import "std:math"
import "viewport"
import "engine:internal/render"

// Frame indices must remain exact in the f64 playback phase.
pub const MaxFrames = 9007199254740991

pub struct Anim {
    pub image: Image
    pub frames: int
    pub fps: f32
    pub loop: bool
    pub row: int
    pub frame_w, frame_h: f32
}

pub fun animation(picture: &Image, frames: int, fps: f32, loop: bool = true) -> Anim {
    return {
        image: picture, frames: math.clamp(frames, 1, MaxFrames), fps: fps >= 0 && fps < 1e6 ? fps : f32(0), loop: loop
    }
}

pub fun sheet_row(picture: &Image, frame_w, frame_h: f32, row, frames: int, fps: f32, loop: bool = true) -> Anim {
    a := animation(picture, frames, fps, loop)
    a.row = math.max(row, 0)
    a.frame_w = math.max(frame_w, f32(0))
    a.frame_h = math.max(frame_h, f32(0))
    return a
}

pub fun advance(s: *Store, dt: f32) {
    if dt >= 0 && dt < 1e6 {
        s.now += f64(dt)
    }
}

file fun frame_size(a: &Anim) -> vec2 {
    return a.frame_w > 0 ? vec2{a.frame_w, a.frame_h} : vec2{a.image.size.x / f32(math.max(a.frames, 1)), a.image.size.y}
}

pub fun anim_create(s: *Store, a: &Anim, x: f32 = 0, y: f32 = 0, z: int = 0) -> Handle or string {
    h := create(*s, a.image, x, y)?
    anim_play(*s, h, a)?
    s.items[h].z = z
    return ok h
}

pub fun anim_play(s: *Store, h: &Handle, a: &Anim) -> void or string {
    key := h
    if !s.items.has(key) {
        return fail "sprite.anim_play: устаревшая ручка"
    }
    if !(a.frames >= 1 && a.frames <= MaxFrames && a.fps >= 0 && a.fps < 1e6 && a.row >= 0 && a.frame_w >= 0 && a.frame_w < 1e8 && a.frame_h >= 0 && a.frame_h < 1e8) {
        return fail "sprite.anim_play: неверные параметры анимации"
    }
    old := s.items[key]
    before := old.animation.frames > 0 ? frame_size(old.animation) : old.image.size
    size := frame_size(a)
    if old.image.texture == {} || (old.w == before.x && old.h == before.y) {
        s.items[key].w = size.x
        s.items[key].h = size.y
    }
    s.items[key].image = a.image
    s.items[key].animation = a
    s.items[key].frame = 0
    s.items[key].started = s.now
    s.items[key].src = {}
    s.items[key].rate = a.fps
    s.items[key].phase = 0
    return ok
}

pub fun anim_is(s: &Store, h: &Handle, a: &Anim) -> bool {
    key := h
    if !s.items.has(key) {
        return false
    }
    return s.items[key].animation == a
}

pub fun current_frame(s: &Store, h: &Handle) -> int {
    key := h
    if !s.items.has(key) {
        return 0
    }
    return frame_at(s.items[key], s.now)
}

fun frame_at(v: &Sprite, now: f64) -> int {
    a := v.animation
    if a.frames <= 1 {
        return 0
    }
    if a.fps <= 0 {
        return v.frame % a.frames
    }
    elapsed := math.max((now - v.started) * f64(a.fps) + v.phase, f64(0))
    // Reduce while still floating point: long-running loops cannot overflow int.
    if a.loop {
        return int(elapsed - math.floor(elapsed / f64(a.frames)) * f64(a.frames))
    }
    return elapsed >= f64(a.frames - 1) ? a.frames - 1 : int(elapsed)
}

pub fun anim_restart(s: *Store, h: &Handle) {
    key := h
    if s.items.has(key) {
        s.items[key].frame = 0
        s.items[key].started = s.now
        s.items[key].phase = 0
    }
}

pub fun anim_stop(s: *Store, h: &Handle) {
    key := h
    if !s.items.has(key) {
        return
    }
    frame := current_frame(s, h)
    phase := playhead(s, h)
    s.items[key].frame = frame
    s.items[key].phase = phase
    s.items[key].animation.fps = 0
}

fun playhead(s: &Store, h: &Handle) -> f64 {
    v := s.items[h]
    if v.animation.frames < 1 {
        return 0
    }
    phase := v.animation.fps > 0 ? math.max((s.now - v.started) * f64(v.animation.fps) + v.phase, f64(0)) : v.phase
    return v.animation.loop ? math.mod(phase, f64(v.animation.frames)) : math.min(phase, f64(v.animation.frames))
}

// The local playhead: loops wrap, one-shots clamp to their duration.
pub fun anim_time(s: &Store, h: &Handle) -> f64 {
    if !s.items.has(h) {
        return 0
    }
    v := s.items[h]
    rate := v.rate
    if v.animation.frames < 1 || rate <= 0 {
        return 0
    }
    return playhead(s, h) / f64(rate)
}

pub fun anim_seek(s: *Store, h: &Handle, seconds: f64) -> void or string {
    if !s.items.has(h) {
        return fail "sprite.anim_seek: устаревшая ручка"
    }
    v := s.items[h]
    if v.animation.frames < 1 || !(seconds >= 0 && seconds <= 1e30) || (v.rate <= 0 && seconds != 0) {
        return fail "sprite.anim_seek: нужна анимация, конечное неотрицательное время и положительный fps для времени > 0"
    }
    phase := seconds * f64(v.rate)
    frame := 0
    if v.rate > 0 {
        phase = v.animation.loop ? math.mod(phase, f64(v.animation.frames)) : math.min(phase, f64(v.animation.frames))
        frame = int(math.min(math.floor(phase), f64(v.animation.frames - 1)))
    }
    s.items[h].frame = frame
    s.items[h].phase = phase
    s.items[h].started = s.now
    s.items[h].src = {}
    return ok
}

// Select a zero-based frame while retaining the current playing/paused state.
pub fun anim_set_frame(s: *Store, h: &Handle, frame: int) -> void or string {
    if !s.items.has(h) {
        return fail "sprite.anim_set_frame: устаревшая ручка"
    }
    v := s.items[h]
    if frame < 0 || frame >= v.animation.frames {
        return fail "sprite.anim_set_frame: кадр вне анимации"
    }
    // Keep the selected frame exact; dividing and multiplying by a fractional
    // rate can otherwise round just below the requested frame boundary.
    s.items[h].frame = frame
    s.items[h].phase = f64(frame)
    s.items[h].started = s.now
    s.items[h].src = {}
    return ok
}

pub fun anim_resume(s: *Store, h: &Handle) -> void or string {
    if !s.items.has(h) {
        return fail "sprite.anim_resume: устаревшая ручка"
    }
    if s.items[h].animation.frames < 1 {
        return fail "sprite.anim_resume: нет анимации"
    }
    if s.items[h].animation.fps <= 0 && s.items[h].rate > 0 {
        s.items[h].started = s.now
        s.items[h].animation.fps = s.items[h].rate
    }
    return ok
}

pub fun anim_done(s: &Store, h: &Handle) -> bool {
    key := h
    if !s.items.has(key) {
        return false
    }
    v := s.items[key]
    a := v.animation
    return !a.loop && a.fps > 0 && (s.now - v.started) * f64(a.fps) + v.phase >= f64(a.frames)
}

pub fun source(s: &Store, h: &Handle) -> viewport.Rect {
    key := h
    if !s.items.has(key) {
        return {}
    }
    return source_rect(s.items[key], s.now)
}

fun source_rect(v: &Sprite, now: f64) -> viewport.Rect {
    if v.image.size.x <= 0 || v.image.size.y <= 0 {
        return {}
    }
    r: viewport.Rect = {0, 0, v.image.size.x, v.image.size.y}
    a := &v.animation
    if v.src.w > 0 {
        r = v.src
    }
    else if a.frame_w > 0 {
        r = {a.frame_w * f32(frame_at(v, now)), a.frame_h * f32(a.row), a.frame_w, a.frame_h}
    }
    else if a.frames > 1 {
        r.w /= f32(a.frames)
        r.x = r.w * f32(frame_at(v, now))
    } else {
        return {0, 0, 1, 1}
    }
    return {
        r.x / v.image.size.x, r.y / v.image.size.y, r.w / v.image.size.x, r.h / v.image.size.y
    }
}
