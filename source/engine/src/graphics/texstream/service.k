package texstream

import "loader"
import "lifecycle"
import "services"
import "system"

when build.os == "android" {
    import "engine:internal/platform"
    import "std:time"
    file next_check: i64

    // ART uses the bounds of the native thread stack when attaching JNI.
    // A stackful task can run outside those bounds. Keep the blocking Binder
    // call on a real thread and wake it only for an active scene.
    file fun pressure_worker(requests, results: &chan[bool]) {
        for requests.recv() != none {
            results.send(platform.android_low_memory())
        }
    }

    file fun android_pressure(core: *Core, next: bool) {
        if core.checking {
            if low := core.pressure_results.try_recv() {
                core.checking = false
                if low {
                    lifecycle.notify_memory_pressure()
                }
            }
            return
        }
        if !next || core.pressure_frames == 0 || core.order.len == 0 || lifecycle.background() {
            return
        }
        now := time.now()
        if now >= next_check {
            next_check = now + 3000000000
            if !core.monitoring {
                // Only one query can be outstanding. A buffered reply also
                // lets close() join the worker with an unread result.
                core.pressure_requests = chan[bool](1)
                core.pressure_results = chan[bool](1)
                core.pressure_worker = thread pressure_worker(core.pressure_requests, core.pressure_results)
                core.monitoring = true
            }
            core.pressure_requests.send(true)
            core.checking = true
        }
    }
}

file fun retire(source: *loader.Service, ticket: *Ticket, stats: *Stats) {
    if ticket.bytes > 0 {
        loader.release(*source, ticket.request)
        stats.resident -= ticket.bytes
        stats.evictions += 1
        ticket = {}
    }
}

file fun cancel(source: *loader.Service, entry: *Entry, stats: *Stats) {
    if entry.pending.bytes > 0 {
        loader.release(*source, entry.pending.request)
        stats.reserved -= entry.pending.bytes
        stats.loading -= 1
        stats.cancellations += 1
        entry.pending = {}
    }
}

file fun evict(source: *loader.Service, entry: *Entry, stats: *Stats) {
    cancel(*source, *entry, *stats)
    retire(*source, *entry.detail, *stats)
    retire(*source, *entry.base, *stats)
}

// No retry storm on an unavailable file. A previously published coarser
// texture stays usable until an explicit retry or release.
file fun failed(entry: *Entry, level: int, reason: string, stats: *Stats) {
    entry.ceiling = level - 1
    entry.failure = reason
    stats.failures += 1
}

file fun poll(source: *loader.Service, entry: *Entry, stats: *Stats) -> bool {
    ticket := entry.pending
    if ticket.bytes == 0 {
        return false
    }
    if state := loader.info(source, ticket.request) {
        if state.stage == loader.Stage.Queued || state.stage == loader.Stage.Loading || state.stage == loader.Stage.Uploading {
            return false
        }
        if state.stage == loader.Stage.Ready {
            stats.uploaded_bytes += i64(state.uploaded)
            stats.upload_calls += i64(state.upload_calls)
            stats.upload_ns += state.upload_ns
            if state.max_upload_ns > stats.max_upload_ns {
                stats.max_upload_ns = state.max_upload_ns
            }
        }
    }
    stats.reserved -= ticket.bytes
    stats.loading -= 1
    entry.pending = {}
    if texture := loader.texture(source, ticket.request) {
        ticket.texture = texture
        stats.completed += 1
        if ticket.level == 0 {
            entry.base = ticket
        } else {
            retire(*source, *entry.detail, *stats)
            entry.detail = ticket
        }
        stats.resident += ticket.bytes
    } else {
        failed(*entry, ticket.level, loader.error(source, ticket.request), *stats)
        loader.release(*source, ticket.request)
    }
    return true
}

file fun schedule(source: *loader.Service, entry: *Entry, level: int, stats: *Stats) {
    spec := &entry.levels[level]
    options: loader.Options = {linear: entry.linear, mipmaps: entry.mipmaps, max_texture_edge: spec.resize, priority: entry.priority}
    assert(spec.bytes <= stats.budget - stats.resident - stats.reserved)
    switch id in loader.request_level(*source, spec.path, spec.width, spec.height, options) {
    case ok:
        entry.pending = {request: id, level: level, bytes: spec.bytes}
        stats.requests += 1
        stats.loading += 1
        stats.reserved += spec.bytes
        if stats.resident + stats.reserved > stats.peak {
            stats.peak = stats.resident + stats.reserved
        }
    case fail:
        failed(*entry, level, id, *stats)
    }
}

// Prefer keeping the old detail during a swap. If two detail levels cannot
// coexist with the target residency, there is always a small, ready fallback.
file fun reconcile(source: *loader.Service, entry: *Entry, stats: *Stats, spare: int) -> int {
    if entry.target < 0 {
        evict(*source, *entry, *stats)
        return spare
    }
    if entry.pending.bytes > 0 && entry.pending.level != 0 && entry.pending.level != entry.target {
        cancel(*source, *entry, *stats)
    }
    if entry.detail.bytes > 0 && entry.detail.level != entry.target {
        if entry.target == 0 || entry.detail.bytes > spare {
            retire(*source, *entry.detail, *stats)
        } else {
            return spare - entry.detail.bytes
        }
    }
    return spare
}

// Avoid a long upload for a hidden object occupying the last worker when a
// newly visible one still has no image. Keep other in-flight work intact.
file fun prioritize_visible(core: *Core) {
    if core.stats.loading == 0 || core.stats.visible == core.order.len {
        return
    }
    slots := core.workers - core.stats.loading
    for n in 0..core.stats.visible {
        e := &core.entries[core.order[n].index]
        if e.target >= 0 && e.pending.bytes == 0 &&
        (e.base.bytes == 0 || (core.stats.prefetching > 0 && e.target != current(e))) {
            slots -= 1
        }
    }
    n := core.order.len
    for slots < 0 && n > core.stats.visible {
        n -= 1
        i := core.order[n].index
        if core.entries[i].pending.bytes > 0 {
            cancel(*core.source, *core.entries[i], *core.stats)
            slots += 1
        }
    }
}

