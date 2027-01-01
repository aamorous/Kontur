package model

import "std:time"
import "framebudget"
import "engine:internal/gfx"

// One meter per active scene. Read the completed command stream before
// gfx.begin_frame resets its counters. Several camera views sharing the
// device will observe one frame, including UI, shadows and post effects.
pub struct Meter {
    pub quality: framebudget.Auto
    previous: i64
    serial: u64
    started: bool
}

fun measure(m: *Meter, stats: gfx.Stats, now: i64, active: bool) -> bool {
    if !active {
        m.started = false
        framebudget.pause(*m.quality)
        return false
    }
    if m.started && stats.frame == m.serial {
        return false
    }
    dt := m.started && now > m.previous ? f32(now - m.previous) / 1000000000 : f32(0)
    m.started = true
    m.previous = now
    m.serial = stats.frame
    return framebudget.observe(*m.quality, {frame: stats.frame, triangles: stats.triangles, seconds: dt, gpu_frame: stats.gpu_frame, gpu_ns: stats.gpu_ns})
}

// Counters cover every pass submitted on this device, including UI and
// draws from other cameras. Leave the renderer's device handle private.
pub fun frame_stats(r: &Renderer) -> gfx.Stats = gfx.stats(r.gpu)

// Returns true on a target change. Disable while seeking, loading assets
// or leaving the application so those delays are not treated as GPU work.
pub fun monitor(m: *Meter, r: &Renderer, active: bool = true) -> bool {
    return measure(*m, frame_stats(r), time.now(), active)
}

// Opt-in for one 3D view. A device without asynchronous timestamp queries
// keeps the caller's manual scale. Setting fps to zero restores that scale.
pub fun dynamic_resolution(r: *Renderer, fps: int, minimum: f32 = 0.625) -> bool {
    if fps == 0 {
        if framebudget.dynamic(r.resolution) && !gfx.timing(r.gpu, false) {
            return false
        }
        r.resolution = {}
        return true
    }
    config := framebudget.resolution(fps, minimum) or return false
    if r.resources_closed || r.gpu == gfx.empty_device() || (!framebudget.dynamic(r.resolution) && !gfx.timing(r.gpu, true)) {
        return false
    }
    r.resolution = config
    framebudget.restart(*r.resolution, gfx.stats(r.gpu).frame)
    return true
}

pub fun current_scale(r: &Renderer) -> f32 {
    return framebudget.dynamic(r.resolution) ? framebudget.scale(r.resolution) : r.render_scale
}

fun adjust_resolution(r: *Renderer) {
    s := gfx.stats(r.gpu)
    _ = framebudget.adjust(*r.resolution, s.frame, s.gpu_frame, s.gpu_ns, time.now())
}
