package input

// A saved frame owns only fixed-size Copy values. Capture never borrows event
// storage from State and never allocates or silently truncates an input event.
pub const FRAME_TOUCHES = 8
pub const FRAME_TEXT_BYTES = 256

pub struct Frame {
    pub gamepads: Gamepad[4]
    pub keys: Button[512]
    pub mouse: Button[3]
    pub drag_delta: vec2[3]
    pub pointer: Button
    pub pos, delta, wheel, press_pos: vec2
    pub release_pos: vec2?
    pub held_ns: i64?
    pub reach_sq: f32
    pub touches: Touch[FRAME_TOUCHES]
    pub touch_count: int
    pub text: u8[FRAME_TEXT_BYTES]
    pub text_len: int
    pub focused, suspended, quit: bool
}

pub fun empty_frame() -> Frame {
    return {
        touches: {{released: true}, {released: true}, {released: true}, {released: true},
            {
                released: true
            }, {released: true}, {released: true}, {released: true}}
    }
}

pub fun capture(state: &State) -> Frame or string {
    if state.touches.len > FRAME_TOUCHES || state.text.len > FRAME_TEXT_BYTES {
        return fail "input.capture: не больше 8 касаний и 256 байт текста; для большого ввода используйте State напрямую"
    }
    frame := empty_frame()
    frame.gamepads = state.gamepads
    frame.keys = state.keys
    frame.mouse = state.mouse
    frame.drag_delta = state.drag_delta
    frame.pointer = state.pointer
    frame.pos = state.pos
    frame.delta = state.delta
    frame.wheel = state.wheel
    frame.press_pos = state.press_pos
    frame.release_pos = state.release_pos
    frame.held_ns, frame.reach_sq = state.held_ns, state.reach_sq
    frame.focused = state.focused
    frame.suspended = state.suspended
    frame.quit = state.quit
    frame.touch_count = state.touches.len
    frame.text_len = state.text.len
    for i in 0..state.touches.len {
        frame.touches[i] = state.touches[i]
    }
    for i in 0..state.text.len {
        frame.text[i] = state.text[i]
    }
    return ok frame
}

// Reuse a caller-owned buffer for rendering captured UTF-8. Reserve
// FRAME_TEXT_BYTES once to keep this helper allocation-free after preparation.
pub fun text_into(out: *string, frame: &Frame) -> void or string {
    if frame.text_len < 0 || frame.text_len > FRAME_TEXT_BYTES {
        return fail "input.text_into: неверная длина текста кадра"
    }
    out.clear()
    for i in 0..frame.text_len {
        out.push(frame.text[i])
    }
    return ok
}
