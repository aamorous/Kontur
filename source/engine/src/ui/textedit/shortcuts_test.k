package textedit

import "input"

@test fun select_all_then_input_preserves_only_inserted_text() -> void or string {
    state := make("исходник")?
    controls: input.State
    input.apply(*controls, {kind: input.Kind.KeyDown, key: int(input.Key.LeftCtrl)}, {})
    input.apply(*controls, {kind: input.Kind.KeyDown, key: int(input.Key.A)}, {})
    input.apply(*controls, {kind: input.Kind.Char, character: u32('a')}, {})
    input.apply(*controls, {kind: input.Kind.KeyUp, key: int(input.Key.A)}, {})
    input.apply(*controls, {kind: input.Kind.KeyUp, key: int(input.Key.LeftCtrl)}, {})
    input.apply(*controls, {kind: input.Kind.Char, character: u32('я')}, {})
    apply(*state, commands(&controls), controls.text)?
    assert(state.value == "я")
    return ok
}

@test fun altgr_does_not_select_or_replace_existing_text() -> void or string {
    state := make("x")?
    controls: input.State
    input.apply(*controls, {kind: input.Kind.KeyDown, key: int(input.Key.LeftCtrl)}, {})
    input.apply(*controls, {kind: input.Kind.KeyDown, key: int(input.Key.RightAlt)}, {})
    input.apply(*controls, {kind: input.Kind.KeyDown, key: int(input.Key.A)}, {})
    input.apply(*controls, {kind: input.Kind.Char, character: u32('ą')}, {})
    input.apply(*controls, {kind: input.Kind.KeyUp, key: int(input.Key.A)}, {})
    input.apply(*controls, {kind: input.Kind.KeyUp, key: int(input.Key.RightAlt)}, {})
    input.apply(*controls, {kind: input.Kind.KeyUp, key: int(input.Key.LeftCtrl)}, {})
    apply(*state, commands(&controls), controls.text)?
    assert(state.value == "xą")
    return ok
}

@test fun punctuation_without_a_named_engine_key_uses_its_character_event() {
    commands := command(input.Keystroke{kind: input.Kind.KeyDown, key: 51, shift: true})
    assert(commands.shift && !commands.enter && !commands.all && !commands.left && !commands.delete)
}

@test fun typing_over_identical_selected_text_moves_before_the_next_key() -> void or string {
    field := make("🙂Б", 32, 2)?
    set_selection(*field, 4, 0)
    replace(*field, "🙂")?
    assert(field.caret == 4 && field.anchor == 4 && !field.changed)
    replace(*field, "А")?
    assert(field.value == "🙂АБ")
    return ok
}