file fun dispatch(core: *Core, bases: bool, start, end: int) {
    for n in start..end {
        if core.stats.loading >= core.workers {
            break
        }
        i := core.order[n].index
        if core.entries[i].pending.bytes > 0 || core.entries[i].target < 0 {
            continue
        }
        missing := core.entries[i].base.bytes == 0
        if missing != bases {
            continue
        }
        goal := missing ? 0 : core.entries[i].target
        if goal != current(core.entries[i]) {
            schedule(*core.source, *core.entries[i], goal, *core.stats)
        }
    }
}

// Mobile warnings reduce the effective budget temporarily. Multiple caches
// observe the same signal. Reductions and recovery only run between frames.
file fun pressure(core: *Core, next: bool) {
    when build.os == "android" {
        android_pressure(*core, next)
    }
    warnings := lifecycle.memory_warnings()
    if core.warnings != warnings {
        core.warnings = warnings
        core.stats.pressure_remaining = core.pressure_frames
    } else if next && core.stats.pressure_remaining > 0 {
        core.stats.pressure_remaining -= 1
    }
    budget := core.stats.pressure_remaining > 0 ? core.stats.limit / 2 : core.stats.limit
    if core.stats.budget != budget {
        core.stats.budget = budget
        core.dirty = true
    }
}

file fun update(core: *Core) -> bool {
    if core.closed {
        return false
    }
    frame := system.frame_count()
    // A wait for vsync or an idle event loop can pump multiple times without
    // submitting a frame. Only count absence on actual frames. Standalone
    // callers without a window use one pump as one frame.
    next := frame != core.frame || frame == 0
    core.frame = frame
    pressure(*core, next)
    changed := false
    n := 0
    for n < core.order.len {
        i := core.order[n].index
        if core.entries[i].ahead > 0 {
            if next {
                core.entries[i].ahead -= 1
            }
            if core.entries[i].ahead == 0 || core.stats.pressure_remaining > 0 {
                core.entries[i].ahead = 0
                core.entries[i].idle = core.idle_frames
            }
        } else if next || core.entries[i].pixels > 0 {
            if update_demand(*core.entries[i], core.down_frames) {
                core.dirty = true
            }
        }
        if core.entries[i].ahead == 0 && core.entries[i].idle >= core.idle_frames {
            evict(*core.source, *core.entries[i], *core.stats)
            core.entries[i].active = false
            core.entries[i].wanted = -1
            core.entries[i].target = -1
            core.order.swap_remove(n)
            core.dirty = true
            changed = true
            continue
        }
        if poll(*core.source, *core.entries[i], *core.stats) {
            if core.entries[i].failure != "" {
                core.dirty = true
            }
            changed = true
        }
        n += 1
    }
    if !core.dirty && !changed {
        return changed
    }
    before := core.stats
    if core.dirty {
        core.dirty = false
        spare := plan(*core)
        for item in &core.order {
            spare = reconcile(*core.source, *core.entries[item.index], *core.stats, spare)
        }
        prioritize_visible(*core)
    }
    visible := core.stats.visible
    dispatch(*core, true, 0, visible)
    dispatch(*core, false, 0, visible)
    if core.stats.prefetching > 0 {
        end := visible + core.stats.prefetching
        dispatch(*core, true, visible, end)
        dispatch(*core, false, visible, end)
    }
    if before.failures != core.stats.failures {
        core.dirty = true
    }
    assert(core.stats.resident >= 0 && core.stats.reserved >= 0 && core.stats.resident + core.stats.reserved <= core.stats.budget)
    return changed || before.evictions != core.stats.evictions || before.requests != core.stats.requests || core.dirty
}

pub fun release(s: *Service, id: &Texture) {
    if !valid(s, id) {
        return
    }
    remove(*s.core[0], id.slot)
}

file fun remove(core: *Core, i: int) {
    evict(*core.source, *core.entries[i], *core.stats)
    if core.entries[i].active {
        for n in 0..core.order.len {
            if core.order[n].index == i {
                core.order.swap_remove(n)
                break
            }
        }
    }
    core.entries[i] = {}
    core.free.push(i)
    core.stats.textures -= 1
    core.dirty = true
}

fun pending_hook(raw: ptr[void]) -> bool {
    unsafe {
        core := ptr[Core](raw)
        when build.os == "android" {
            if core[0].checking {
                return true
            }
        }
        return !core[0].closed && (core[0].dirty || core[0].stats.loading > 0)
    }
}

fun pump_hook(raw: ptr[void], budget: *services.Budget) -> bool {
    // Loader is registered separately and spends from this same frame budget.
    unsafe {
        core := ptr[Core](raw)
        return update(*core[0])
    }
}

fun close_hook(raw: ptr[void]) {
    unsafe {
        core := ptr[Core](raw)
        close_core(*core[0])
    }
}

file fun close_core(core: *Core) {
    if !core.closed {
        core.closed = true
        services.unregister(core.registration)
        when build.os == "android" {
            if core.monitoring {
                core.pressure_requests.close()
                core.pressure_worker.wait()
                core.monitoring = false
                core.checking = false
            }
        }
        loader.close(*core.source)
        core.entries = {}
        core.order = {}
        core.scratch = {}
        core.free = {}
    }
}

pub fun close(s: *Service) {
    if s.core.len > 0 {
        close_core(*s.core[0])
        s.core = {}
    }
}
