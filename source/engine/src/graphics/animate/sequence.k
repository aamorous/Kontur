package animate

import "std:math"

enum StepKind {
    To
    Mark
}

struct Step {
    kind: StepKind
    at, duration: f64
    channel, mark: int
    target: f32
    curve: Ease
}

pub struct Sequence {
    channels: list[Tween]
    steps: list[Step]
    marks: list[int]
    limit, next: int
    length, last, time: f64
    playing, ended: bool
}

pub fun open_sequence(channels: int = 16, steps: int = 32) -> Sequence or string {
    if channels < 1 || channels > 4096 || steps < 1 || steps > 65536 {
        return fail "animate.open_sequence: 1..4096 каналов, 1..65536 шагов"
    }
    s: Sequence = {limit: steps}
    s.channels.reserve(channels)
    s.steps.reserve(steps)
    s.marks.reserve(steps)
    for i in 0..channels {
        s.channels.push({})
    }
    return ok s
}

pub fun sequence_value(s: &Sequence, channel: int) -> f32 {
    return s.channels[channel].value
}

pub fun sequence_set(s: *Sequence, channel: int, value: f32) -> void or string {
    if channel < 0 || channel >= s.channels.len || !finite(value) {
        return fail "animate.sequence_set: неверный канал или значение"
    }
    s.channels[channel] = {value: value}
    return ok
}

pub fun sequence_stop(s: *Sequence) {
    s.playing = false
    s.ended = false
    s.marks.clear()
    for t in *s.channels {
        stop(*t)
    }
}

pub fun sequence_clear(s: *Sequence) {
    sequence_stop(*s)
    s.steps.clear()
    s.next = 0
    s.length = 0
    s.last = 0
    s.time = 0
}

file fun add(s: *Sequence, step: &Step) -> void or string {
    if s.playing {
        return fail "animate.sequence: остановите перед изменением шагов"
    }
    if s.limit == 0 || s.steps.len >= s.limit {
        return fail "animate.sequence: нет подготовки или закончились шаги"
    }
    s.steps.push(step)
    return ok
}

file fun transition(s: *Sequence, channel: int, target, seconds: f32, curve: &Ease, together: bool) -> void or string {
    if channel < 0 || channel >= s.channels.len || !finite(target) || !(seconds >= 0 && finite(seconds)) {
        return fail "animate.sequence: неверный канал, цель или длительность"
    }
    at := together ? s.last : s.length
    add(*s, {kind: StepKind.To, at: at, channel: channel, target: target, duration: f64(seconds), curve: curve})?
    s.last = at
    s.length = math.max(s.length, at + f64(seconds))
    return ok
}

pub fun sequence_to(s: *Sequence, channel: int, target, seconds: f32, curve: &Ease = Ease.Linear) -> void or string {
    return transition(*s, channel, target, seconds, curve, false)
}

pub fun sequence_with(s: *Sequence, channel: int, target, seconds: f32, curve: &Ease = Ease.Linear) -> void or string {
    return transition(*s, channel, target, seconds, curve, true)
}

pub fun sequence_wait(s: *Sequence, seconds: f32) -> void or string {
    if s.playing || s.limit == 0 || !(seconds >= 0 && finite(seconds)) {
        return fail "animate.sequence_wait: подготовьте и остановите; длительность неотрицательная"
    }
    s.last = s.length
    s.length += f64(seconds)
    return ok
}

pub fun sequence_mark(s: *Sequence, number: int) -> void or string {
    add(*s, {kind: StepKind.Mark, at: s.length, mark: number})?
    s.last = s.length
    return ok
}

pub fun sequence_play(s: *Sequence) -> void or string {
    if s.limit == 0 {
        return fail "animate.sequence_play: сначала open_sequence"
    }
    sequence_stop(*s)
    s.time = 0
    s.next = 0
    s.playing = true
    return ok
}

pub fun sequence_playing(s: &Sequence) -> bool {
    return s.playing
}

pub fun sequence_done(s: &Sequence) -> bool {
    return s.ended
}

pub fun sequence_reached(s: &Sequence, number: int) -> bool {
    for mark in &s.marks {
        if mark == number {
            return true
        }
    }
    return false
}

file fun tick(s: *Sequence, dt: f64) {
    for t in *s.channels {
        _ = advance(*t, dt)
    }
    s.time += dt
}

// Advance to each step boundary before starting the next transition. A long
// frame therefore gives the same result as small updates over that interval.
pub fun sequence_update(s: *Sequence, dt: f32) {
    s.ended = false
    s.marks.clear()
    for t in *s.channels {
        t.ended = false
    }
    if !s.playing || !(dt >= 0 && finite(dt)) {
        return
    }
    end := s.time + f64(dt)
    for s.next < s.steps.len && s.steps[s.next].at <= end {
        step := s.steps[s.next]
        tick(*s, math.max(step.at - s.time, f64(0)))
        if step.kind == StepKind.Mark {
            s.marks.push(step.mark)
        }
        else {
            from := s.channels[step.channel].value
            s.channels[step.channel] = start(from, step.target, step.duration, step.curve, Playback.OnceForward, 0)
        }
        s.next += 1
    }
    tick(*s, math.max(end - s.time, f64(0)))
    if s.next == s.steps.len && s.time >= s.length {
        s.playing = false
        s.ended = true
    }
}
