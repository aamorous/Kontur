// Window/app lifecycle is a main-thread event, independent from rendering and
// audio. Fixed slots and stack snapshots make notification allocation-free.
package lifecycle

pub struct Subscription {
    slot, generation: int
}

struct Listener {
    callback: fun(bool)?
    generation: int
}

file listeners: Listener[16]
file asleep: bool
file notifying: bool
file next_state: bool
file warnings: u64

// Low-memory events arrive on the engine thread. A sequence lets independent
// caches react once each, at a safe point outside the current frame.
pub fun memory_warnings() -> u64 {
    return warnings
}

pub fun notify_memory_pressure() {
    warnings += 1
}

pub fun background() -> bool {
    return asleep
}

pub fun subscribe(callback: fun(bool)) -> Subscription or string {
    for i in 0..16 {
        if listeners[i].callback == none && listeners[i].generation < 9223372036854775807 {
            listeners[i].generation += 1
            listeners[i].callback = callback
            return ok {slot: i + 1, generation: listeners[i].generation}
        }
    }
    return fail "lifecycle.subscribe: заполнены 16 слушателей"
}

pub fun unsubscribe(subscription: &Subscription) {
    if subscription.slot < 1 || subscription.slot > 16 {
        return
    }
    i := subscription.slot - 1
    if listeners[i].generation == subscription.generation {
        listeners[i].callback = none
    }
}

pub fun notify(background: bool) {
    next_state = background
    if notifying {
        return
    }
    notifying = true
    // A callback can request the opposite state. Finish this notification in
    // order, then apply the queued state; identical requests coalesce.
    for asleep != next_state {
        asleep = next_state
        snapshot := listeners
        for i in 0..16 {
            // A removed/replaced listener from this snapshot is skipped. New
            // listeners first run on the next state change.
            if snapshot[i].generation == listeners[i].generation && listeners[i].callback != none {
                if hook := snapshot[i].callback {
                    hook(asleep)
                }
            }
        }
    }
    notifying = false
}
