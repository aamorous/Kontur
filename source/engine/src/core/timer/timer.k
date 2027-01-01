// Game time is separate from std:time's monotonic and wall clocks.
package timer

import "std:math"

pub struct Timer {
    due, period: f64
    armed, repeat: bool
}

pub struct Clock {
    pub elapsed: f64
    pub dt, real_dt: f32
    pub scale: f32
}

clock: Clock = {scale: 1}

pub fun reset() {
    clock = {scale: 1}
}

pub fun advance(seconds: f32) {
    clock.real_dt = seconds >= 0 && seconds < 1e9 ? seconds : f32(0)
    clock.dt = clock.real_dt * clock.scale
    clock.elapsed += f64(clock.dt)
}

pub fun dt() -> f32 {
    return clock.dt
}

pub fun real_dt() -> f32 {
    return clock.real_dt
}

pub fun now() -> f64 {
    return clock.elapsed
}

pub fun set_scale(value: f32) {
    clock.scale = value >= 0 && value < 1e6 ? value : f32(0)
}

pub fun scale() -> f32 {
    return clock.scale
}

pub fun start(t: *Timer, seconds: f32, repeat: bool = false) {
    duration := f64(math.max(seconds, f32(0)))
    t = {due: clock.elapsed + duration, period: duration, armed: true, repeat: repeat}
}

pub fun stop(t: *Timer) {
    t.armed = false
}

pub fun running(t: &Timer) -> bool {
    return t.armed
}

pub fun left(t: &Timer) -> f32 {
    return t.armed ? math.max(f32(t.due - clock.elapsed), f32(0)) : f32(0)
}

pub fun fired(t: *Timer) -> bool {
    if !t.armed || clock.elapsed < t.due {
        return false
    }
    if !t.repeat || t.period <= 0 {
        t.armed = false
        return true
    }
    t.due += t.period
    if t.due <= clock.elapsed {
        t.due = clock.elapsed + t.period
    }
    return true
}
