package matchui

import "input"
import hud "gamehud"
import pad "touchlayout"

fun mock_controls() -> Client {
    c := empty()
    c.page, c.previous = Page.Settings, Page.Pause
    c.ui = {w: 980, h: 540, left: 19, right: 961, top: 16, bottom: 524, scale: 2}
    c.link.game, c.prefs.mute = 1, true
    p := pad.Pattern{count: 3, stick: 2}
    p.keys[0] = {{90, 88}, 47, false}
    p.keys[1] = {{51, 188}, 33, false}
    p.keys[2] = {{101, 113}, 57, true}
    set_layout(*c, p, p, {"1", "2", "3"})
    return c
}

fun mock_tap(c: *Client, p: vec2) {
    c.ui.start, c.ui.tap, c.ui.clicked = p, p, true
    controls(*c, {}, false)
    c.ui.clicked = false
}

@test fun adjust_or_cancel_a_paused_game() {
    c := mock_controls()
    original := c.layout.deck
    mock_tap(*c, hud.center(layout_button(c.ui)))
    assert(active(&c) && c.layout.editing)
    mock_tap(*c, hud.center(size_button(c.ui, 1)))
    assert(c.layout.deck.keys[0].r > original.keys[0].r)
    c.ui.back = true
    controls(*c, {}, false)
    assert(!c.layout.editing && c.layout.deck == original)
    assert(active(&c) && c.page == Page.Settings && c.previous == Page.Pause && !c.ui.back)
}

@test fun a_fast_drag_uses_release_coordinates_and_resets_one_orientation() {
    c := mock_controls()
    begin_layout(*c)
    grab := vec2{5, -4}
    start := c.layout.deck.keys[1].p + grab
    target := vec2{725, 279}
    c.ui.start = start
    state := input.state(pointer: input.button(false, true, true), pos: {114, 39}, press_pos: start * 2)
    state.release_pos = (target + grab) * 2
    controls(*c, &state, false)
    assert(c.layout.active == 1 && !c.layout.moving)
    assert(c.layout.deck.keys[1].p == target)
    c.ui.portrait, c.ui.right, c.ui.bottom = true, 463, 814
    sync_layout(*c)
    assert(c.layout.deck.keys[1].p == vec2{412, 626})
    mock_tap(*c, hud.center(reset_button(c.ui)))
    c.ui.portrait, c.ui.right, c.ui.bottom = false, 961, 524
    sync_layout(*c)
    assert(c.layout.deck.keys[1].p == target)
    mock_tap(*c, hud.center(save_button(c.ui)))
    assert(c.layout.deck.keys[1].p == target && !c.layout.editing)
    assert(c.warn_time > 0 && c.page == Page.Settings && c.previous == Page.Pause)
}

@test fun second_touch_and_match_completion_cannot_commit_a_draft() {
    c := mock_controls()
    original := c.layout.deck
    begin_layout(*c)
    c.ui.start = c.layout.deck.keys[1].p
    state := input.state(pointer: input.button(true, true), pos: c.ui.start * 2)
    controls(*c, &state, false)
    assert(c.layout.moving)
    state.touches = {{id: 1}, {id: 2}}
    state.pos = {37, 99}
    controls(*c, &state, false)
    assert(!c.layout.moving && c.layout.deck == original)
    mock_tap(*c, hud.center(size_button(c.ui, 1)))
    assert(c.layout.deck != original)
    finish(*c, 1)
    assert(c.page == Page.Results && !c.layout.editing && c.layout.deck == original)
}

@test fun simultaneous_release_over_save_never_writes_the_layout() {
    c := mock_controls()
    begin_layout(*c)
    mock_tap(*c, hud.center(size_button(c.ui, 1)))
    assert(size_step(c.layout) == 1)
    p := hud.center(save_button(c.ui))
    c.ui.start, c.ui.tap, c.ui.clicked = p, p, true
    state := input.state(pointer: input.button(true), touches: {{id: 1}, {id: 2, released: true}})
    controls(*c, &state, false)
    assert(c.layout.editing && c.layout.saved == pad.Saved{})
    state.touches = {{id: 1, released: true}}
    state.pointer = input.button(released: true)
    controls(*c, &state, false)
    assert(c.layout.editing && c.layout.saved == pad.Saved{})
    c.ui.clicked = false
    controls(*c, {}, false)
    mock_tap(*c, p)
    assert(!c.layout.editing && c.layout.saved.modes[0].values[0].step == 1)
}

@test fun optional_preference_survives_layout_edits_and_reset() {
    c := mock_controls()
    c.link.game = 2
    layout := c.layout.normal
    set_layout(*c, layout, layout, {"1", "2", "3"}, "Выбор", {"А", "Б", "В"})
    assert(preference(c.layout) == 0)
    p := hud.center(option(c.ui, 6, true))
    mock_tap(*c, p)
    assert(preference(c.layout) == 1)
    begin_layout(*c)
    mock_tap(*c, hud.center(reset_button(c.ui)))
    mock_tap(*c, hud.center(save_button(c.ui)))
    assert(preference(c.layout) == 1)
    mock_tap(*c, p)
    assert(pad.decode(pad.encode(c.layout.saved, 3), 3).choice == 2)
    mock_tap(*c, p)
    assert(preference(c.layout) == 0)
}

@test fun change_server_before_entering_a_friend_room_only() {
    when build.os != "web" {
        c := mock_controls()
        c.previous = Page.Party
        pos := hud.center(option(c.ui, 6))
        c.link.party.code = 321654
        mock_tap(*c, pos)
        assert(!c.entry.open && c.warn_time > 0)
        c.link.party.code = 0
        mock_tap(*c, pos)
        assert(c.entry.open && c.entry.server)
        dismiss(*c)
        assert(!c.entry.open && c.previous == Page.Party)
    }
}
