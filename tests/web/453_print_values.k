import "std:fmt"

struct Player {
    name: string
    scores: list[int]
}

struct Badge {
    code: int
}

union Entry {
    Player,
    Badge
}

fun pair() -> string, int {
    return "Аня", 3
}

fun load(found: bool) -> list[int] or string {
    if found {
        return ok {2, 3}
    }
    return fail "пусто"
}

fun write() -> void or string {
    return ok
}

fun borrowed(items: &list[int]) -> &list[int]? {
    return items[1..]
}

fun main() {
    value: int?
    fmt.println(value)
    value = 7
    fmt.println(value)
    fmt.println(pair())
    fmt.println(load(true))
    fmt.println(load(false))
    fmt.println(write())
    entry: Entry = Badge{code: 7}
    fmt.println(entry)
    entry = Player{name: "Аня", scores: {2, 3}}
    fmt.println(entry)
    fmt.println(entry.get(Player))
    fmt.println(entry.get(Badge))
    players: list[Player]
    players.push({name: "Ким", scores: {1}})
    fmt.println(players.get(0))
    players[0].scores.push(5)
    fmt.println(players)
    pool_of_players: pool[Player]
    id := pool_of_players.add({name: "Майя", scores: {3, 4}})
    fmt.println(pool_of_players)
    fmt.println(pool_of_players.get(id))
    items: list[int] = {1, 2, 3}
    fmt.println(borrowed(&items))
    items.push(4)
    fmt.println(items)
}

// Вывод:
// none
// 7
// ("Аня", 3)
// ok([2, 3])
// fail("пусто")
// ok()
// Badge{code: 7}
// Player{name: "Аня", scores: [2, 3]}
// Player{name: "Аня", scores: [2, 3]}
// none
// Player{name: "Ким", scores: [1]}
// [Player{name: "Ким", scores: [1, 5]}]
// pool[Player](1)
// Player{name: "Майя", scores: [3, 4]}
// [2, 3]
// [1, 2, 3, 4]
