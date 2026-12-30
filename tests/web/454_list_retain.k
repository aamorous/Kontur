import "std:fmt"

trace: int
calls: int
released: int[6]

struct Ticket {
    id: int
    text: string
}

@drop
fun close_ticket(ticket: *Ticket) {
    released[ticket.id] += 1
}

struct Team {
    scores: list[int]
}

fun choose() -> int {
    calls += 1
    return 0
}

fun even(x: int) -> bool {
    trace = trace * 10 + x
    return x % 2 == 0
}

fun mark(x: *int) {
    trace = trace * 10 + 9
    x += 100
}

fun predicate() -> fun(int) -> bool {
    trace = trace * 10 + 7
    return even
}

fun action() -> fun(*int) {
    trace = trace * 10 + 8
    return mark
}

// The same spelling on another type still uses ordinary UFCS.
struct Token {
    value: int
}

fun retain(t: Token, n: int) -> Token {
    return Token{value: t.value + n}
}

fun each(t: Token, n: int) -> int = t.value * n

fun prune[T](items: *list[T], test: fun(&T) -> bool) {
    items.retain(test)
}

// Every pattern of gaps, including no gaps and an empty output. Distinct
// positive entries make an unstable partition visible even when lengths agree.
fun check_patterns() {
    values: list[int]
    expected: list[int]
    values.reserve(8)
    for length in 0..9 {
        for mask in 0..(1 << length) {
            values.clear()
            expected.clear()
            for i in 0..length {
                if mask & (1 << i) != 0 {
                    values.push(i + 1)
                    expected.push((i + 1) * 2)
                } else {
                    values.push(-1)
                }
            }
            values
                .retain(p -> p > 0)
                .each(p -> p *= 2)
            assert(values == expected)
        }
    }
}

fun main() {
    check_patterns()
    xp: list[int] = {5, 10, 20}
    capacity := xp.cap
    xp
        .retain(p -> p >= 10)
        .each(p -> p *= 2)
    assert(xp.len == 2 && xp[0] == 20 && xp[1] == 40 && xp.cap == capacity)
    fmt.println(xp)

    limit := 25
    bonus := 4
    xp
        .retain(test: p -> p >= limit)
        .each(action: p -> p += bonus)
    assert(xp.len == 1 && xp[0] == 44)
    xp
        .retain(x -> true)
    assert(xp.len == 1 && xp[0] == 44)
    xp
        .retain(x -> false)
    assert(xp.len == 0 && xp.cap == capacity)
    xp.retain(even).each(mark)
    xp.push(8)
    assert(xp.len == 1 && xp[0] == 8 && xp.cap == capacity)

    teams: list[Team] = {{scores: {1, 2, 3, 4}}}
    teams[choose()].scores.retain(predicate()).each(action())
    assert(calls == 1 && trace == 78129349)
    assert(teams[0].scores.len == 2 && teams[0].scores[0] == 102 && teams[0].scores[1] == 104)
    assert(Token{value: 5}.retain(3).each(2) == 16)

    // Skipped actions must not divide by zero or overflow under checked math.
    ordinary: list[int] = {0, 1, 2, 0, 4}
    ordinary
        .retain(n -> n > 0)
        .each(n -> n = 12 / n)
    assert(ordinary.len == 3 && ordinary[0] == 12 && ordinary[1] == 6 && ordinary[2] == 3)
    limits: list[int] = {9223372036854775807, 3}
    limits
        .retain(n -> n < 10)
        .each(n -> n *= 2)
    assert(limits.len == 1 && limits[0] == 6)
    bytes: list[u8] = {255, 8, 13, 250, 8}
    bytes
        .retain(n -> n < 100)
        .each(n -> n *= 2)
    assert(bytes.len == 3 && bytes[0] == 16 && bytes[1] == 26 && bytes[2] == 16)

    names: list[string] = {"x", "Anna", "Ilya", "", "Oleg"}
    min_len := 3
    suffix := "!".clone()
    names
        .retain(s -> s.len >= min_len)
        .each(s -> s.push(suffix))
    assert(names.len == 3 && names[0] == "Anna!" && names[1] == "Ilya!" && names[2] == "Oleg!")
    prune(*names, s -> s != "Ilya!")
    assert(names.len == 2 && names[1] == "Oleg!")
    rows: list[list[int]] = {{}, {1}, {}, {2, 3}}
    rows
        .retain(row -> row.len > 0)
        .each(row -> row.push(4))
    assert(rows.len == 2 && rows[0].len == 2 && rows[1][0] == 2 && rows[1][2] == 4)

    tickets: list[Ticket]
    for id in 0..6 {
        tickets.push(Ticket{id: id, text: "item {id}"})
    }
    tickets
        .retain(t -> t.id % 2 == 1)
        .each(t -> t.text.push("!"))
    assert(tickets.len == 3 && tickets[0].text == "item 1!" && tickets[2].id == 5)
    for i in 0..6 {
        assert(released[i] == 1 - i % 2)
    }
    tickets
        .retain(t -> false)
    for count in &released {
        assert(count == 1)
    }
}

// Вывод:
// [20, 40]
