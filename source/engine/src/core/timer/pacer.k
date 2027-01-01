package timer

// A display pulse and time.now() use the same monotonic time base on
// Android. The looper may deliver the pulse late. Ignore unavailable,
// future or stale samples, e.g. from a frame queued before resume.
pub fun frame_clock(previous, now, pulse: i64) -> i64 {
    if pulse <= 0 || pulse <= previous || pulse > now {
        return now
    }
    return pulse
}

pub struct FramePacer {
    fps: int
    deadline, last: i64
}

pub fun empty_frame_pacer() -> FramePacer {
    return {}
}

pub fun pacer_set(p: *FramePacer, fps: int) -> void or string {
    if fps < 0 || fps > 1000 {
        return fail "fps limit: 0..1000 (0 без ограничения)"
    }
    if p.fps != fps {
        p.fps = fps
        p.deadline = 0
        p.last = 0
    }
    return ok
}

pub fun pacer_fps(p: &FramePacer) -> int {
    return p.fps
}

pub fun pacer_wait(p: &FramePacer, now: i64) -> i64 {
    if p.fps == 0 || now < 0 || now < p.last || now >= p.deadline {
        return 0
    }
    wait := p.deadline - now
    period := 1000000000 / p.fps
    tolerance := period / 8
    if tolerance > 1000000 {
        tolerance = 1000000
    }
    return wait <= tolerance ? 0 : wait
}

pub fun pacer_done(p: *FramePacer, now: i64, forced: bool = false) {
    if p.fps == 0 || now < 0 {
        p.deadline = 0
        p.last = 0
        return
    }
    period := 1000000000 / p.fps
    base := p.deadline
    if forced || p.deadline == 0 || now < p.last || (now > p.deadline && now - p.deadline > period) {
        base = now
    }
    p.deadline = base > 9223372036854775807 - period ? 9223372036854775807 : base + period
    p.last = now
}
// Android's thermal severity is an ordered state, not a temperature.
// Severe pressure lowers the cap immediately. Resume only after at least
// 10 seconds of confirmed light/no pressure. Unknown readings never cool.
pub struct Thermal {
    pub next_check: i64
    cool_until: i64
    limited: bool
}

pub fun thermal_limit(t: &Thermal, fps, cap: int) -> int {
    return t.limited && cap > 0 && (fps == 0 || cap < fps) ? cap : fps
}

pub fun thermal_sample(t: *Thermal, status: int, now: i64, fps, cap: int) -> int {
    if now > t.next_check + 2000000000 || now < t.next_check - 1000000000 {
        t.cool_until = 0
    }
    t.next_check = now + 1000000000
    if status < 0 || status > 1 {
        t.cool_until = 0
        if status >= 3 && status <= 6 {
            t.limited = true
        }
    } else if t.limited {
        if t.cool_until == 0 {
            t.cool_until = now + 10000000000
        } else if now >= t.cool_until {
            t.limited = false
            t.cool_until = 0
        }
    }
    return thermal_limit(t, fps, cap)
}
