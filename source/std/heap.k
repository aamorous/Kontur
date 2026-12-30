// std:heap implements a priority queue on an ordinary list[T].
// less(a, b) means that a comes out before b. Use a < b for a min-heap
// or a > b for a max-heap. The comparison must be strict and consistent.
// Equal elements may come out in any order. If you edit the list
// directly, call build again to restore heap order.
// Elements move without cloning. You can call items.reserve up front.
package heap

import "std:sort"

// Turn an existing list into a heap in O(n) time and constant extra space.
pub fun build[T](items: *list[T], less: fun(&T, &T) -> bool) {
    at := items.len / 2
    for at > 0 {
        at -= 1
        sift_down(*items, at, less)
    }
}

// Move a value into the queue in O(log n) time, excluding list growth.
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

// Remove the highest-priority value in O(log n) time or return none for an empty queue.
pub fun pop[T](items: *list[T], less: fun(&T, &T) -> bool) -> T? {
    if items.len == 0 {
        return none
    }
    sort.swap(*items, 0, items.len - 1)
    value := items.pop()?
    sift_down(*items, 0, less)
    return value
}

// Check parent-child ordering in O(n) time without changing the list.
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
