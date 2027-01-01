struct Label {
    memory: arena
    title: string in memory
    before, after: int
}

fun tick(value: *int) -> int {
    value += 1
    return value
}

fun fail_value() -> int or string = fail "expected"

fun fail_label() -> void or string {
    value := 0
    label := Label{title: "partial", before: value, after: fail_value()?}
    return ok
}

@test fun arena_record_initializes_fields_in_source_order() {
    value := 0
    label := Label{title: "text", before: value, after: tick(*value)}
    assert(label.title == "text")
    assert(label.before == 0 && label.after == 1 && value == 1)
}

@test fun arena_record_preserves_named_argument_order() {
    value := 0
    label := Label{after: tick(*value), title: "text", before: value}
    assert(label.before == 1 && label.after == 1 && value == 1)
}

@test fun arena_record_saves_fields_before_formatting() {
    value := 0
    label := Label{before: value, title: "value {tick(*value)}", after: value}
    assert(label.title == "value 1")
    assert(label.before == 0 && label.after == 1 && value == 1)
}

@test fun arena_record_releases_partial_values_on_error() {
    switch fail_label() {
    case ok:
        assert(false)
    case fail:
    }
}
