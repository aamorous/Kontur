package textinput

import "textedit"

@test fun a_long_multiline_edit_keeps_utf8_positions_before_the_suffix() -> void or string {
    value: string
    for i in 0..509 {
        value.push("a")
    }
    value.push("🙂\n￼")
    for i in 0..3800 {
        value.push("Ж")
    }
    prefix := value.len
    value.push("конец")
    field := textedit.make(&value, 8216, 2)?
    session := open(8216)
    defer dispose(*session)
    textedit.set_selection(*field, prefix, prefix)
    at := i32(509 + 3 + 3800)
    for expected in &{
        "Я", "Ю"
    } {
        old := field.caret
        session.state = {0, at + 1, at + 1, i32(expected.len), at, 0}
        for i in 0..expected.len {
            session.buffer[i] = expected[i]
        }
        session.buffer[expected.len] = 0
        first, last := replacement_range(&session, field.value)
        assert(first == old && last == old)
        apply(&session, *field)?
        assert(field.caret == old + expected.len && field.anchor == field.caret)
        assert(field.value[old..field.caret] == expected)
        assert(field.value[field.caret..] == "конец")
        at += 1
    }
    assert(field.value[0..prefix] == value[0..prefix])
    return ok
}

@test fun a_rejected_edit_does_not_move_the_selection() -> void or string {
    field := textedit.make("абв", 6, 2)?
    textedit.set_selection(*field, 4, 6)
    session := open(16)
    defer dispose(*session)
    session.state = {0, 1, 1, 1, 0, 0}
    session.buffer[0] = 'x'
    switch apply(&session, *field) {
    case ok:
        assert(false)
    case fail:
        assert(field.value == "абв" && field.caret == 4 && field.anchor == 6)
    }
    return ok
}
