// std:sort orders a list, checks its order and searches sorted values.
// asc and desc rely on the type's < operator for numbers, characters and strings. Ties are unstable.
// Worst-case time is O(n log n). Dense integer ranges can use counting sort.
// Other inputs use quicksort with a heapsort fallback.
// by and with preserve ties by merging indices without copying the elements.
//   sort.asc(*scores)
//   sort.by(*es, fun(a: &Enemy, b: &Enemy) -> bool { return a.hp < b.hp })
//   if i := sort.search(&scores, 42) { ... }
package sort

// Ascending order (1, 2, 3).
pub fun asc[T](xs: *list[T]) {
    n := xs.len
    if n < 2 {
        return
    }
    depth := 0
    k := n
    for k > 1 {
        depth += 2
        k /= 2
    }
    quick(*xs, 0, n - 1, depth)
}

// Descending order (3, 2, 1).
pub fun desc[T](xs: *list[T]) {
    asc(*xs)
    reverse(*xs)
}

// Pass a comparator where less(a, b) means that a precedes b.
//   sort.by(*enemies, fun(a: &Enemy, b: &Enemy) -> bool { return a.hp < b.hp })
// Stable O(n log n) sort using two temporary index lists and no copies of T.
pub fun by[T](xs: *list[T], less: fun(&T, &T) -> bool) {
    n := xs.len
    if n < 2 {
        return
    }
    // Only strictly descending runs can be reversed while preserving the order of ties.
    descending := less(xs[1], xs[0])
    run := 2
    for run < n && less(xs[run], xs[run - 1]) == descending {
        run += 1
    }
    if run == n {
        if descending {
            reverse(*xs)
        }
        return
    }
    // Merge indices to keep every T valid throughout the sort.
    order: list[int]
    buffer: list[int]
    order.reserve(n)
    buffer.reserve(n)
    for i in 0..n {
        order.push(i)
        buffer.push(0)
    }
    width := 1
    for width < n {
        merge_pass(*buffer, &order, xs, width, less)
        order, buffer = buffer, order
        if width > n / 2 {
            break
        }
        width *= 2
    }
    apply_order(*xs, &order, *buffer)
}

// Pass extra data as the third argument to less through ctx.
//   sort.with(*enemies, &hero.pos, fun(a: &Enemy, b: &Enemy, at: &vec2) -> bool {
//       return math.distance(&a.pos, at) < math.distance(&b.pos, at)
//   })
// Like by, this preserves the original order of ties.
pub fun with[T, C](xs: *list[T], ctx: &C, less: fun(&T, &T, &C) -> bool) {
    n := xs.len
    if n < 2 {
        return
    }
    descending := less(xs[1], xs[0], ctx)
    run := 2
    for run < n && less(xs[run], xs[run - 1], ctx) == descending {
        run += 1
    }
    if run == n {
        if descending {
            reverse(*xs)
        }
        return
    }
    order: list[int]
    buffer: list[int]
    order.reserve(n)
    buffer.reserve(n)
    for i in 0..n {
        order.push(i)
        buffer.push(0)
    }
    width := 1
    for width < n {
        merge_pass_with(*buffer, &order, xs, width, ctx, less)
        order, buffer = buffer, order
        if width > n / 2 {
            break
        }
        width *= 2
    }
    apply_order(*xs, &order, *buffer)
}

// Reverse the list.
pub fun reverse[T](xs: *list[T]) {
    i := 0
    j := xs.len - 1
    for i < j {
        swap(*xs, i, j)
        i += 1
        j -= 1
    }
}

// Check whether the list is in ascending order.
pub fun is_sorted[T](xs: &list[T]) -> bool {
    for i in 1..xs.len {
        if xs[i] < xs[i - 1] {
            return false
        }
    }
    return true
}

