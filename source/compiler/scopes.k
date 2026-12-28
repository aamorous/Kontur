// Name scopes own their dictionaries and deterministic declaration order.
// Symbols and file-private declarations use checked handles at the bridge.
struct NameScope {
    parent: int
    positions: map[int, int]
    symbols: list[int]
}

name_scopes: list[NameScope]

export fun kc_name_scope(parent: int) -> int {
    if name_scopes.len == 0 {
        name_scopes.push(NameScope{})
    }
    assert(parent >= 0 && parent < name_scopes.len)
    id := name_scopes.len
    name_scopes.push(NameScope{parent: parent})
    return id
}

export fun kc_name_get(scope, name: int) -> int {
    assert(scope > 0 && scope < name_scopes.len)
    if position := name_scopes[scope].positions.get(name) {
        return name_scopes[scope].symbols[position]
    }
    return 0
}

export fun kc_name_put(scope, name, symbol: int) {
    assert(scope > 0 && scope < name_scopes.len && symbol > 0)
    if position := name_scopes[scope].positions.get(name) {
        name_scopes[scope].symbols[position] = symbol
    } else {
        slot := name_scopes[scope].symbols.len
        name_scopes[scope].symbols.push(symbol)
        name_scopes[scope].positions[name] = slot
    }
}

export fun kc_name_count(scope: int) -> int {
    assert(scope > 0 && scope < name_scopes.len)
    return name_scopes[scope].symbols.len
}

export fun kc_name_at(scope, index: int) -> int {
    assert(scope > 0 && scope < name_scopes.len)
    return name_scopes[scope].symbols[index]
}

export fun kc_name_lookup(scope, global, name, file_private: int) -> int {
    current := scope
    for current != 0 {
        assert(current > 0 && current < name_scopes.len)
        if current == global && file_private != 0 {
            return file_private
        }
        symbol := kc_name_get(current, name)
        if symbol != 0 {
            return symbol
        }
        current = name_scopes[current].parent
    }
    return 0
}

