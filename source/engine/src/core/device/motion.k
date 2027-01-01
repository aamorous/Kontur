package device

import "std:math"

pub struct MotionTracker {
    pub shaken: bool
    jolt: bool
    jolts: int
    window, cooldown: f32
}

// One explicit sample per game update. Sensor ownership stays with motion().
pub fun motion_step(state: *MotionTracker, value: &Motion, dt: f32) {
    state.shaken = false
    elapsed := dt
    if !(elapsed >= 0 && elapsed <= 3600) {
        elapsed = 0
    }
    state.cooldown = math.max(state.cooldown - elapsed, 0)
    state.window = math.max(state.window - elapsed, 0)
    if state.window == 0 {
        state.jolts = 0
    }
    if !value.known {
        state.jolt = false
        return
    }
    magnitude := math.sqrt(value.accel.x * value.accel.x + value.accel.y * value.accel.y + value.accel.z * value.accel.z)
    jolt := magnitude >= 0 && magnitude < 1e9 && math.abs(magnitude - 1) > 0.9
    if jolt && !state.jolt {
        state.jolts += 1
        state.window = 0.6
    }
    state.jolt = jolt
    if state.jolts >= 3 && state.cooldown == 0 {
        state.shaken = true
        state.jolts = 0
        state.cooldown = 1
    }
}

pub fun tilt(value: &Motion) -> vec2 {
    if !value.known {
        return {}
    }
    if !(value.accel.x >= -1e9 && value.accel.x <= 1e9 && value.accel.y >= -1e9 && value.accel.y <= 1e9) {
        return {}
    }
    return {
        math.clamp(-value.accel.x, f32(-1), f32(1)), math.clamp(value.accel.y, f32(-1), f32(1))
    }
}