// Binary search an ascending list for x and return its index or none.
pub fun search[T](xs: &list[T], x: &T) -> int? {
    lo := 0
    hi := xs.len
    for lo < hi {
        mid := lo + (hi - lo) / 2
        if xs[mid] < x {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    if lo < xs.len && !(x < xs[lo]) {
        return lo
    }
    return none
}

// Swap the elements at i and j.
pub fun swap[T](xs: *list[T], i: int, j: int) {
    // Move bytes without constructing an empty T or calling Clone or Drop.
    // Check both indices before changing either element.
    unsafe {
        a := ptr[u8](addr(xs[i]))
        b := ptr[u8](addr(xs[j]))
        if i == j {
            return
        }
        for at in 0..size_of(T) {
            byte := a[at]
            a[at] = b[at]
            b[at] = byte
        }
    }
}

// Implementation

fun quick[T](xs: *list[T], from: int, to: int, max_depth: int) {
    lo := from
    hi := to
    depth := max_depth
    for hi - lo > 16 {
        if depth == 0 {
            heap(*xs, lo, hi)
            return
        }
        depth -= 1
        // Choose the median of three as the pivot and move it to lo.
        mid := lo + (hi - lo) / 2
        if xs[mid] < xs[lo] {
            swap(*xs, mid, lo)
        }
        if xs[hi] < xs[lo] {
            swap(*xs, hi, lo)
        }
        if xs[hi] < xs[mid] {
            swap(*xs, hi, mid)
        }
        swap(*xs, lo, mid)
        // Split ties across both sides to keep partitions balanced on identical input.
        i := lo
        j := hi + 1
        for {
            i += 1
            for i < hi && xs[i] < xs[lo] {
                i += 1
            }
            j -= 1
            for xs[lo] < xs[j] {
                j -= 1
            }
            if i >= j {
                break
            }
            swap(*xs, i, j)
        }
        swap(*xs, lo, j)
        // Recurse on the smaller partition and loop over the larger one to bound the stack by O(log n).
        if j - lo < hi - j {
            quick(*xs, lo, j - 1, depth)
            lo = j + 1
        } else {
            quick(*xs, j + 1, hi, depth)
            hi = j - 1
        }
    }
    insertion(*xs, lo, hi)
}

// Merge adjacent runs of width indices, taking ties from the left first.
fun merge_pass[T](dst: *list[int], src: &list[int], xs: &list[T], width: int, less: fun(&T, &T) -> bool) {
    n := src.len
    lo := 0
    for lo < n {
        mid := width < n - lo ? lo + width : n
        hi := width < n - mid ? mid + width : n
        i := lo
        j := mid
        for k in lo..hi {
            if i < mid && (j >= hi || !less(xs[src[j]], xs[src[i]])) {
                dst[k] = src[i]
                i += 1
            } else {
                dst[k] = src[j]
                j += 1
            }
        }
        lo = hi
    }
}

fun merge_pass_with[T, C](dst: *list[int], src: &list[int], xs: &list[T], width: int, ctx: &C, less: fun(&T, &T, &C) -> bool) {
    n := src.len
    lo := 0
    for lo < n {
        mid := width < n - lo ? lo + width : n
        hi := width < n - mid ? mid + width : n
        i := lo
        j := mid
        for k in lo..hi {
            if i < mid && (j >= hi || !less(xs[src[j]], xs[src[i]], ctx)) {
                dst[k] = src[i]
                i += 1
            } else {
                dst[k] = src[j]
                j += 1
            }
        }
        lo = hi
    }
}

// order[new] = old and positions[old] = new. Each cycle takes at most
// one swap per element without copying T or leaving an invalid element.
fun apply_order[T](xs: *list[T], order: &list[int], positions: *list[int]) {
    for target in 0..order.len {
        positions[order[target]] = target
    }
    for i in 0..order.len {
        for positions[i] != i {
            j := positions[i]
            swap(*xs, i, j)
            positions[i], positions[j] = positions[j], positions[i]
        }
    }
}

fun insertion[T](xs: *list[T], lo: int, hi: int) {
    for i in lo + 1..hi + 1 {
        j := i
        for j > lo && xs[j] < xs[j - 1] {
            swap(*xs, j, j - 1)
            j -= 1
        }
    }
}

fun heap[T](xs: *list[T], lo: int, hi: int) {
    n := hi - lo + 1
    i := n / 2 - 1
    for i >= 0 {
        sift(*xs, lo, i, n)
        i -= 1
    }
    end := n - 1
    for end > 0 {
        swap(*xs, lo, lo + end)
        sift(*xs, lo, 0, end)
        end -= 1
    }
}

fun sift[T](xs: *list[T], lo: int, root: int, n: int) {
    r := root
    for {
        child := 2 * r + 1
        if child >= n {
            break
        }
        if child + 1 < n && xs[lo + child] < xs[lo + child + 1] {
            child += 1
        }
        if !(xs[lo + r] < xs[lo + child]) {
            break
        }
        swap(*xs, lo + r, lo + child)
        r = child
    }
}
