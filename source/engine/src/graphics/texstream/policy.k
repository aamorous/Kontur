package texstream

import "std:math"

// Select the smallest sufficient source. Upgrades are immediate. Require a
// 20% margin below the next smaller edge and consecutive frames before a drop.
fun choose(levels: &list[Source], pixels: f32) -> int {
    for i, level in &levels {
        if f32(level.edge) >= pixels {
            return i
        }
    }
    return levels.len - 1
}

fun update_demand(entry: *Entry, down_frames: int) -> bool {
    if entry.pixels <= 0 {
        entry.shrinking = 0
        entry.idle += 1
        return entry.idle == 1
    }
    changed := entry.idle != 0 || entry.priority != entry.next_priority
    entry.idle = 0
    entry.priority = entry.next_priority
    pixels := entry.pixels
    entry.pixels = 0
    desired := choose(entry.levels, pixels)
    // Delay dropping useful detail. A higher theoretical demand that could
    // never fit must not trigger a stale read when the budget recovers.
    if desired < entry.wanted && (entry.target > desired || current(entry) > desired || entry.pending.level > desired) {
        if pixels > f32(entry.levels[entry.wanted - 1].edge) * 0.8 {
            entry.shrinking = 0
            return changed
        }
        entry.shrinking += 1
        if entry.shrinking < down_frames {
            return changed
        }
        desired = choose(entry.levels, pixels / 0.8)
    }
    entry.shrinking = 0
    changed = changed || entry.wanted != desired
    entry.wanted = desired
    return changed
}

@inline file fun earlier(a, b: &Rank) -> bool {
    if a.idle != b.idle {
        return a.idle < b.idle
    }
    if a.priority != b.priority {
        return a.priority > b.priority
    }
    if a.edge != b.edge {
        return a.edge > b.edge
    }
    return a.index < b.index
}

// Reuse the previous frame's order. Merge only runs that overlap, borrowing
// at most half the list. Camera motion must not allocate per-frame sort data.
fun rank(items, scratch: *list[Rank]) {
    width := 1
    for width < items.len {
        start := 0
        for start + width < items.len {
            mid := start + width
            end := math.min(mid + width, items.len)
            if earlier(items[mid], items[mid - 1]) {
                scratch.clear()
                for k in mid..end {
                    scratch.push(items[k])
                }
                i, j := mid, scratch.len
                for j > 0 {
                    if i > start && earlier(scratch[j - 1], items[i - 1]) {
                        items[i + j - 1] = items[i - 1]
                        i -= 1
                    } else {
                        items[i + j - 1] = scratch[j - 1]
                        j -= 1
                    }
                }
            }
            start = end
        }
        width *= 2
    }
}

file fun reserve_base(entry: *Entry, remaining: int) -> int {
    entry.target = -1
    if entry.ceiling < 0 || entry.levels[0].bytes > remaining ||
    (entry.idle > 0 && entry.ahead == 0 && entry.base.bytes == 0 && entry.pending.bytes == 0) {
        return remaining
    }
    entry.target = 0
    return remaining - entry.levels[0].bytes
}

file fun reserve_detail(entry: *Entry, remaining, limit: int) -> int {
    if entry.target < 0 {
        return remaining
    }
    level := math.min(entry.wanted, entry.ceiling)
    if entry.idle > 0 && entry.ahead == 0 {
        level = math.min(level, math.max(current(entry), entry.pending.level))
    }
    for level > 0 {
        bytes := entry.levels[level].bytes
        if bytes <= remaining && bytes <= limit {
            entry.target = level
            return remaining - bytes
        }
        level -= 1
    }
    return remaining
}

// Reserve every visible fallback before improving any individual texture.
// Idle residents only occupy spare space, most recent first. Stable frames
// reuse the previous order and targets.
fun plan(core: *Core) -> int {
    core.stats.visible = 0
    core.stats.prefetching = 0
    core.stats.limited = 0
    sorted := true
    for n in 0..core.order.len {
        i := core.order[n].index
        e := &core.entries[i]
        // Rank tiers: visible, predicted, then idle in recency order.
        idle := e.idle
        if e.ahead > 0 {
            core.stats.prefetching += 1
        } else if idle > 0 {
            idle += 1
        }
        core.order[n] = {index: i, idle: idle, priority: e.priority, edge: e.levels[e.wanted].edge}
        if sorted && n > 0 && earlier(core.order[n], core.order[n - 1]) {
            sorted = false
        }
    }
    if !sorted {
        rank(*core.order, *core.scratch)
    }
    remaining := core.stats.budget
    for item in &core.order {
        if item.idle > 0 {
            break
        }
        core.stats.visible += 1
        remaining = reserve_base(*core.entries[item.index], remaining)
    }
    for item in &core.order {
        i := item.index
        if item.idle > 0 {
            remaining = reserve_base(*core.entries[i], remaining)
        }
        remaining = reserve_detail(*core.entries[i], remaining, core.decoded_limit)
        if item.idle == 0 && core.entries[i].target < math.min(core.entries[i].wanted, core.entries[i].ceiling) {
            core.stats.limited += 1
        }
    }
    return remaining
}
