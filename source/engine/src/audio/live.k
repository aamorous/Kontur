// One optional stereo input at the device rate. The app owns write and cut,
// the audio callback owns read. Never reclaim slots until read is published.
package audio

import "std:math"

struct LiveInput {
    frames: list[vec2]
    read, write, cut: atomic[int]
    // Optional mono layers share the exact same read and write cursors.
    layers: list[vec3]
    enabled: atomic[int]
    // Only the consumer touches the ramp, even during a seek.
    gain, target: vec4
    ramp: int
}

fun live_input(count: int, layers: bool) -> LiveInput {
    input: LiveInput = {read: atomic[int](0), write: atomic[int](0), cut: atomic[int](0), enabled: atomic[int](1)}
    if count > 0 {
        input.frames.reserve(count)
        for i in 0..count {
            input.frames.push({})
        }
        if layers {
            input.layers.reserve(count)
            for i in 0..count {
                input.layers.push({})
            }
        }
    }
    return input
}

// Frames still audible, not the count of slots available to the producer.
pub fun live_queued(m: &Mixer) -> int {
    if m.core.len == 0 {
        return 0
    }
    input := &m.core[0].live
    return input.write.load() - math.max(input.read.load(), input.cut.load())
}

// Cuts the queue at the next callback boundary, preserving later submissions.
// The caller never modifies the consumer's cursor, even during device shutdown.
pub fun clear_live(m: *Mixer) {
    if m.core.len > 0 {
        cut_live(*m.core[0].live)
    }
}

fun cut_live(input: *LiveInput) {
    input.cut.store(input.write.load())
    input.enabled.store(1)
}

// Switch the stereo bed and three optional mono layers as one operation.
// This also affects material already in the ring, without moving the clock.
pub fun set_live_mix(m: *Mixer, stereo: bool, mono: bool[3] = {}) -> bool {
    if m.core.len == 0 || m.core[0].live.layers.len == 0 {
        return false
    }
    bits := int(stereo) + 2 * int(mono[0]) + 4 * int(mono[1]) + 8 * int(mono[2])
    m.core[0].live.enabled.store(bits)
    return true
}

// Single producer. Publish one packet or none, with no waiting and no growth.
pub fun push_live(m: *Mixer, frames: &list[vec2], layers: &list[vec3] = {}) -> bool {
    if m.core.len == 0 || frames.len == 0 {
        return false
    }
    core := *m.core[0]
    if core.background.load() || core.paused.load() {
        return false
    }
    input := *core.live
    if layers.len > 0 && (input.layers.len == 0 || layers.len != frames.len) {
        return false
    }
    at := input.write.load()
    capacity := input.frames.len
    if frames.len > capacity - (at - input.read.load()) {
        return false
    }
    cursor := at % capacity
    for i, sample in &frames {
        if !finite(sample.x) || !finite(sample.y) {
            return false
        }
        input.frames[cursor] = sample * m.master
        if input.layers.len > 0 {
            s := layers.len > 0 ? layers[i] : vec3{}
            if !finite(s.x) || !finite(s.y) || !finite(s.z) {
                return false
            }
            input.layers[cursor] = s * m.master
        }
        cursor += 1
        if cursor == capacity {
            cursor = 0
        }
    }
    input.write.store(at + frames.len)
    return true
}

fun live_target(input: *LiveInput, bits: int, first: bool, rate: int) {
    goal := vec4{f32(bits & 1), f32((bits >> 1) & 1), f32((bits >> 2) & 1), f32((bits >> 3) & 1)}
    if first {
        input.gain = goal
        input.ramp = 0
    } else if goal != input.target {
        input.ramp = rate / 200
    }
    input.target = goal
}

fun mix_live(input: *LiveInput, output: ptr[f32], frames, channels, rate: int) {
    // Read the cut last. If the producer seeks and starts another stream
    // during this snapshot, never consume its first samples with the old
    // gains, or apply its new gains to the tail of the previous stream.
    end := input.write.load()
    layered := input.layers.len > 0
    enabled := layered ? input.enabled.load() : 1
    cut := input.cut.load()
    at := math.max(input.read.load(), cut)
    count := math.clamp(end - at, 0, frames)
    if count > 0 {
        cursor := at % input.frames.len
        if layered {
            live_target(*input, enabled, at == cut, rate)
            layered = input.ramp > 0 || input.gain != (vec4{1, 0, 0, 0})
        }
        unsafe {
            for i in 0..count {
                sample := input.frames[cursor]
                if layered {
                    if input.ramp > 0 {
                        input.gain += (input.target - input.gain) * (1 / f32(input.ramp))
                        input.ramp -= 1
                    }
                    gain := input.gain
                    s := input.layers[cursor]
                    centered := s.x * gain.y + s.y * gain.z + s.z * gain.w
                    sample = sample * gain.x + vec2{centered, centered}
                }
                if channels == 1 {
                    output[i] += (sample.x + sample.y) * 0.5
                } else {
                    output[i * channels] += sample.x
                    output[i * channels + 1] += sample.y
                }
                cursor += 1
                if cursor == input.frames.len {
                    cursor = 0
                }
            }
        }
    }
    input.read.store(at + count)
}
