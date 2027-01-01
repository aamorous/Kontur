package input

import "viewport"

@test fun ordered_pen_and_palm_samples() {
    screen := viewport.fit(1080, 1920, 360, 640)
    s: State
    reserve(*s)
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 4, pos: {30, 60}, pressure: 0.1, stylus: true, changed: true}}}, screen)
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 4, pos: {30, 60}, stylus: true}, {id: 7, pos: {90, 90}, changed: true}}}, screen)
    apply(*s, {kind: Kind.TouchCancel, fingers: {{id: 4, pos: {30, 60}, stylus: true}, {id: 7, pos: {90, 90}, changed: true}}}, screen)
    apply(*s, {kind: Kind.TouchMove, fingers: {{id: 4, pos: {60, 90}, pressure: 0.7, tilt: 0.5, orientation: -0.3, stylus: true, changed: true}}}, screen)
    assert(s.samples.len == 4 && s.samples[0].id == 4 && s.samples[0].pos.x == 10)
    assert(s.samples[1].id == 7 && !s.samples[1].stylus && s.samples[2].kind == Kind.TouchCancel)
    assert(s.pointer.down && s.touches[0].stylus && !s.touches[0].eraser)
    assert(s.samples[3].pressure == 0.7 && s.samples[3].orientation == -0.3 && s.touches[0].tilt == 0.5)
    rescale(*s, 2)
    assert(s.samples[3].pos.x == 40 && s.samples[0].pos.y == 40)
    saved := capture(&s) or empty_frame()
    next_frame(*s)
    assert(s.samples.len == 0 && s.touches.len == 1 && saved.touches[0].pressure == 0.7)
    apply(*s, {kind: Kind.Suspend}, screen)
    assert(s.samples.len == 1 && s.samples[0].kind == Kind.TouchCancel && s.samples[0].stylus)
    apply(*s, {kind: Kind.Unfocus}, screen)
    assert(s.samples.len == 1)
}

@test fun eraser_reused_id_and_empty_cancel() {
    s: State
    screen := viewport.fit(400, 800, 400, 800)
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 3, stylus: true, eraser: true, changed: true}}}, screen)
    apply(*s, {kind: Kind.TouchEnd, fingers: {{id: 3, stylus: true, eraser: true, changed: true}}}, screen)
    apply(*s, {kind: Kind.TouchBegin, fingers: {{id: 3, changed: true}}}, screen)
    apply(*s, {kind: Kind.TouchCancel}, screen)
    assert(s.samples.len == 4 && s.samples[0].eraser && s.samples[1].kind == Kind.TouchEnd)
    assert(!s.samples[2].stylus && !s.samples[2].eraser && s.samples[3].kind == Kind.TouchCancel)
    assert(s.touches.len == 1 && s.pointer.canceled && !s.pointer.down)
}
