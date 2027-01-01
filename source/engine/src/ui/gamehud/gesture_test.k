package gamehud

import "input"
import "viewport"

@test fun hovering_after_a_tap_does_not_redirect_the_click() {
    s := input.empty_state()
    v := viewport.fit(800, 450, 800, 450)
    d: Display
    input.apply(*s, {kind: input.Kind.MouseDown, pos: {400, 150}}, v)
    input.apply(*s, {kind: input.Kind.MouseUp, pos: {400, 150}}, v)
    input.apply(*s, {kind: input.Kind.MouseMove, pos: {230, 200}}, v)
    update(*d, &s)
    assert(d.clicked && d.tap == vec2{400, 150} / d.scale && d.tap == d.start)
    assert(d.cursor == vec2{230, 200} / d.scale)
}

@test fun returning_after_a_swipe_does_not_create_a_click() {
    s := input.empty_state()
    v := viewport.fit(800, 450, 800, 450)
    d: Display
    input.apply(*s, {kind: input.Kind.MouseDown, pos: {319, 202}}, v)
    input.apply(*s, {kind: input.Kind.MouseUp, pos: {490, 202}}, v)
    input.apply(*s, {kind: input.Kind.MouseMove, pos: {319, 202}}, v)
    update(*d, &s)
    assert(!d.clicked && d.tap == vec2{490, 202} / d.scale)
    assert(d.cursor == d.start)
}
