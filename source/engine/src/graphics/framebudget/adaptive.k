// Adaptive triangle targets for interactive scenes. Only sample complete
// frames while the scene is moving. A silent timer or a repeated query is
// not a fast frame. The zero value starts at the phone budget.
package framebudget

import "std:math"

pub enum Level {
    Phone
    Standard
    High
    Reduced
}

pub struct Sample {
    pub frame, triangles, gpu_frame: u64
    pub seconds: f32
    pub gpu_ns: i64
}

struct Window {
    seconds, load, headroom: f32
    count, missed, over: int
}

pub struct Auto {
    pub level: Level
    pub observed, peak: u64
    pub transitions: int
    frame, query: u64
    collecting: Window
    stable, cooldown, backoff, age: f32
    latched: bool
}

pub fun ceiling(level: Level) -> int {
    switch level {
    case Level.Reduced:
        return 34000
    case Level.Phone:
        return 50000
    case Level.Standard:
        return 72000
    case Level.High:
        return 100000
    }
    return 50000
}

pub fun limit(a: &Auto) -> int = ceiling(a.level)

// Keep all estimates in triangles. A translucent part drawn first into
// depth and then in colour spends two units per face.
pub fun fits(remaining, faces, passes: int) -> bool = passes > 0 && remaining >= 0 && faces >= 0 && faces <= remaining / passes

pub fun pause(a: *Auto) {
    a.collecting = {}
    a.stable = 0
}

fun down(level: Level, urgent: bool) -> Level {
    if level == Level.High && !urgent {
        return Level.Standard
    }
    if level == Level.High || level == Level.Standard {
        return Level.Phone
    }
    return Level.Reduced
}

fun up(level: Level) -> Level {
    if level == Level.Reduced {
        return Level.Phone
    }
    if level == Level.Phone {
        return Level.Standard
    }
    return Level.High
}

fun switch_to(a: *Auto, level: Level) {
    if level != a.level {
        a.level = level
        a.age = 0
        a.transitions += 1
    }
    a.stable = 0
}

// Call once after presentation with the complete previous frame interval.
// Cadence includes vsync. GPU data, when available, is asynchronous and
// can only veto an upgrade or reveal overload. Never wait for a query.
pub fun observe(a: *Auto, s: Sample, active: bool = true) -> bool {
    if !active {
        pause(*a)
        a.frame = s.frame
        a.query = s.gpu_frame
        a.latched = true
        return false
    }
    if a.latched && s.frame == a.frame {
        return false
    }
    a.latched = true
    a.frame = s.frame
    a.observed = s.triangles
    a.peak = math.max(a.peak, s.triangles)
    dt := s.seconds
    measured := s.gpu_frame != a.query && s.gpu_ns > 0
    a.query = s.gpu_frame
    if !(dt > 0 && dt <= 0.25) || s.triangles == 0 {
        pause(*a)
        return false
    }
    a.age += dt
    a.cooldown = math.max(f32(0), a.cooldown - dt)
    gpu := measured ? f32(s.gpu_ns) * 0.000000001 : f32(0)
    a.collecting.seconds += dt
    a.collecting.count += 1
    // A single asset upload does not dominate a full observation window.
    cost := math.min(f32(0.05), math.max(dt, gpu))
    a.collecting.load += cost
    if cost > 0.019 {
        a.collecting.missed += 1
    }
    if measured && gpu >= 0.0135 {
        a.collecting.headroom += dt
    }
    if s.triangles > u64(limit(a)) {
        a.collecting.over += 1
    }
    if a.collecting.seconds < 0.50 || a.collecting.count < 5 {
        return false
    }
    w := a.collecting
    a.collecting = {}
    avg := w.load / f32(w.count)
    prior := a.level
    if w.missed * 5 >= w.count || avg > 0.020 || w.over * 3 >= w.count {
        // Back off longer when a quality increase immediately failed.
        a.backoff = a.age < 6 && a.transitions > 0 ? math.min(f32(45), math.max(f32(10), 2 * a.backoff)) : f32(5)
        a.cooldown = a.backoff
        switch_to(*a, down(prior, avg > 0.027))
    } else if w.missed * 24 <= w.count && avg <= 0.0175 && w.headroom < w.seconds * 0.25 && w.over == 0 && a.cooldown == 0 {
        a.stable += w.seconds
        if a.stable >= (prior == Level.Standard ? f32(5) : f32(3)) {
            switch_to(*a, up(prior))
        }
    } else {
        a.stable = 0
    }
    return prior != a.level
}

// Resolution feedback uses completed GPU timestamps only. Paused applications,
// a CPU stall or polling the same query twice must never lower image quality.
pub struct Resolution {
    fps: int
    low, step, over, under, hold: int
    after, last: u64
    previous: i64
}

pub fun dynamic(r: &Resolution) -> bool = r.fps > 0

pub fun scale(r: &Resolution) -> f32 = dynamic(r) ? f32(r.step) / 16 : f32(1)

pub fun resolution(fps: int, minimum: f32 = 0.625) -> Resolution? {
    if fps < 15 || fps > 240 || !(minimum >= 0.5 && minimum <= 1) {
        return none
    }
    low := 8
    for f32(low) < minimum * 16 {
        low += 1
    }
    return Resolution{fps: fps, low: low, step: 16}
}

pub fun restart(r: *Resolution, frame: u64) {
    r.over, r.under, r.hold = 0, 0, 8
    r.last, r.after = frame, frame
    r.previous = 0
}

// A frame already submitted when the scale changed was drawn with the old
// dimensions. Ignore its delayed query, including after a device restart.
pub fun adjust(r: *Resolution, frame, gpu_frame: u64, gpu_ns, now: i64) -> bool {
    if !dynamic(r) {
        return false
    }
    if frame < r.last || frame < r.after || (r.previous > 0 && (now < r.previous || now - r.previous > 250000000)) {
        restart(*r, frame)
    }
    r.previous = now
    if gpu_frame <= r.after || gpu_frame <= r.last || gpu_frame > frame || gpu_ns <= 0 {
        return false
    }
    r.last = gpu_frame
    if r.hold > 0 {
        r.hold -= 1
        return false
    }
    budget := i64(1000000000 / r.fps)
    // Lower promptly on sustained overload. Require much more evidence to
    // raise the resolution: one extra step costs up to 27% more pixels.
    r.over = gpu_ns > budget * 105 / 100 ? r.over + 1 : 0
    r.under = gpu_ns < budget * 70 / 100 ? r.under + 1 : 0
    if r.over >= 6 && r.step > r.low {
        r.step -= 1
    } else if r.under >= 90 && r.step < 16 {
        r.step += 1
    } else {
        if r.step == r.low {
            r.over = 0
        }
        if r.step == 16 {
            r.under = 0
        }
        return false
    }
    r.over, r.under, r.hold = 0, 0, 24
    r.after = frame
    return true
}
