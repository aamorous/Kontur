package arena

@test fun buffered_aim_belongs_to_latest_skill() {
    skills := 2 | 4 | 8
    first := Pad{seq: 1, edge: 2 | 16, a: -0.75, held: 1}
    second := Pad{seq: 2, edge: 4, a: 0.5, b: 0.25}
    third := Pad{seq: 3, x: -1, held: 1}
    command := merge_pad(first, second, skills)
    assert(command.edge == (4 | 16))
    assert(command.a == second.a && command.b == second.b)
    command = merge_pad(command, third, skills)
    assert(command.edge == (4 | 16))
    assert(command.a == second.a && command.b == second.b)
    assert(command.seq == third.seq && command.x == third.x && command.held == third.held)
    command = merge_pad(second, first, skills)
    assert(command.edge == first.edge && command.a == first.a)
    command = merge_pad(first, second, 0)
    assert(command.edge == (first.edge | second.edge) && command.a == second.a)
}

@test fun simultaneous_buttons_have_one_consistent_target() {
    keys := Pad{seq: 9, edge: 16 | 4 | 8, a: 0.31, b: -0.71}
    merged := merge_pad({seq: 8, edge: 2 | 32}, keys, 2 | 4 | 8)
    assert(merged.edge == (4 | 16 | 32))
    assert(merged.a == keys.a && merged.b == keys.b)
    buffered := merge_pad(keys, {seq: 10, edge: 32}, 2 | 4 | 8)
    assert(merged.edge == buffered.edge)
    assert(merged.a == buffered.a && merged.b == buffered.b)
}
