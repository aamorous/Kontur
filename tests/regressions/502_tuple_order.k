fun tick(value: *int) -> int {
    value += 1
    return value
}

fun read_then_change() -> int, int {
    value := 0
    return value, tick(*value)
}

fun change_then_read() -> int, int {
    value := 0
    return tick(*value), value
}

fun read_change_read() -> int, int, int {
    value := 0
    return value, tick(*value), value
}

fun conditional_change(change: bool) -> int, int {
    value := 0
    return value, change ? tick(*value) : 7
}

@test fun tuple_return_reads_each_member_in_source_order() {
    first, second := read_then_change()
    assert(first == 0 && second == 1)
    first, second = change_then_read()
    assert(first == 1 && second == 1)
    before, during, after := read_change_read()
    assert(before == 0 && during == 1 && after == 1)
}

@test fun tuple_return_preserves_conditional_evaluation() {
    first, second := conditional_change(true)
    assert(first == 0 && second == 1)
    first, second = conditional_change(false)
    assert(first == 0 && second == 7)
}
