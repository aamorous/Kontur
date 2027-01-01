package input

@test fun ordered_commands_and_layout_punctuation() {
    s: State
    apply(*s, {kind: Kind.KeyDown, key: 4}, {})
    apply(*s, {kind: Kind.Char, character: 0x444}, {})
    apply(*s, {kind: Kind.KeyUp, key: 4}, {})
    apply(*s, {kind: Kind.KeyDown, key: 5}, {})
    assert(s.keyboard.len == 4)
    assert(s.keyboard[1].character == 0x444)
    assert(s.keyboard[3].key == 5)
    assert(from_window(59) == 51)
    assert(from_window(92) == 49)
    next_frame(*s)
    assert(s.keyboard.len == 0)
    assert(s.text == "")
}

@test fun ordinary_ctrl_chords_preserve_order_without_inserting_the_key() {
    s: State
    apply(*s, {kind: Kind.KeyDown, key: int(Key.LeftCtrl)}, {})
    apply(*s, {kind: Kind.KeyDown, key: int(Key.A)}, {})
    apply(*s, {kind: Kind.Char, character: u32('a')}, {})
    apply(*s, {kind: Kind.KeyUp, key: int(Key.A)}, {})
    apply(*s, {kind: Kind.KeyUp, key: int(Key.LeftCtrl)}, {})
    apply(*s, {kind: Kind.Char, character: u32('ж')}, {})
    assert(s.keyboard[2].kind == Kind.Char && s.keyboard[2].character == u32('a') && s.keyboard[2].control && !s.keyboard[2].insert_text)
    assert(s.keyboard[5].insert_text)
    assert(s.text == "ж")
}

@test fun altgr_characters_stay_available_with_control_down() {
    s: State
    apply(*s, {kind: Kind.KeyDown, key: int(Key.LeftCtrl)}, {})
    apply(*s, {kind: Kind.KeyDown, key: int(Key.RightAlt)}, {})
    apply(*s, {kind: Kind.Char, character: u32('ą')}, {})
    assert(s.keyboard[2].alt && s.keyboard[2].control && s.keyboard[2].insert_text)
    assert(s.text == "ą")
}
