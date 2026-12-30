// std:sort — упорядочить список, проверить порядок, найти в упорядоченном.
// asc/desc — «<» типа (числа, буквы, строки), без сохранения порядка равных.
// Не хуже n·log n всегда. Для плотных int возможен подсчёт частот,
// в общем случае работает быстрая сортировка с переходом на пирамидальную.
// by/with сохраняют порядок равных (слияние индексов, без копий элементов).
//   sort.asc(*scores)                     // по возрастанию
//   sort.by(*es, fun(a: &Enemy, b: &Enemy) -> bool { return a.hp < b.hp })   // по своему правилу
//   if i := sort.search(&scores, 42) { ... }
package sort

// По возрастанию: 1, 2, 3.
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

// По убыванию: 3, 2, 1.
pub fun desc[T](xs: *list[T]) {
    asc(*xs)
    reverse(*xs)
}

// По своему правилу: less(a, b) — должен ли a стоять раньше b.
//   sort.by(*enemies, fun(a: &Enemy, b: &Enemy) -> bool { return a.hp < b.hp })
// Равные остаются в прежнем порядке (n·log n, два списка индексов на время; без копий T).
pub fun by[T](xs: *list[T], less: fun(&T, &T) -> bool) {
    n := xs.len
    if n < 2 {
        return
    }
    // Только строго убывающий ряд можно развернуть без перестановки равных.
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
    // Сливаем индексы: сами T всё время остаются действительными значениями.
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

// По своему правилу, которому нужны данные со стороны: ctx идёт в less третьим.
//   sort.with(*enemies, hero.pos, fun(a: &Enemy, b: &Enemy, at: &vec2) -> bool {
//       return math.distance(a.pos, at) < math.distance(b.pos, at)
//   })
// Как by: равные остаются в прежнем порядке.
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

// Задом наперёд.
pub fun reverse[T](xs: *list[T]) {
    i := 0
    j := xs.len - 1
    for i < j {
        swap(*xs, i, j)
        i += 1
        j -= 1
    }
}

// Упорядочен ли по возрастанию.
pub fun is_sorted[T](xs: &list[T]) -> bool {
    for i in 1..xs.len {
        if xs[i] < xs[i - 1] {
            return false
        }
    }
    return true
}

// Где x в списке, упорядоченном по возрастанию (двоичный поиск): индекс или none.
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

// Поменять местами i-й и j-й.
pub fun swap[T](xs: *list[T], i: int, j: int) {
    // Только перенос байтов: не создаёт пустой T и не вызывает Clone/Drop.
    // Обе ссылки проверяют границы до первого изменения.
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

// --- как это сделано ---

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
        // опора — средний из трёх, на место lo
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
        // равные опоре расходятся в обе стороны: на одинаковых — пополам, не n²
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
        // меньшая часть — вглубь, большая — здесь же (глубина стека не больше log n)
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

// (куски индексов по width слиты по два; равные — сначала левый)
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

// order[new] = old; positions[old] = new. Каждый цикл требует не больше
// своей длины обменов, без копий T и без временных недействительных элементов.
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
