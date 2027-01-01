package stream

import "engine:internal/render"

@test fun instrument_canvas_can_finish_before_a_world_capture() {
    panel: render.Draw = {texture: 1, pass: render.Pass{load: render.Load.Clear}}
    resume: render.Draw = {pass: render.Pass{load: render.Load.Load, store: render.Store.Store}}
    capture: render.Draw = {texture: 2, pass: render.Pass{world: true}}
    commands: list[render.Draw] = {panel, {texture: 3}, resume, capture, resume}
    assert(captures_world(&commands))
    commands[3] = panel
    assert(!captures_world(&commands))
    commands[4] = capture
    assert(captures_world(&commands))
    commands[3] = render.Draw{texture: 3}
    assert(!captures_world(&commands))
    commands[3] = capture
    commands[2].pass = render.Pass{load: render.Load.Clear}
    assert(!captures_world(&commands))
}

@test fun only_skip_an_already_started_screen_between_color_passes() {
    pass: render.Pass = {load: render.Load.Load, store: render.Store.Store}
    commands: list[render.Draw] = {{pass: pass}, {texture: 1, pass: render.Pass{world: true}}}
    assert(!empty_resume(&commands, 0, &pass, false))
    assert(!captures_world(&commands))
    assert(empty_resume(&commands, 0, &pass, true))
    assert(!empty_resume(&commands, 1, &pass, true))
    pass.world = true
    assert(!empty_resume(&commands, 0, &pass, true))
    pass.world = false
    pass.skip_world = true
    assert(!empty_resume(&commands, 0, &pass, true))
    pass.skip_world = false
    pass.store = render.Store.Discard
    assert(!empty_resume(&commands, 0, &pass, true))
    pass.store = render.Store.Store
    pass.load = render.Load.Clear
    assert(!empty_resume(&commands, 0, &pass, true))
    pass.load = render.Load.Load
    commands[0].texture = 123456
    assert(!empty_resume(&commands, 0, &pass, true))
    commands[0].texture = 0
    commands[1].pass = none
    assert(!empty_resume(&commands, 0, &pass, true))
}
