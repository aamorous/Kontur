package input

// Logical pointer continuity for a host/device restart. No native event queues,
// key repeat, touch IDs or storage addresses belong to this value.
pub struct PointerResume {
    pub down: bool
    pub mouse: bool[3]
    pub pos, origin: vec2
    pub reach_sq: f32
}

pub fun snapshot_pointer(state: &State) -> PointerResume {
    return {
        down: state.pointer.down, mouse: {state.mouse[0].down, state.mouse[1].down, state.mouse[2].down}, pos: state.pos, origin: state.press_pos, reach_sq: state.reach_sq
    }
}

pub fun resume_pending(saved: &PointerResume) -> bool {
    return saved.down || saved.mouse[0] || saved.mouse[1] || saved.mouse[2]
}

// Native sampling decides whether a saved held button still exists. Return
// false only while a physically held gesture awaits the new window's focus.
pub fun resume_pointer(state: *State, saved: &PointerResume, actual: bool[3], pos: &vec2, focused: bool) -> bool {
    held := (saved.down && actual[0]) || (saved.mouse[0] && actual[0]) || (saved.mouse[1] && actual[1]) || (saved.mouse[2] && actual[2])
    state.pos = pos
    state.press_pos = saved.origin
    state.release_pos, state.held_ns, state.press_ns = none, none, 0
    state.reach_sq = saved.reach_sq
    state.delta = {}
    state.drag_delta = {}
    state.wheel = {}
    if !focused && held {
        // Startup FocusOut is not a new user cancellation. Until FocusIn, do
        // not invent pressed/down input that could start a second gesture.
        state.pointer = {}
        for i in 0..3 {
            if saved.mouse[i] {
                state.mouse[i] = {}
            }
        }
        return false
    }
    for i in 0..3 {
        if saved.mouse[i] {
            state.mouse[i] = {down: actual[i] && focused, released: !actual[i] && focused, canceled: !focused}
        }
    }
    state.pointer = {down: saved.down && actual[0] && focused, released: saved.down && !actual[0] && focused, canceled: !focused}
    return true
}
