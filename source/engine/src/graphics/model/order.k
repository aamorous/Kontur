package model

import "std:math"
import "engine:internal/gfx"

// Only move indices. Preserve submission order for matching materials and
// for transparent faces at exactly the same depth.
@inline fun less(queue: &list[Queued], a, b: int, mirror_pass: bool) -> bool {
    x := &queue[a]
    y := &queue[b]
    if x.transparent != y.transparent {
        return !x.transparent
    }
    if !mirror_pass && x.veil != y.veil {
        // Finish opaque receivers before resolving all intervening
        // surfaces as a group. Normal translucent layers follow them.
        return !x.veil
    }
    if x.transparent {
        u := mirror_pass ? x.reflected_z : x.depth
        v := mirror_pass ? y.reflected_z : y.depth
        if u != v {
            return u > v
        }
    }
    if !x.transparent && x.mesh_key != y.mesh_key {
        return x.mesh_key < y.mesh_key
    }
    if !x.transparent && gfx.texture_key(x.texture) != gfx.texture_key(y.texture) {
        return gfx.texture_key(x.texture) < gfx.texture_key(y.texture)
    }
    // An instance outside the main view may still cast a shadow or
    // appear in the mirror. Put those after each visible opaque group
    // so a single hidden trunk cannot fragment its colour draw. Keep
    // the original order within both groups and for alpha ties.
    if !mirror_pass && !x.transparent && x.visible != y.visible {
        return x.visible
    }
    return false
}

// Merge backwards. Only the right run needs temporary space, at most n/2
// indices even when the last run is incomplete.
fun merge(indices, right: *list[i32], queue: &list[Queued], start, middle, end: int, mirror_pass: bool) {
    if !less(queue, indices[middle], indices[middle - 1], mirror_pass) {
        return
    }
    right.clear()
    for i in middle..end {
        right.push(indices[i])
    }
    i, j := middle, right.len
    for j > 0 {
        if i > start && less(queue, right[j - 1], indices[i - 1], mirror_pass) {
            indices[i + j - 1] = indices[i - 1]
            i -= 1
        } else {
            indices[i + j - 1] = right[j - 1]
            j -= 1
        }
    }
}

fun order(r: *Renderer, live_only: bool = false) {
    r.order.clear()
    for index in 0..r.queue.len {
        if live_only {
            q := &r.queue[index]
            if !q.visible && !(q.caster && r.shadow_ready) && !(q.reflected && r.reflection.ready) {
                continue
            }
        }
        r.order.push(i32(index))
    }
    sort_indices(*r.order, *r.order_tmp, r.queue, false)
}

fun sort_indices(indices, scratch: *list[i32], queue: &list[Queued], mirror_pass: bool) {
    n := indices.len
    sorted := true
    for index in 1..n {
        if less(queue, indices[index], indices[index - 1], mirror_pass) {
            sorted = false
            break
        }
    }
    if sorted {
        return
    }
    // Small runs fit in cache. Insertion sort also handles near-sorted input.
    width := 8
    start := 0
    for start < n {
        for i in start + 1..math.min(start + width, n) {
            key := indices[i]
            j := i
            for j > start && less(queue, key, indices[j - 1], mirror_pass) {
                indices[j] = indices[j - 1]
                j -= 1
            }
            indices[j] = key
        }
        start += width
    }
    for width < n {
        start = 0
        for start + width < n {
            merge(*indices, *scratch, queue, start, start + width, math.min(start + width * 2, n), mirror_pass)
            start += width * 2
        }
        width *= 2
    }
}
