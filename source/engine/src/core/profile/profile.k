// Application thread profiler with a fixed frame history and a stack of sections.
// Register names once and skip timing and name lookup while recording is off.
package profile

import "std:math"
import "std:time"

pub const HISTORY = 240
pub const SECTIONS = 64
const DEPTH = 16

pub struct Frame {
    pub number, gfx_frame: u64
    pub interval_ms, cpu_ms, total_ms, wait_ms: f32
    pub gpu_ms: f32
    pub vertices, indices, draws, state_changes, upload_bytes, queue_bytes: int
    pub backend_stats, submitted, gpu_supported: bool
    pub busy_frames: u32
    pub cpu_arena_used, cpu_arena_reserved, cpu_arena_peak, cpu_arena_growths, cpu_arena_growths_frame: int
    pub flight_arena_used, flight_arena_reserved, flight_arena_peak, flight_arena_growths, completed_frame: u64
    pub in_flight, frame_slots: u32
}

pub struct Summary {
    pub frames: int
    pub fps, cpu_avg, cpu_peak, cpu_p95, interval_avg: f32
}

pub struct SectionValue {
    pub ms, self_ms, avg_ms, peak_ms: f32
    pub calls: int
}

struct Section {
    name: string
    value: SectionValue
    frame_ns, self_ns, peak_at: i64
    calls: int
}

struct Span {
    section: int
    start, children: i64
}

struct Labels {
    memory: arena
    text: string in memory
}

struct State {
    labels: Labels
    enabled, paused: bool
    frames: Frame[HISTORY]
    count, next: int
    sections: Section[SECTIONS]
    section_count: int
    stack: Span[DEPTH]
    depth, ignored, unbalanced: int
    frame_start, last_start: i64
    live: bool
    last_gpu_frame: u64
    last_gpu_ms: f32
    capture, dragging: bool
    press_at: vec2
    fps_last, fps_start: i64
    fps_frames, fps_draws: int
    fps_value: f32
    capture_badge: bool
}

state: State

// Lightweight counter remains active when detailed CPU/GPU recording is off.
// Count successful submissions; busy attempts and idle callbacks do not count.
pub fun presented(now: i64, draws: int = 0) {
    if now <= 0 {
        return
    }
    state.fps_draws = math.max(draws, 0)
    if state.fps_last == 0 || now <= state.fps_last || now - state.fps_last >= 1000000000 {
        state.fps_last = now
        state.fps_start = now
        state.fps_frames = 0
        state.fps_value = 0
        return
    }
    state.fps_last = now
    state.fps_frames += 1
    span := now - state.fps_start
    if state.fps_value == 0 || span >= 250000000 {
        state.fps_value = f32(state.fps_frames) * 1e9 / f32(span)
    }
    if span >= 250000000 {
        state.fps_start = now
        state.fps_frames = 0
    }
}

pub fun fps_at(now: i64) -> f32 {
    return state.fps_last > 0 && now >= state.fps_last && now - state.fps_last < 1000000000 ? state.fps_value : f32(0)
}

pub fun fps() -> f32 {
    return fps_at(time.now())
}

// Last submitted frame, including 3D/offscreen passes when backend metrics exist.
pub fun draw_calls() -> int {
    return state.fps_draws
}

// Request one repaint to show zero after stopping, without a continuous GPU loop.
pub fun fps_expired(now: i64) -> bool {
    return state.fps_value > 0 && now >= state.fps_last && now - state.fps_last >= 1000000000
}

pub fun on() -> bool {
    return state.enabled
}

pub fun paused() -> bool {
    return state.paused
}

pub fun recording() -> bool {
    return state.enabled && !state.paused
}

pub fun set_enabled(value: bool) {
    if value == state.enabled {
        return
    }
    if value {
        state.paused = false
        state.last_gpu_frame = 0
        state.last_gpu_ms = -1
    }
    state.enabled = value
    state.depth = 0
    state.ignored = 0
    state.live = false
    state.last_start = 0
    state.capture = false
}

pub fun pause(value: bool) {
    if value == state.paused {
        return
    }
    state.paused = value
    state.depth = 0
    state.ignored = 0
    state.live = false
    state.last_start = 0
}

pub fun reset() {
    state = {}
}

pub fun clear() {
    state.labels.memory.reset()
    state.count = 0
    state.next = 0
    state.last_start = 0
    state.last_gpu_frame = 0
    state.last_gpu_ms = -1
    for s in *state.sections {
        s.value = {}
        s.frame_ns = 0
        s.self_ns = 0
        s.peak_at = 0
        s.calls = 0
    }
}

pub fun register(name: &string) -> int {
    for i in 0..state.section_count {
        if state.sections[i].name == name {
            return i
        }
    }
    if state.section_count == SECTIONS || name == "" {
        return -1
    }
    i := state.section_count
    state.section_count += 1
    state.sections[i].name = name.clone()
    return i
}

pub fun begin(name: &string) {
    if !recording() {
        return
    }
    begin_id(register(name))
}

