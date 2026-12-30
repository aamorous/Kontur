import "std:fmt"

struct Player {
    name: string
    coins: int
}

fun bonus(p: *Player, amount: int = 3) {
    p.coins += amount
}

fun score(p: &Player) -> int = p.coins

fun twice(n: int, f: fun(int) -> int) -> int = f(f(n))

fun countdown(n: int, f: fun(int) -> int) -> int {
    if n < 1 {
        return f(n)
    }
    return f(n) + countdown(n - 1, x -> x + n)
}

fun action(p: *Player, run: fun(*Player)) {
    run(*p)
}

fun visit(p: *Player, run: fun(*Player) -> void or string) -> void or string {
    return run(*p)
}

fun apply[T](n: T, f: fun(T) -> T) -> T = f(n)

fun copy_numbers[T](source: &list[T]) -> list[T] {
    return source
        .map(x -> {
            copy: T = x.clone()
            return copy
        })
}

fun main() -> void or string {
    player := Player{name: "Ира", coins: 0}
    player.bonus()
    player
        .action(p -> p.coins += 5)
    player
        .visit(p -> {
            p.bonus(amount: 2)
        })?
    assert(player.score() == 10)
    assert(twice(5, x -> x * 2) == 20)
    increment := 7
    assert(twice(5, value -> value + increment) == 19)
    assert(twice(5, value -> value * increment) == 245)
    assert(countdown(3, x -> x + increment) == 19)
    player
        .visit(tx -> {
            tx
                .action(p -> p.coins += increment)
        })?
    assert(player.score() == 17)
    assert(3
            .apply(n -> n + 2) == 5)

    cmp: fun(int, int) -> bool = (a, b) -> a > b
    assert(cmp(3, 1))
    items: list[Player] = {Player{name: "Аня", coins: 3}, Player{name: "Ваня", coins: 5}}
    scores := items
        .map(p -> p.coins)
        .map(n -> n * 2)
    assert(scores[0] == 6 && scores[1] == 10)
    threshold := 4
    qualified := items
        .map(p -> p.coins >= threshold)
    assert(!qualified[0] && qualified[1])
    names := items
        .map(player -> player.name.clone())
    assert(names[0] == "Аня" && names[1] == "Ваня")
    winners := items
        .where(p -> p.coins >= threshold)
    assert(winners.len == 1 && winners[0].name == "Ваня")
    assert(items
            .any(p -> p.coins == 3) && items
            .all(p -> p.coins > 0))
    increase := 2
    items
        .each(p -> p.coins += increase)
    assert(items
            .sum(p -> p.coins) == 12 && winners[0].coins == 5)
    prefix := "Аня".clone()
    assert(items
            .where(p -> p.name == prefix)
            .map(p -> p.coins)[0] == 5)
    assert(copy_numbers(&scores)[1] == 10)
    assert(scores
            .where(n -> n > 5)
            .sum(n -> n) == 16)
    fmt.println("ufcs")
    return ok
}

// Вывод:
// ufcs
