package input

@test fun pinch_motion_tracks_only_the_two_finger_part_of_a_single_frame() {
    s := empty_state()
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 9, pos: {20, 70}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 9, pos: {100, 100}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 11, pos: {200, 100}, changed: true}}}, {scale: 1})
    assert(pinch_motion(&s) == none)
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 9, pos: {70, 120}, changed: true}, {id: 11, pos: {270, 120}, changed: true}}}, {scale: 1})
    before_release := pinch_motion(&s) or PinchMotion{}
    assert(before_release.factor == 2 && before_release.center == vec2{170, 120})
    assert(before_release.pan == vec2{20, 20})
    apply(*s, {kind: Kind.TouchEnd, fingers: {{id: 11, pos: {270, 120}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 9, pos: {15, 300}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchEnd, fingers: {{id: 9, pos: {15, 320}, changed: true}}}, {scale: 1})
    assert((pinch_motion(&s) or PinchMotion{}) == before_release)
    next_frame(*s)
    assert(pinch_motion(&s) == none)
}

@test fun pinch_motion_ignores_disjoint_taps_cancel_and_an_extra_contact() {
    s := empty_state()
    for i in 0..2 {
        apply(*s, {kind: Kind.TouchBegin, fingers: {{id: u64(i), pos: {12, 16}, changed: true}}}, {scale: 1})
        apply(*s, {kind: Kind.TouchEnd, fingers: {{id: u64(i), pos: {13, 16}, changed: true}}}, {scale: 1})
    }
    assert(pinch_motion(&s) == none)
    next_frame(*s)
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 12, pos: {20, 30}, changed: true}, {id: 19, pos: {60, 30}, changed: true}}}, {scale: 1})
    next_frame(*s)
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 12, pos: {10, 20}, changed: true}, {id: 19, pos: {90, 20}, changed: true}}}, {scale: 1})
    value := pinch_motion(&s) or PinchMotion{}
    assert(value.factor == pinch(&s) && value.center == pinch_center(&s) && value.pan == pan(&s))
    apply(*s, {kind: Kind.TouchCancel, fingers: {{id: 19, pos: {90, 20}, changed: true}}}, {scale: 1})
    assert(pinch_motion(&s) == none)
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 3, pos: {80, 30}, changed: true}}}, {scale: 1})
    assert(pinch_motion(&s) == none)
}

@test fun pinch_motion_includes_a_final_move_in_the_release_frame_once() {
    s := empty_state()
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 5, pos: {20, 24}, changed: true}, {id: 6, pos: {120, 24}, changed: true}}}, {scale: 2})
    next_frame(*s)
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 5, pos: {30, 44}, changed: true}, {id: 6, pos: {80, 44}, changed: true}}}, {scale: 2})
    apply(*s, {kind: Kind.TouchEnd, fingers: {{id: 5, pos: {30, 44}, changed: true}}}, {scale: 2})
    value := pinch_motion(&s) or PinchMotion{}
    assert(value.factor == 0.5 && value.center == vec2{27.5, 22} && value.pan == vec2{-7.5, 10})
    next_frame(*s)
    assert(pinch_motion(&s) == none)
}

@test fun twist_survives_one_frame_even_without_translation_or_scale() {
    s := empty_state()
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 1, pos: {2, 10}, changed: true}, {id: 2, pos: {18, 10}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 1, pos: {10, 2}, changed: true}, {id: 2, pos: {10, 18}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchEnd, fingers: {{id: 1, pos: {10, 2}, changed: true}}}, {scale: 1})
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 2, pos: {60, 80}, changed: true}}}, {scale: 1})
    motion := pinch_motion(&s) or PinchMotion{}
    assert(motion.pan == vec2{} && motion.factor == 1 && motion.center == vec2{10, 10})
    assert(motion.before == vec2{16, 0} && motion.after == vec2{0, 16})
}

@test fun pointer_duration_and_excursion_survive_a_return_and_rescale() -> void or string {
    s := empty_state()
    apply(*s, {time_ns: 7000000000, kind: Kind.TouchBegin, fingers: {{id: 0, pos: {20, 10}, changed: true}}}, {scale: 1})
    apply(*s, {time_ns: 7020000000, kind: Kind.TouchMove, fingers: {{id: 0, pos: {32, 26}, changed: true}}}, {scale: 1})
    assert(s.samples[1].time_ns == 7020000000 && s.held_ns == none && s.reach_sq == 400)
    next_frame(*s)
    rescale(*s, 0.5)
    apply(*s, {time_ns: 7198765432, kind: Kind.TouchEnd, fingers: {{id: 0, pos: {20, 10}, changed: true}}}, {scale: 2})
    frame := capture(&s)?
    assert(frame.reach_sq == 100 && gesture_pos(frame) == frame.press_pos)
    assert((frame.held_ns or -1) == 198765432)
    next_frame(*s)
    assert(s.held_ns == none && s.reach_sq == 0)
    apply(*s, {time_ns: 8000000000, kind: Kind.MouseDown, pos: {10, 5}}, {scale: 1})
    apply(*s, {time_ns: 8003000000, kind: Kind.MouseMove, pos: {2, 5}}, {scale: 1})
    apply(*s, {time_ns: 8006000000, kind: Kind.MouseUp, pos: {10, 5}}, {scale: 1})
    apply(*s, {time_ns: 8056000000, kind: Kind.MouseMove, pos: {90, 75}}, {scale: 1})
    assert(s.reach_sq == 64 && (s.held_ns or -1) == 6000000)
    assert(gesture_pos(&s) == vec2{10, 5})
    return ok
}

@test fun duration_does_not_cross_restart_cancellation_or_reused_ids() {
    s := empty_state()
    finger := Finger{id: 0, pos: {100, 50}, changed: true}
    for ns in &{
        i64(4550000000), 4900000000
    } {
        apply(*s, {kind: Kind.TouchBegin, fingers: {finger}, time_ns: ns}, {scale: 1})
        assert(s.held_ns == none && s.reach_sq == 0)
        apply(*s, {kind: Kind.TouchEnd, fingers: {finger}, time_ns: ns + 15}, {scale: 1})
        assert((s.held_ns or -1) == 15)
    }
    apply(*s, {kind: Kind.TouchBegin, fingers: {finger}, time_ns: 5200000000}, {scale: 1})
    apply(*s, {kind: Kind.TouchCancel, fingers: {finger}, time_ns: 5300000000}, {scale: 1})
    assert(s.held_ns == none && s.pointer.canceled)
    next_frame(*s)
    apply(*s, {kind: Kind.MouseDown, time_ns: 6000000000}, {scale: 1})
    apply(*s, {kind: Kind.MouseUp, time_ns: 50000}, {scale: 1})
    assert(s.held_ns == none)
    apply(*s, {kind: Kind.MouseDown, time_ns: 7000000000}, {scale: 1})
    saved := snapshot_pointer(&s)
    assert(resume_pointer(*s, saved, {true, false, false}, {}, true))
    apply(*s, {kind: Kind.MouseUp, time_ns: 7200000000}, {scale: 1})
    assert(s.held_ns == none)
}