pub fun begin_id(id: int) {
    if !recording() {
        return
    }
    if state.ignored > 0 || state.depth == DEPTH {
        state.ignored += 1
        return
    }
    state.stack[state.depth] = {section: id, start: time.now()}
    state.depth += 1
}

pub fun end() {
    if !recording() {
        return
    }
    if state.ignored > 0 {
        state.ignored -= 1
        return
    }
    if state.depth == 0 {
        return
    }
    state.depth -= 1
    span := state.stack[state.depth]
    elapsed := math.max(time.now() - span.start, i64(0))
    if state.depth > 0 {
        state.stack[state.depth - 1].children += elapsed
    }
    if span.section >= 0 && span.section < state.section_count {
        state.sections[span.section].frame_ns += elapsed
        state.sections[span.section].self_ns += math.max(elapsed - span.children, i64(0))
        state.sections[span.section].calls += 1
    }
}

pub fun start_frame() {
    if !recording() {
        return
    }
    state.frame_start = time.now()
    state.live = true
    state.depth = 0
    state.ignored = 0
    for s in *state.sections {
        s.frame_ns = 0
        s.self_ns = 0
        s.calls = 0
    }
}

// Use record to submit a frame measured by another runtime.
pub fun record(frame: &Frame) {
    if !recording() {
        return
    }
    f := frame
    f.gpu_ms = -1
    state.frames[state.next] = f
    state.next = (state.next + 1) % HISTORY
    state.count = math.min(state.count + 1, HISTORY)
}

pub fun finish_frame(frame: &Frame) {
    if !recording() || !state.live {
        return
    }
    f := frame
    now := time.now()
    f.total_ms = f32(now - state.frame_start) / 1e6
    f.cpu_ms = math.max(f.total_ms - f.wait_ms, f32(0))
    // Wait for a full interval before reporting FPS. Include idle time in that interval.
    f.interval_ms = f.submitted && state.last_start > 0 ? f32(state.frame_start - state.last_start) / 1e6 : 0
    if f.submitted {
        state.last_start = state.frame_start
    }
    if state.depth > 0 || state.ignored > 0 {
        state.unbalanced += 1
    }
    state.depth = 0
    state.ignored = 0
    state.live = false
    for s in *state.sections {
        ms := f32(s.frame_ns) / 1e6
        s.value.ms = ms
        s.value.self_ms = f32(s.self_ns) / 1e6
        s.value.avg_ms = state.count == 0 ? ms : s.value.avg_ms + (ms - s.value.avg_ms) * 0.1
        if now - s.peak_at >= 1000000000 {
            s.value.peak_ms = ms
            s.peak_at = now
        }
        else {
            s.value.peak_ms = math.max(s.value.peak_ms, ms)
        }
        s.value.calls = s.calls
    }
    record(f)
}

// Associate each asynchronous result with its GPU submission, which may precede the current CPU frame.
pub fun gpu_result(number: u64, ns: i64) {
    if !recording() || number == 0 || ns < 0 || number <= state.last_gpu_frame {
        return
    }
    state.last_gpu_frame = number
    state.last_gpu_ms = f32(ns) / 1e6
    for i in 0..state.count {
        index := (state.next + HISTORY - 1 - i) % HISTORY
        if state.frames[index].submitted && state.frames[index].gfx_frame == number {
            state.frames[index].gpu_ms = state.last_gpu_ms
            break
        }
    }
}

pub fun count() -> int {
    return state.count
}

pub fun sample(age: int = 0) -> Frame? {
    if age < 0 || age >= state.count {
        return none
    }
    return state.frames[(state.next + HISTORY - 1 - age) % HISTORY]
}

pub fun section_count() -> int {
    return state.section_count
}

pub fun section(id: int) -> SectionValue? {
    if id < 0 || id >= state.section_count {
        return none
    }
    return state.sections[id].value
}

pub fun unbalanced() -> int {
    return state.unbalanced
}

pub fun summary() -> Summary {
    result: Summary = {frames: state.count}
    cpu: f32[HISTORY]
    intervals := 0
    for i in 0..state.count {
        f := state.frames[(state.next + HISTORY - 1 - i) % HISTORY]
        result.cpu_avg += f.cpu_ms
        result.cpu_peak = math.max(result.cpu_peak, f.cpu_ms)
        if f.interval_ms > 0 {
            result.interval_avg += f.interval_ms
            intervals += 1
        }
        at := i
        for at > 0 && cpu[at - 1] > f.cpu_ms {
            cpu[at] = cpu[at - 1]
            at -= 1
        }
        cpu[at] = f.cpu_ms
    }
    if state.count > 0 {
        result.cpu_avg /= f32(state.count)
        result.cpu_p95 = cpu[(state.count * 95 + 99) / 100 - 1]
    }
    if intervals > 0 {
        result.interval_avg /= f32(intervals)
        result.fps = 1000 / result.interval_avg
    }
    return result
}
