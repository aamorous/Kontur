import "std:fmt"

struct Team {
    points: map[string, list[int]]
}

fun sample(calls: *int) -> map[string, list[int]] {
    calls += 1
    ranks: map[string, list[int]]
    ranks["a\"b"].push(calls)
    return ranks
}

fun main() {
    items: list[int] = {1, 2, 3}
    fmt.println(items
            .map(x -> x * 2))
    fmt.println(items)
    scores: map[string, int]
    fmt.println(scores)
    scores["Аня"] = 10
    scores["Илья"] = 20
    fmt.println(scores)
    fmt.println("{} / {}", scores.get("Аня"), scores.get("Зоя"))
    scores["Аня"] += 2
    fmt.print("Очки {scores}")
    fmt.println("")
    names: map[int, string]
    names[1] = "Мария"
    fmt.println(names.get(1))
    names[1].push("!")
    fmt.println(names)
    calls := 0
    fmt.println(sample(*calls))
    assert(calls == 1)
    nested: map[int, map[string, list[int]]]
    nested[3]["Аня"].push(3)
    nested[3]["Аня"].push(5)
    fmt.println(nested)
    fmt.println(nested.get(3))
    fmt.println(nested[3].get("Аня"))
    fmt.println("нет {nested[3].get("Даня")}")
    line := "{nested[3].get("Аня")}"
    nested[3]["Аня"].push(8)
    fmt.println("{line} / {nested[3].get("Аня")}")
    team: Team
    team.points["Аня"].push(4)
    fmt.println(team)
    large: map[int, int]
    for i in 0..103 {
        large[i] = i
    }
    all := "{large}"
    assert(all[all.len - 9..] == "102: 102}")
}

// Вывод:
// [2, 4, 6]
// [1, 2, 3]
// {}
// {"Аня": 10, "Илья": 20}
// 10 / none
// Очки {"Аня": 12, "Илья": 20}
// "Мария"
// {1: "Мария!"}
// {"a\"b": [1]}
// {3: {"Аня": [3, 5]}}
// {"Аня": [3, 5]}
// [3, 5]
// нет none
// [3, 5] / [3, 5, 8]
// Team{points: {"Аня": [4]}}
