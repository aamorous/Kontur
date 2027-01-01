// Main-thread service hooks. Workers belong to std:task, never to this registry.
package services

import "std:time"

// Installation and access belong to the window thread, like the upload
// registry. A manually opened renderer outside a window has no policy.
pub struct Performance {
    pub texture_budget_mib, thermal_fps: int
    pub min_render_scale: f64
    pub prewarm_shaders: bool
}

file active_policy: Performance
file policy_fps: int

pub fun configure_performance(p: &Performance, fps: int) -> void or string {
    if p.texture_budget_mib < 0 || p.texture_budget_mib > 2047 || p.thermal_fps < 0 || p.thermal_fps > 240 ||
    !(p.min_render_scale == 0 || (p.min_render_scale >= 0.5 && p.min_render_scale <= 1)) {
        return fail "performance: invalid texture budget, thermal FPS or render scale"
    }
    if p.min_render_scale > 0 && p.min_render_scale < 1 && fps != 0 && (fps < 15 || fps > 240) {
        return fail "performance.min_render_scale: window.max_fps must be 0 or 15..240"
    }
    active_policy = p
    policy_fps = fps == 0 ? 60 : fps
    return ok
}

pub fun performance() -> Performance = active_policy

pub fun render_fps() -> int = policy_fps

pub fun texture_limit() -> int {
    mib := active_policy.texture_budget_mib
    return (mib > 0 ? mib : 128) * 1048576
}

pub struct Budget {
    pub bytes_left, operations_left: int
    pub deadline: i64
}

pub struct Registration {
    slot: int
    generation: u64
}

pub struct Hooks {
    pub pump: (fun(ptr[void], *Budget) -> bool)?
    pub pending: (fun(ptr[void]) -> bool)?
    pub close: fun(ptr[void])?
}

struct Slot {
    context: ptr[void]
    hooks: Hooks
    generation: u64
    active: bool
}

file slots: Slot[32]
file sequence: u64
file pumping: bool
file closing: bool
file active_count: int
file cursor: int
file byte_limit: int = 4194304
file operation_limit: int = 1
file time_limit: f64 = 2
file upload_frame: int = -1
file frame_budget: Budget

pub fun configure(bytes: int = 4194304, operations: int = 1, milliseconds: f64 = 2) -> void or string {
    if bytes < 0 || bytes > 268435456 || operations < 0 || operations > 1024 || !(milliseconds > 0 && milliseconds <= 1000) {
        return fail "services.configure: invalid frame budget"
    }
    byte_limit = bytes
    operation_limit = operations
    time_limit = milliseconds
    upload_frame = -1
    return ok
}

pub fun upload_limit() -> int {
    return byte_limit
}

pub fun register(context: ptr[void], hooks: &Hooks) -> Registration or string {
    if pumping || closing || context == {} || hooks.pump == none || hooks.pending == none || hooks.close == none {
        return fail "services.register: invalid context or registry is executing"
    }
    for i in 0..32 {
        if !slots[i].active {
            sequence += 1
            active_count += 1
            if sequence == 0 {
                sequence += 1
            }
            slots[i] = {context: context, hooks: hooks, generation: sequence, active: true}
            return ok {slot: i + 1, generation: sequence}
        }
    }
    return fail "services.register: 32 service limit"
}

pub fun unregister(registration: &Registration) {
    i := registration.slot - 1
    if i >= 0 && i < 32 && slots[i].active && slots[i].generation == registration.generation {
        active_count -= 1
        slots[i].active = false
    }
}

pub fun pending() -> bool {
    if active_count == 0 {
        return false
    }
    for slot in &slots {
        if slot.active {
            if hook := slot.hooks.pending {
                if hook(slot.context) {
                    return true
                }
            }
        }
    }
    return false
}

pub fun available(budget: &Budget, bytes: int = 0) -> bool {
    return bytes >= 0 && bytes <= budget.bytes_left && budget.operations_left > 0 && time.now() < budget.deadline
}

pub fun spend(budget: *Budget, bytes: int) {
    assert(bytes >= 0 && bytes <= budget.bytes_left && budget.operations_left > 0)
    budget.bytes_left -= bytes
    budget.operations_left -= 1
}

// The budget is shared by all services, not restarted for each hook. A native
// upload is indivisible: the deadline is checked before starting it.
pub fun pump(bytes: int = -1, operations: int = -1, milliseconds: f64 = -1) -> bool {
    byte_budget := bytes < 0 ? byte_limit : bytes
    operation_budget := operations < 0 ? operation_limit : operations
    time_budget := milliseconds < 0 ? time_limit : milliseconds
    if active_count == 0 || pumping || closing || byte_budget < 0 || operation_budget < 0 || !(time_budget > 0 && time_budget <= 1000) {
        return false
    }
    budget: Budget = {bytes_left: byte_budget, operations_left: operation_budget, deadline: time.now() + i64(time_budget * 1e6)}
    return dispatch(*budget)
}

// The window can poll several times before presenting a frame. Once the first
// upload starts, keep the remaining quota and original deadline across polls.
// Polls with no uploads must not exhaust an idle, event-driven window's budget.
pub fun pump_frame(frame: int) -> bool {
    if active_count == 0 || pumping || closing || frame < 0 {
        return false
    }
    if upload_frame != frame {
        frame_budget = {bytes_left: byte_limit, operations_left: operation_limit, deadline: time.now() + i64(time_limit * 1e6)}
    }
    before := frame_budget.operations_left
    changed := dispatch(*frame_budget)
    if frame_budget.operations_left < before {
        upload_frame = frame
        return true
    }
    return changed
}

file fun dispatch(budget: *Budget) -> bool {
    pumping = true
    defer {
        pumping = false
    }
    changed := false
    next := cursor
    for offset in 0..32 {
        i := (cursor + offset) % 32
        slot := slots[i]
        before := budget.operations_left
        if slot.active {
            if hook := slot.hooks.pump {
                if hook(slot.context, *budget) {
                    changed = true
                }
            }
        }
        if budget.operations_left < before {
            next = (i + 1) % 32
        }
    }
    cursor = next
    return changed
}

// Called before the renderer is destroyed. Owners can subsequently be dropped;
// close hooks must be idempotent and unregistering a stale handle is harmless.
pub fun shutdown() {
    if pumping || closing {
        return
    }
    upload_frame = -1
    closing = true
    defer {
        closing = false
    }
    for offset in 0..32 {
        i := 31 - offset
        if slots[i].active {
            slot := slots[i]
            slots[i].active = false
            active_count -= 1
            if hook := slot.hooks.close {
                hook(slot.context)
            }
        }
    }
}
