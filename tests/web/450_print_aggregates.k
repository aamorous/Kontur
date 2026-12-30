import "std:fmt"

struct Player {
    name: string
    scores: list[int]
}

struct Node {
    n: int
    children: list[Node]
}

struct Point {
    x, y: int
}

@packed
struct Header {
    tag: u8
    size: u32
}

fun load(calls: *int) -> list[Player] {
    calls += 1
    return {{name: "Аня \"А\"\n", scores: {calls, 2}}}
}

fun main() {
    items: list[int] = {1, 2, 3}
    items
        .each(x -> x *= 2)
    fmt.println(items)
    for el in &items {
        fmt.println("{el}")
    }
    fmt.print(items[1..])
    items.push(8)
    fmt.println(" => {}", items)
    empty: list[string]
    fmt.println("|{empty:5}|{empty:-5}|")
    names: list[string] = {"a,b", "c\td", "x\\y"}
    fmt.println(names)
    calls := 0
    fmt.println(load(*calls))
    assert(calls == 1)
    players := load(*calls)
    fmt.println(players[0])
    line := "Счёт {players}"
    players[0].scores.push(5)
    fmt.println(line)
    fmt.println(players)
    root: Node = {n: 1, children: {{n: 2}}}
    fmt.println(root)
    grid: int[2][2] = {{1, 2}, {3, 4}}
    fmt.println(grid)
    points: soa list[Point]
    points.push({x: 1, y: 2})
    fmt.println(points)
    fmt.println(points[0])
    for p in &points {
        fmt.println(p)
    }
    fmt.println(Header{tag: 4, size: 70000})
    many: list[int]
    for i in 0..103 {
        many.push(0)
    }
    full := "{many}"
    assert(full.len == 3 * many.len && full[full.len - 4..] == ", 0]")
}

// Вывод:
// [2, 4, 6]
// 2
// 4
// 6
// [4, 6] => [2, 4, 6, 8]
// |   []|[]   |
// ["a,b", "c\td", "x\\y"]
// [Player{name: "Аня \"А\"\n", scores: [1, 2]}]
// Player{name: "Аня \"А\"\n", scores: [2, 2]}
// Счёт [Player{name: "Аня \"А\"\n", scores: [2, 2]}]
// [Player{name: "Аня \"А\"\n", scores: [2, 2, 5]}]
// Node{n: 1, children: [Node{n: 2, children: []}]}
// [[1, 2], [3, 4]]
// [Point{x: 1, y: 2}]
// Point{x: 1, y: 2}
// Point{x: 1, y: 2}
// Header{tag: 4, size: 70000}
