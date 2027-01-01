package textinput

import "textedit"

@test fun sensitive_input_does_not_survive_a_field_change_or_close() -> void or string {
    session := open(64)
    defer dispose(*session)
    field := textedit.make("private", 64, 2)?
    focus(*session, 1, &field, secret: true)
    session.buffer[0] = 42
    session.buffer[63] = 73
    focus(*session, 2, &field)
    assert(!session.sensitive && session.active == 2 && session.buffer[0] == 0 && session.buffer[63] == 0)
    focus(*session, 3, &field, secret: true)
    session.buffer[3] = 56
    close(*session)
    assert(!session.sensitive && session.active < 0 && session.buffer[3] == 0)
    return ok
}

@test fun private_multiline_notes_clear_the_whole_input_buffer_on_close() -> void or string {
    session := open(8192)
    defer dispose(*session)
    note := textedit.make("Заголовок\nВторая строка", 8192, 2)?
    focus(*session, 0, &note, multiline: true, secret: true)
    assert(session.sensitive && session.active == 0)
    session.buffer[0] = 17
    session.buffer[8191] = 42
    close(*session)
    assert(!session.sensitive && session.active < 0 && session.buffer[0] == 0 && session.buffer[8191] == 0)
    return ok
}
