package system

// The compiler replaces this body with descriptors for lifecycle functions in
// the requesting package's *_script.k files and main.k with engine:config.
// No lookup or reflection runs per frame.
pub fun scripts() -> list[Script] {
    panic("system.scripts: пересоберите компилятор из актуальных исходников")
    return {}
}

// Priorities name file stems: player_script.k -> player. Remaining scripts keep
// their stable filename order. Resolve once, before starting the engine loop.
pub fun order_scripts(found: list[Script], order: &list[string]) -> list[Script] or string {
    used: list[bool]
    used.reserve(found.len)
    for i in 0..found.len {
        used.push(false)
    }
    indices: list[int]
    indices.reserve(order.len)
    for name in &order {
        index := -1
        for i, item in &found {
            if item.name == name {
                if index >= 0 {
                    return fail "system.order_scripts: неоднозначное имя «{name}»"
                }
                index = i
            }
        }
        if index < 0 {
            return fail "system.order_scripts: скрипт «{name}» не найден"
        }
        if used[index] {
            return fail "system.order_scripts: повторное имя «{name}»"
        }
        used[index] = true
        indices.push(index)
    }
    result: list[Script]
    result.reserve(found.len)
    for index in &indices {
        result.push(found[index].take())
    }
    for i in 0..found.len {
        if !used[i] {
            result.push(found[i].take())
        }
    }
    return ok result
}
