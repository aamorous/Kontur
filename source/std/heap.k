// std:heap — очередь с приоритетом поверх обычного list[T].
// less(a, b): a нужно извлечь раньше b. Для min-heap — a < b,
// для max-heap — a > b. Сравнение должно быть строгим и согласованным;
// порядок равных элементов не сохраняется. Пока список — heap, не меняйте
// его элементы напрямую: после таких изменений вызовите build заново.
// Перемещает элементы, не клонирует их. Можно заранее вызвать items.reserve.
package heap

import "std:sort"

// Превратить имеющийся список в heap за O(n), без дополнительного списка.
pub fun build[T](items: *list[T], less: fun(&T, &T) -> bool) {
    at := items.len / 2
    for at > 0 {
        at -= 1
        sift_down(*items, at, less)
    }
}

// Передать значение в очередь: O(log n), не считая роста list.
pub fun push[T](items: *list[T], value: T, less: fun(&T, &T) -> bool) {
    items.push(value)
    at := items.len - 1
    for at > 0 {
        parent := (at - 1) / 2
        if !less(items[at], items[parent]) {
            break
        }
        sort.swap(*items, at, parent)
        at = parent
    }
}

// Забрать элемент с первым приоритетом за O(log n); пустая очередь — none.
pub fun pop[T](items: *list[T], less: fun(&T, &T) -> bool) -> T? {
    if items.len == 0 {
        return none
    }
    sort.swap(*items, 0, items.len - 1)
    value := items.pop()?
    sift_down(*items, 0, less)
    return value
}

// Проверить порядок родителей и потомков за O(n), не меняя список.
pub fun is_valid[T](items: &list[T], less: fun(&T, &T) -> bool) -> bool {
    for at in 1..items.len {
        if less(items[at], items[(at - 1) / 2]) {
            return false
        }
    }
    return true
}

fun sift_down[T](items: *list[T], start: int, less: fun(&T, &T) -> bool) {
    at := start
    // Only parents have children; this also proves 2*at+1 cannot overflow.
    for at < items.len / 2 {
        child := at * 2 + 1
        if child + 1 < items.len && less(items[child + 1], items[child]) {
            child += 1
        }
        if !less(items[child], items[at]) {
            break
        }
        sort.swap(*items, at, child)
        at = child
    }
}
