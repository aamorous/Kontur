// The engine draws and measures the common panel for the application.
package profile

import "std:math"
import "shape"
import "font"
import "engine:internal/render"
import "input"
import "viewport"

pub fun panel(width, height: f32) -> viewport.Rect {
    w := math.max(math.min(width - 16, f32(460)), f32(1))
    return {
        math.max(width - w - 8, f32(0)), 8, w, math.max(math.min(height - 16, f32(580)), f32(1))
    }
}

fun rect_scale(r: &viewport.Rect, scale: f32) -> viewport.Rect {
    return {
        r.x * scale, r.y * scale, r.w * scale, r.h * scale
    }
}

pub fun badge(area: &viewport.Rect, scale: f32 = 1, origin: vec2? = none) -> viewport.Rect {
    unit := scale > 0 ? scale : f32(1)
    r := rect_scale(area, 1 / unit)
    w := math.max(math.min(r.w - 16, f32(208)), f32(0))
    h := math.max(math.min(r.h - 16, f32(32)), f32(0))
    point := origin or vec2{ (r.x + r.w - w - 8) * unit, (r.y + 8) * unit}
    return {point.x, point.y, w * unit, h * unit}
}

fun inside(r: &viewport.Rect, p: &vec2) -> bool {
    return p.x >= r.x && p.y >= r.y && p.x < r.x + r.w && p.y < r.y + r.h
}

// Return true when the panel owns the gesture. Hovering leaves keyboard input available to the app.
pub fun interact(s: &input.State, width, height: f32, badge_area: &viewport.Rect? = none, scale: f32 = 1,
    badge_origin: vec2? = none) -> bool {
    if !on() && badge_area == none {
        state.capture = false
        state.dragging = false
        return false
    }
    if !s.focused || s.suspended || s.pointer.canceled {
        state.capture = false
        state.dragging = false
        return false
    }
    unit := scale > 0 ? scale : f32(1)
    pos, press := s.pos / unit, s.press_pos / unit
    r := panel(width / unit, height / unit)
    compact := !on()
    if compact {
        r = rect_scale(badge(badge_area or viewport.Rect{}, unit, badge_origin), 1 / unit)
        if r.w <= 0 || r.h <= 0 {
            return false
        }
        r = {r.x - 6, r.y - 6, r.w + 12, r.h + 12}
    }
    captured := state.capture
    if s.pointer.pressed {
        state.capture = inside(r, press)
        state.dragging = false
        state.press_at = press
        captured = state.capture
        state.capture_badge = compact
    }
    if state.capture && math.length(pos - state.press_at) > 8 {
        state.dragging = true
    }
    if state.capture && s.pointer.released {
        if !state.dragging && inside(r, pos) {
            if state.capture_badge {
                set_enabled(true)
            } else if pos.y < r.y + 34 {
                if pos.x > r.x + r.w - 36 {
                    set_enabled(false)
                }
                else if pos.x > r.x + r.w - 130 {
                    pause(!paused())
                }
            }
        }
        state.capture = false
    }
    return captured || (inside(r, pos) && s.wheel != vec2{})
}

