// Owned scalar UI transitions. The caller owns time, visibility and input.
package motion

import "animate"

pub struct Transition {
    pub value: f32
    target: f32
    tween: animate.Tween
}

pub fun open(value: f32 = 0) -> Transition {
    assert(value >= -3.402823466e38 && value <= 3.402823466e38)
    switch result_value in animate.to(value, value, 0, animate.Ease.OutCubic) {
    case ok:
        tween := result_value
        animate.stop(*tween)
        return {value: value, target: value, tween: tween}
    case fail:
        reason := result_value
        panic(reason)
    }
}

pub fun reset(t: *Transition, value: f32 = 0) {
    t = open(value)
}

pub fun finish(t: *Transition) {
    reset(*t, t.target)
}

pub fun running(t: &Transition) -> bool {
    return animate.running(t.tween)
}

// Validate before any mutation, including a repeated target. Repeated observes
// must not restart a transition or replace a pending pulse's hold delay.
pub fun to(t: *Transition, target, seconds: f32 = 0.14, delay: f32 = 0) -> bool or string {
    next := animate.to(t.value, target, seconds, animate.Ease.OutCubic, delay: delay)?
    if t.target == target {
        return ok running(t)
    }
    if t.value == target {
        reset(*t, target)
        return ok false
    }
    t.target = target
    t.tween = next
    return ok true
}

// Consume the complete valid dt. Lifecycle policy, such as a frame-time cap,
// belongs to the caller. Disabled motion finishes without completion events.
pub fun step(t: *Transition, seconds: f32, enabled: bool = true) -> bool {
    if !enabled {
        finish(*t)
        return false
    }
    if running(t) {
        t.value = animate.update(*t.tween, seconds)
        if t.value == t.target {
            finish(*t)
        }
    }
    return running(t)
}
