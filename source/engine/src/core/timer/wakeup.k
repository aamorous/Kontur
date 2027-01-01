// One coalesced wall-clock repaint for event-driven applications. Unlike game
// timers, this deadline still expires while game time is paused or scaled.
package timer

pub fun wakeup_schedule(current, now: i64, seconds: f32) -> i64 {
    if now <= 0 || !(seconds >= 0 && seconds <= 86400) {
        return current
    }
    duration := i64(f64(seconds) * 1000000000)
    if now > 9223372036854775807 - duration {
        return current
    }
    due := now + duration
    return current <= 0 || due < current ? due : current
}

pub fun wakeup_due(deadline, now: i64) -> bool {
    return deadline > 0 && now >= deadline
}

// A scheduled callback measures time since the last update. An idle poll
// with no work scheduled discards time spent waiting for user input.
pub fun wakeup_clock(previous, now, frame_due, update_due: i64, updated: bool) -> i64 {
    return updated || frame_due <= 0 && update_due <= 0 ? now : previous
}

pub fun wakeup_wait(deadline, now: i64, maximum_ms: int) -> int {
    if deadline <= 0 {
        return maximum_ms
    }
    if now >= deadline {
        return 0
    }
    remaining := deadline - now
    ms := remaining / 1000000 + (remaining % 1000000 == 0 ? i64(0) : i64(1))
    return ms < i64(maximum_ms) ? int(ms) : maximum_ms
}
