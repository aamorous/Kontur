released: int

struct Ticket {
    id: int
}

@drop
fun close_ticket(ticket: *Ticket) {
    released += ticket.id
}

fun reject() -> int or string = fail "expected"

fun missing() -> int? = none

fun assign_then_fail() -> void or string {
    ticket := Ticket{id: 1}
    number := 0
    ticket, number = Ticket{id: 2}, reject()?
    return ok
}

fun declare_then_fail() -> void or string {
    ticket, number := Ticket{id: 2}, reject()?
    return ok
}

fun assign_then_miss() -> int? {
    ticket := Ticket{id: 1}
    number := 0
    ticket, number = Ticket{id: 2}, missing()?
    return number
}

fun declare_then_miss() -> int? {
    ticket, number := Ticket{id: 2}, missing()?
    return number
}

fun move_then_fail() -> void or string {
    ticket := Ticket{id: 1}
    next := Ticket{id: 2}
    number := 0
    ticket, number = next, reject()?
    return ok
}

fun assign_successfully() {
    ticket := Ticket{id: 1}
    number := 0
    ticket, number = Ticket{id: 2}, 7
    assert(released == 1)
    assert(ticket.id == 2 && number == 7)
}

fun declare_successfully() {
    ticket, number := Ticket{id: 2}, 7
    assert(released == 0)
    assert(ticket.id == 2 && number == 7)
}

@test fun partial_assignment_releases_staged_owner_on_error() {
    released = 0
    switch assign_then_fail() {
    case ok:
        assert(false)
    case fail:
    }
    assert(released == 3)
}

@test fun partial_declaration_releases_initialized_owner_on_error() {
    released = 0
    switch declare_then_fail() {
    case ok:
        assert(false)
    case fail:
    }
    assert(released == 2)
}

@test fun missing_later_values_release_earlier_owners() {
    released = 0
    assert(assign_then_miss() == none)
    assert(released == 3)
    released = 0
    assert(declare_then_miss() == none)
    assert(released == 2)
}

@test fun staged_moves_are_released_exactly_once() {
    released = 0
    _ = move_then_fail()
    assert(released == 3)
    released = 0
    assign_successfully()
    assert(released == 3)
    released = 0
    declare_successfully()
    assert(released == 2)
}