pub fun paint(c: *shape.Canvas, face: &font.Face, atlas: &render.Texture, width, height: f32, badge_area: &viewport.Rect? = none, scale: f32 = 1, badge_origin: vec2? = none) -> void or string {
    if !on() {
        if area := badge_area {
            return paint_badge(*c, face, atlas, area, scale, badge_origin)
        }
        return ok
    }
    state.labels.memory.reset()
    unit := scale > 0 ? scale : f32(1)
    r := panel(width / unit, height / unit)
    shape.save(*c)
    defer _ = shape.restore(*c)
    shape.screen_space(*c)
    shape.scale(*c, {unit, unit})
    shape.clip(*c, rect_scale(r, unit))
    shape.rect(*c, r, {0.055, 0.071, 0.094, 0.97})
    shape.rect_lines(*c, r, 1, {0.28, 0.36, 0.43, 1})
    ink := vec4{0.87, 0.91, 0.96, 1}
    muted := vec4{0.56, 0.65, 0.73, 1}
    cyan := vec4{0.34, 0.83, 0.87, 1}
    orange := vec4{1, 0.68, 0.30, 1}
    x, y := r.x + 12, r.y + 11
    font.text(*c, face, atlas, {x, y}, "KENGINE / PROFILER", 17, cyan)?
    font.text(*c, face, atlas, {r.x + r.w - 126, y + 1}, paused() ? "Resume" : "Pause", 14, ink)?
    font.text(*c, face, atlas, {r.x + r.w - 27, y - 1}, "×", 20, ink)?
    y += 30
    info := summary()
    f := sample() or Frame{gpu_ms: -1}
    state.labels.text = "FPS {info.fps:.1}   interval {info.interval_avg:.2} ms"
    font.text(*c, face, atlas, {x, y}, state.labels.text, 15, ink)?
    y += 21
    state.labels.text = "CPU {f.cpu_ms:.2} ms   avg {info.cpu_avg:.2}   p95 {info.cpu_p95:.2}   max {info.cpu_peak:.2}"
    font.text(*c, face, atlas, {x, y}, state.labels.text, 14, ink)?
    y += 21
    if state.last_gpu_frame > 0 {
        gpu := state.last_gpu_ms
        id := state.last_gpu_frame
        state.labels.text = "GPU {gpu:.2} ms  (submission #{id}, async)"
        font.text(*c, face, atlas, {x, y}, state.labels.text, 14, orange)?
    } else {
        font.text(*c, face, atlas, {x, y}, f.gpu_supported ? "GPU — pending async result" : "GPU — unavailable on this backend", 14, muted)?
    }
    y += 21
    state.labels.text = "draw {f.draws}   vertices {f.vertices}   indices {f.indices}"
    font.text(*c, face, atlas, {x, y}, state.labels.text, 14, ink)?
    y += 21
    if f.backend_stats {
        kb := f32(f.upload_bytes) / 1024
        state.labels.text = "state changes {f.state_changes}   upload {kb:.1} KiB/frame"
        font.text(*c, face, atlas, {x, y}, state.labels.text, 14, ink)?
    } else {
        font.text(*c, face, atlas, {x, y}, "state changes —   backend uploads —", 14, muted)?
    }
    y += 21
    mib := f32(f.queue_bytes) / (1024 * 1024)
    state.labels.text = "queue capacity {mib:.2} MiB   swap {f.wait_ms:.2} ms   busy {f.busy_frames}"
    font.text(*c, face, atlas, {x, y}, state.labels.text, 13, muted)?
    y += 21
    cpu_used := f32(f.cpu_arena_used) / 1024
    cpu_reserved := f32(f.cpu_arena_reserved) / 1024
    cpu_peak := f32(f.cpu_arena_peak) / 1024
    state.labels.text = "CPU arena {cpu_used:.0}/{cpu_reserved:.0} KiB  peak {cpu_peak:.0}  +{f.cpu_arena_growths_frame} blocks"
    font.text(*c, face, atlas, {x, y}, state.labels.text, 13, ink)?
    y += 21
    if f.backend_stats {
        flight_used := f32(f.flight_arena_used) / (1024 * 1024)
        flight_reserved := f32(f.flight_arena_reserved) / (1024 * 1024)
        flight_peak := f32(f.flight_arena_peak) / (1024 * 1024)
        state.labels.text = "Flight arenas {flight_used:.2}/{flight_reserved:.2} MiB  peak {flight_peak:.2}"
        font.text(*c, face, atlas, {x, y}, state.labels.text, 13, ink)?
    } else {
        font.text(*c, face, atlas, {x, y}, "Flight arenas — backend metrics unavailable", 13, muted)?
    }
    y += 21
    state.labels.text = "GPU slots {f.in_flight}/{f.frame_slots}  completed #{f.completed_frame}"
    font.text(*c, face, atlas, {x, y}, state.labels.text, 13, muted)?
    y += 24
    graph: viewport.Rect = {x, y, r.w - 24, 76}
    shape.rect(*c, graph, {0.025, 0.039, 0.055, 1})
    maximum := f32(20)
    for i in 0..state.count {
        item := state.frames[(state.next + HISTORY - 1 - i) % HISTORY]
        maximum = math.max(maximum, math.min(math.max(item.cpu_ms, item.gpu_ms), f32(100)))
    }
    for line in 0..2 {
        threshold := line == 0 ? f32(8.333333) : f32(16.666667)
        gy := graph.y + graph.h * (1 - threshold / maximum)
        shape.line(*c, {graph.x, gy}, {graph.x + graph.w, gy}, 1, {0.2, 0.28, 0.33, 1})
    }
    step := graph.w / f32(HISTORY)
    for i in 0..state.count {
        item := state.frames[(state.next + HISTORY - state.count + i) % HISTORY]
        gx := graph.x + f32(HISTORY - state.count + i) * step
        ch := math.min(item.cpu_ms / maximum, f32(1)) * graph.h
        shape.rect(*c, {gx, graph.y + graph.h - ch, math.max(step, f32(1)), ch}, cyan)
        if item.gpu_ms >= 0 {
            gy := graph.y + graph.h * (1 - math.min(item.gpu_ms / maximum, f32(1)))
            shape.rect(*c, {gx, gy, math.max(step, f32(1)), 2}, orange)
        }
    }
    y += 82
    font.text(*c, face, atlas, {x, y}, "240 frames: CPU cyan / GPU orange; 120 / 60 FPS budget", 12, muted)?
    y += 23
    font.text(*c, face, atlas, {x, y}, "section                  avg / max ms       self     calls", 13, muted)?
    y += 20
    order: int[SECTIONS]
    for i in 0..state.section_count {
        at := i
        for at > 0 && state.sections[order[at - 1]].value.avg_ms < state.sections[i].value.avg_ms {
            order[at] = order[at - 1]
            at -= 1
        }
        order[at] = i
    }
    for row in 0..math.min(state.section_count, 12) {
        if y + 34 > r.y + r.h {
            break
        }
        id := order[row]
        value := state.sections[id].value
        shape.save(*c)
        shape.clip(*c, {x, y, graph.w * 0.40, 20})
        font.text(*c, face, atlas, {x, y}, state.sections[id].name, 13, ink)?
        shape.restore(*c)?
        state.labels.text = "{value.avg_ms:.2} / {value.peak_ms:.2}   {value.self_ms:.2}   {value.calls}"
        font.text(*c, face, atlas, {x + graph.w * 0.42, y}, state.labels.text, 13, ink)?
        y += 20
    }
    font.text(*c, face, atlas, {x, r.y + r.h - 21}, f.backend_stats ? "F3 close | F4 pause | CPU excludes swap/vsync" : "F3 close | F4 pause | CPU includes driver/present", 12, muted)?
    return ok
}

fun paint_badge(c: *shape.Canvas, face: &font.Face, atlas: &render.Texture, area: &viewport.Rect, scale: f32, origin: vec2?) -> void or string {
    unit := scale > 0 ? scale : f32(1)
    r := rect_scale(badge(area, unit, origin), 1 / unit)
    if r.w <= 0 || r.h <= 0 {
        return ok
    }
    state.labels.memory.reset()
    rate := fps()
    state.labels.text = "FPS: {rate:.0}   DC: {draw_calls()}"
    shape.save(*c)
    defer _ = shape.restore(*c)
    shape.screen_space(*c)
    shape.scale(*c, {unit, unit})
    shape.clip(*c, rect_scale(r, unit))
    shape.rect(*c, r, {0.055, 0.071, 0.094, 0.9})
    return font.text(*c, face, atlas, {r.x + 10, r.y + 8}, state.labels.text, 14, {0.87, 0.91, 0.96, 1})
}

// Text scratch is separate from geometry and is reset before every panel paint.
pub fun memory() -> shape.Memory {
    return {
        used: state.labels.memory.used(), reserved: state.labels.memory.reserved(), peak: state.labels.memory.peak(), growths: state.labels.memory.growths()
    }
}
