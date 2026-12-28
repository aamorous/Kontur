pub fun map[T, R](source: &list[T], project: fun(&T) -> R) -> list[R] {
    out: list[R]
    out.reserve(source.len)
    for value in &source {
        out.push(project(value))
    }
    return out
}

pub fun where[T](source: &list[T], test: fun(&T) -> bool) -> list[T] {
    out: list[T]
    for value in &source {
        if test(value) {
            out.push(value.clone())
        }
    }
    return out
}

pub fun any[T](source: &list[T], test: fun(&T) -> bool) -> bool {
    for value in &source {
        if test(value) {
            return true
        }
    }
    return false
}

pub fun all[T](source: &list[T], test: fun(&T) -> bool) -> bool {
    for value in &source {
        if !test(value) {
            return false
        }
    }
    return true
}

pub fun each[T](source: *list[T], action: fun(*T)) {
    for value in *source {
        action(*value)
    }
}

pub fun sum[T, R](source: &list[T], project: fun(&T) -> R) -> R {
    total: R
    for value in &source {
        total += project(value)
    }
    return total
}

pub fun retain[T](source: *list[T], test: fun(&T) -> bool) {
    kept := 0
    for i in 0..source.len {
        if test(source[i]) {
            if kept != i {
                source.swap(kept, i)
            }
            kept += 1
        }
    }
    for source.len > kept {
        source.pop()
    }
}

pub fun retain_each[T](source: *list[T], test: fun(&T) -> bool, action: fun(*T)) {
    kept := 0
    for i in 0..source.len {
        if test(source[i]) {
            if kept != i {
                source.swap(kept, i)
            }
            action(*source[kept])
            kept += 1
        }
    }
    for source.len > kept {
        source.pop()
    }
}

// Only selected for total integer operations without observable side effects.
// A rejected element is overwritten at the current output cursor.
pub fun retain_int[T](source: *list[T], test: fun(&T) -> bool) {
    kept := 0
    for i in 0..source.len {
        value := source[i]
        keep := test(value)
        source[kept] = value
        kept += keep ? 1 : 0
    }
    for source.len > kept {
        source.pop()
    }
}

pub fun retain_each_int[T](source: *list[T], test: fun(&T) -> bool, action: fun(*T)) {
    kept := 0
    for i in 0..source.len {
        value := source[i]
        keep := test(value)
        action(*value)
        source[kept] = value
        kept += keep ? 1 : 0
    }
    for source.len > kept {
        source.pop()
    }
}
