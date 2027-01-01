package animate

import "std:math"

pub enum Ease {
    Linear
    InQuad
    OutQuad
    InOutQuad
    InCubic
    OutCubic
    InOutCubic
    InSine
    OutSine
    InOutSine
    InBack
    OutBack
    OutBounce
    OutElastic
}

pub enum Playback {
    OnceForward
    OnceBackward
    OncePingpong
    LoopForward
    LoopBackward
    LoopPingpong
}

pub struct Tween {
    value, from, target: f32
    duration, time, delay: f64
    curve: Ease
    playback: Playback
    active, ended: bool
}

fun finite(n: f32) -> bool {
    return math.abs(n) <= 3.402823466e38
}

pub fun ease(curve: &Ease, fraction: f32) -> f32 {
    if !(fraction > 0) {
        return 0
    }
    if fraction >= 1 {
        return 1
    }
    t := fraction
    pi: f32 = 3.14159265358979323846
    switch curve {
    case Linear:
        return t
    case InQuad:
        return t * t
    case OutQuad:
        return t * (2 - t)
    case InOutQuad:
        return t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t)
    case InCubic:
        return t * t * t
    case OutCubic:
        u := 1 - t
        return 1 - u * u * u
    case InOutCubic:
        u := 1 - t
        return t < 0.5 ? 4 * t * t * t : 1 - 4 * u * u * u
    case InSine:
        return 1 - math.cos(t * pi / 2)
    case OutSine:
        return math.sin(t * pi / 2)
    case InOutSine:
        return (1 - math.cos(t * pi)) / 2
    case InBack:
        return t * t * (2.70158 * t - 1.70158)
    case OutBack:
        u := t - 1
        return 1 + u * u * (2.70158 * u + 1.70158)
    case OutBounce:
        if t < 1 / 2.75 {
            return 7.5625 * t * t
        }
        if t < 2 / 2.75 {
            t -= 1.5 / 2.75
            return 7.5625 * t * t + 0.75
        }
        if t < 2.5 / 2.75 {
            t -= 2.25 / 2.75
            return 7.5625 * t * t + 0.9375
        }
        t -= 2.625 / 2.75
        return 7.5625 * t * t + 0.984375
    case OutElastic:
        return math.pow(f32(2), -10 * t) * math.sin((t * 10 - 0.75) * (2 * pi / 3)) + 1
    }
}

fun start(from, target: f32, duration: f64, curve: &Ease, playback: &Playback, delay: f64) -> Tween {
    return {
        value: from, from: from, target: target, duration: duration, time: -delay, delay: delay, curve: curve, playback: playback, active: true
    }
}

// Own the animation alongside the value. No retained pointer to a stack local
// or pool element, no address registry, and no cancellation scan on deletion.
pub fun to(from, target, seconds: f32, curve: &Ease = Ease.Linear, playback: &Playback = Playback.OnceForward, delay: f32 = 0) -> Tween or string {
    if !finite(from) || !finite(target) || !(seconds >= 0 && finite(seconds)) || !finite(delay) {
        return fail "animate.to: конечные значения, неотрицательная длительность"
    }
    return ok start(from, target, f64(seconds), curve, playback, f64(delay))
}

pub fun value(t: &Tween) -> f32 {
    return t.value
}

pub fun running(t: &Tween) -> bool {
    return t.active
}

pub fun done(t: &Tween) -> bool {
    return t.ended
}

pub fun stop(t: *Tween) {
    t.active = false
    t.ended = false
}

pub fun restart(t: *Tween) {
    t.time = -t.delay
    t.value = t.from
    t.active = true
    t.ended = false
}

pub fun retarget(t: *Tween, target, seconds: f32, curve: &Ease = Ease.Linear, playback: &Playback = Playback.OnceForward, delay: f32 = 0) -> void or string {
    next := to(t.value, target, seconds, curve, playback, delay)?
    t = next
    return ok
}

pub fun update(t: *Tween, dt: f32) -> f32 {
    t.ended = false
    if !t.active || !(dt >= 0 && finite(dt)) {
        return t.value
    }
    return advance(*t, f64(dt))
}

fun advance(t: *Tween, dt: f64) -> f32 {
    if !t.active {
        return t.value
    }
    t.time += dt
    if t.time < 0 {
        return t.value
    }
    pingpong := t.playback == Playback.OncePingpong || t.playback == Playback.LoopPingpong
    loop := t.playback == Playback.LoopForward || t.playback == Playback.LoopBackward || t.playback == Playback.LoopPingpong
    length := pingpong ? 2 * t.duration : t.duration
    finished := !loop && t.time >= length
    at := finished ? length : length > 0 ? math.mod(t.time, length) : f64(0)
    if pingpong {
        at = at < t.duration ? at : length - at
    }
    fraction := t.duration > 0 ? f32(at / t.duration) : f32(1)
    if finished && !pingpong {
        fraction = 1
    }
    if t.playback == Playback.OnceBackward || t.playback == Playback.LoopBackward {
        fraction = 1 - fraction
    }
    // Wide interpolation prevents target-from overflow for finite f32 endpoints.
    result := f64(t.from) + (f64(t.target) - f64(t.from)) * f64(ease(t.curve, fraction))
    t.value = f32(math.clamp(result, f64(-3.402823466e38), f64(3.402823466e38)))
    t.ended = finished
    t.active = !finished
    return t.value
}
