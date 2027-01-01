package runtime_task

struct KrObservation {
    worker: int
    sequence: u32
    at: i32
}

// Scheduler policy. Native code supplies typed storage, atomics and OS calls.
@safe extern fun kr_s_worker_read(worker, field: int) -> int

@safe extern fun kr_s_worker_write(worker, field, value: int)

@safe extern fun kr_s_global_read(field: int) -> int

@safe extern fun kr_s_global_write(field, value: int)

@safe extern fun kr_s_global_add(field, delta: int)

@safe extern fun kr_s_task_read(job, field: int) -> int

@safe extern fun kr_s_task_write(job, field, value: int)

@safe extern fun kr_s_task_cas(job, before, after: int) -> bool

@safe extern fun kr_s_next_exchange(worker, job: int) -> int

@safe extern fun kr_s_next_cas(worker, before, after: int) -> bool

@safe extern fun kr_s_ring_load(worker, index: int) -> int

@safe extern fun kr_s_ring_store(worker, index, job: int)

@safe extern fun kr_s_ring_cas_head(worker, before, after: int) -> bool

@safe extern fun kr_s_queue_read(slot: int) -> int

@safe extern fun kr_s_queue_store(slot, job: int)

@safe extern fun kr_s_queue_head_store(slot, job: int)

@safe extern fun kr_s_global_queue_slot(head: bool) -> int

@safe extern fun kr_s_native_task_array_at(array, index, count: int) -> int

@safe extern fun kr_s_global_lock()

@safe extern fun kr_s_global_unlock()

@safe extern fun kr_s_done_broadcast()

@safe extern fun kr_s_worker_trylock(worker: int) -> bool

@safe extern fun kr_s_worker_lock(worker: int)

@safe extern fun kr_s_worker_unlock(worker: int)

@safe extern fun kr_s_worker_signal(worker: int)

@safe extern fun kr_s_cpus() -> int

@safe extern fun kr_s_pause()

@safe extern fun kr_s_fence()

@safe extern fun kr_s_current_worker() -> int

@safe extern fun kr_s_current_task() -> int

@safe extern fun kr_s_worker_allocate_helper() -> int

@safe extern fun kr_s_current_worker_set(worker: int)

@safe extern fun kr_s_leave(job: int)

@safe extern fun kr_s_batch_read(batch, field: int) -> int

@safe extern fun kr_s_batch_write(batch, field, value: int)

@safe extern fun kr_s_seen_read(seen, field: int) -> int

@safe extern fun kr_s_seen_write(seen, worker, sequence, spin: int)

@safe extern fun kr_s_seed_present() -> bool

@safe extern fun kr_s_seed_value() -> u64

@safe extern fun kr_s_seed_read() -> u64

@safe extern fun kr_s_seed_write(value: u64)

@safe extern fun kr_s_save_main_thread()

@safe extern fun kr_s_is_main_thread() -> bool

fun kr_counter(value: int) -> int = value & 4294967295

export fun kr_task_one() -> bool {
    mode := kr_s_global_read(7)
    if mode < 0 {
        enabled := kr_s_seed_present()
        kr_s_seed_write(enabled ? kr_s_seed_value() * 0x9E3779B97F4A7C15 + 1 : u64(0))
        mode = enabled ? 1 : 0
        kr_s_global_write(7, mode)
    }
    return mode != 0
}

export fun kr_task_one_init() {
    enabled := kr_task_one()
    kr_s_save_main_thread()
    if enabled {
        kr_s_global_write(8, 1)
    }
}

export fun kr_task_one_here() -> bool = kr_task_one() && kr_s_is_main_thread()

export fun kr_task_one_first() -> bool {
    value := u64(kr_s_seed_read())
    value ^= value << 13
    value ^= value >> 7
    value ^= value << 17
    kr_s_seed_write(value)
    return ((value >> 32) & 1) != 0
}

fun kr_worker_lock(worker: int) {
    for _ in 0..8 {
        if kr_s_cpus() <= 1 {
            break
        }
        if kr_s_worker_trylock(worker) {
            return
        }
        for _ in 0..30 {
            kr_s_pause()
        }
    }
    kr_s_worker_lock(worker)
}

export fun kr_task_queue_pop(head, tail: int) -> int {
    job := kr_s_queue_read(head)
    if job != 0 {
        kr_s_queue_head_store(head, kr_s_task_read(job, 0))
        if kr_s_queue_read(head) == 0 {
            kr_s_queue_store(tail, 0)
        }
        kr_s_task_write(job, 0, 0)
    }
    return job
}

export fun kr_task_queue_push(head, tail, job: int) {
    kr_s_task_write(job, 0, 0)
    last := kr_s_queue_read(tail)
    if last != 0 {
        kr_s_task_write(last, 0, job)
    } else {
        kr_s_queue_head_store(head, job)
    }
    kr_s_queue_store(tail, job)
}

fun kr_publish(first, last: int) {
    kr_s_global_lock()
    tail := kr_s_global_queue_slot(false)
    previous := kr_s_queue_read(tail)
    if previous != 0 {
        kr_s_task_write(previous, 0, first)
    }
    else {
        kr_s_queue_head_store(kr_s_global_queue_slot(true), first)
    }
    kr_s_queue_store(tail, last)
    kr_s_global_unlock()
}

export fun kr_task_put_list(array, count: int) {
    if count == 0 {
        return
    }
    for i in 0..count - 1 {
        kr_s_task_write(kr_s_native_task_array_at(array, i, count), 0, kr_s_native_task_array_at(array, i + 1, count))
    }
    last := kr_s_native_task_array_at(array, count - 1, count)
    kr_s_task_write(last, 0, 0)
    kr_publish(kr_s_native_task_array_at(array, 0, count), last)
}

export fun kr_task_rq_put(worker, job: int) {
    for {
        head := kr_s_worker_read(worker, 0)
        tail := kr_s_worker_read(worker, 1)
        distance := kr_counter(tail - head)
        if distance < 256 {
            kr_s_ring_store(worker, tail % 256, job)
            kr_s_worker_write(worker, 2, kr_counter(tail + 1))
            return
        }
        half: int[129]
        n := distance / 2
        for i in 0..n {
            half[i] = kr_s_ring_load(worker, kr_counter(head + i) % 256)
        }
        if !kr_s_ring_cas_head(worker, head, kr_counter(head + n)) {
            continue
        }
        for i in 0..n - 1 {
            kr_s_task_write(half[i], 0, half[i + 1])
        }
        kr_s_task_write(half[n - 1], 0, job)
        kr_s_task_write(job, 0, 0)
        kr_publish(half[0], job)
        return
    }
}

export fun kr_task_rq_get(worker: int) -> int {
    for {
        head := kr_s_worker_read(worker, 0)
        tail := kr_s_worker_read(worker, 1)
        if head == tail {
            return 0
        }
        job := kr_s_ring_load(worker, head % 256)
        if kr_s_ring_cas_head(worker, head, kr_counter(head + 1)) {
            return job
        }
    }
}

export fun kr_task_rq_steal(worker, victim: int) -> int {
    for {
        head := kr_s_worker_read(victim, 0)
        tail := kr_s_worker_read(victim, 10)
        n := kr_counter(tail - head)
        n = kr_s_worker_read(worker, 4) != 0 ? (n > 0 ? 1 : 0) : n - n / 2
        if n == 0 {
            return 0
        }
        if n > 129 {
            continue
        }
        got: int[129]
        for i in 0..n {
            got[i] = kr_s_ring_load(victim, kr_counter(head + i) % 256)
        }
        if !kr_s_ring_cas_head(victim, head, kr_counter(head + n)) {
            continue
        }
        for i in 1..n {
            kr_task_rq_put(worker, got[i])
        }
        return got[0]
    }
}

export fun kr_task_rq_any(worker: int) -> bool = kr_s_worker_read(worker, 0) != kr_s_worker_read(worker, 10)

export fun kr_task_unidle(worker: int) {
    if kr_s_worker_read(worker, 8) == 0 {
        return
    }
    kr_s_worker_write(worker, 0, 0)
    kr_s_global_add(0, -1)
}

export fun kr_task_wake_workers(want_one: bool) {
    kr_s_fence()
    if !want_one && kr_s_global_read(0) > 0 {
        return
    }
    if kr_s_global_read(1) == 0 {
        return
    }
    worker := kr_s_global_read(2)
    for worker != 0 {
        if kr_s_worker_read(worker, 4) == 0 && kr_s_worker_read(worker, 6) != 0 {
            kr_worker_lock(worker)
            was_idle := kr_s_worker_read(worker, 8) != 0
            if was_idle {
                kr_task_unidle(worker)
                kr_s_worker_signal(worker)
            }
            kr_s_worker_unlock(worker)
            if was_idle {
                return
            }
        }
        worker = kr_s_worker_read(worker, 5)
    }
}

export fun kr_task_ready(worker, job: int, next: bool) {
    priority := next
    if worker != 0 && kr_task_one_here() {
        priority = kr_task_one_first()
    }
    current := job
    if worker == 0 {
        kr_s_task_write(job, 0, 0)
        kr_publish(job, job)
        kr_task_wake_workers(false)
        return
    }
    if priority {
        current = kr_s_next_exchange(worker, job)
        kr_s_worker_write(worker, 1, kr_counter(kr_s_worker_read(worker, 3) + 1))
        if current == 0 {
            return
        }
    }
    kr_task_rq_put(worker, current)
}

export fun kr_task_any(worker: int, nexts: bool) -> bool {
    if kr_s_worker_read(worker, 2) != 0 || kr_task_rq_any(worker) || kr_s_global_read(3) != 0 {
        return true
    }
    other := kr_s_global_read(2)
    for other != 0 {
        if other != worker && (kr_task_rq_any(other) || (nexts && kr_s_worker_read(other, 2) != 0)) {
            return true
        }
        other = kr_s_worker_read(other, 5)
    }
    return false
}

fun kr_find(worker: int, observation: *KrObservation, spin: int) -> int {
    if kr_s_worker_read(worker, 2) != 0 {
        job := kr_s_next_exchange(worker, 0)
        if job != 0 {
            return job
        }
    }
    local := kr_task_rq_get(worker)
    if local != 0 {
        return local
    }
    if kr_s_global_read(3) != 0 {
        more: int[32]
        n := 0
        kr_s_global_lock()
        head := kr_s_global_queue_slot(true)
        tail := kr_s_global_queue_slot(false)
        job := kr_task_queue_pop(head, tail)
        for job != 0 && n < 32 && kr_s_queue_read(head) != 0 && kr_s_worker_read(worker, 4) == 0 {
            more[n] = kr_task_queue_pop(head, tail)
            n += 1
        }
        kr_s_global_unlock()
        for i in 0..n {
            kr_task_rq_put(worker, more[i])
        }
        if job != 0 {
            return job
        }
    }
    other := kr_s_global_read(2)
    for other != 0 {
        if other != worker {
            if kr_task_rq_any(other) {
                job := kr_task_rq_steal(worker, other)
                if job != 0 {
                    return job
                }
            }
            if kr_s_worker_read(other, 2) != 0 && kr_task_one() {
                job := kr_s_worker_read(other, 2)
                if job != 0 && kr_s_next_cas(other, job, 0) {
                    return job
                }
                other = kr_s_worker_read(other, 5)
                continue
            }
            if kr_s_worker_read(other, 2) != 0 {
                sequence := kr_s_worker_read(other, 9)
                if observation.worker != other || observation.sequence != sequence {
                    observation.worker = other
                    observation.sequence = u32(sequence)
                    observation.at = i32(spin)
                }
                else if spin - observation.at > 200 {
                    job := kr_s_worker_read(other, 2)
                    if job != 0 && kr_s_worker_read(other, 9) == sequence && kr_s_next_cas(other, job, 0) {
                        return job
                    }
                }
            }
        }
        other = kr_s_worker_read(other, 5)
    }
    return 0
}

export fun kr_task_check_end() {
    if kr_s_global_read(6) == 0 || kr_s_global_read(5) != kr_s_global_read(4) {
        return
    }
    kr_s_global_lock()
    kr_s_done_broadcast()
    kr_s_global_unlock()
}

export fun kr_task_unpark(job: int) -> bool {
    for {
        state := kr_s_task_read(job, 1)
        if state == 2 {
            kr_s_global_add(1, -1)
            kr_s_task_write(job, 1, 0)
            return true
        }
        if state == 3 || kr_s_task_cas(job, state, 3) {
            return false
        }
    }
}

export fun kr_task_wake(job: int) {
    if !kr_task_unpark(job) {
        return
    }
    worker := kr_s_current_worker()
    if worker == 0 {
        worker = kr_task_helper()
    }
    batch := kr_s_worker_read(worker, 7)
    if batch != 0 {
        if kr_s_batch_read(batch, 0) != 0 && kr_s_batch_read(batch, 1) == 0 {
            kr_s_batch_write(batch, 0, job)
        }
        else {
            kr_task_rq_put(worker, job)
            kr_s_batch_write(batch, 1, 1)
        }
        return
    }
    kr_task_ready(worker, job, kr_s_worker_read(worker, 4) == 0)
    kr_task_wake_workers(false)
}

export fun kr_task_park_step() -> bool {
    job := kr_s_current_task()
    if !kr_s_task_cas(job, 0, 1) {
        kr_s_task_write(job, 1, 0)
        return false
    }
    return true
}

export fun kr_task_park() {
    job := kr_s_current_task()
    if !kr_s_task_cas(job, 0, 1) {
        kr_s_task_write(job, 1, 0)
        return
    }
    kr_s_leave(job)
}

export fun kr_task_back(worker, job: int) {
    kr_task_ready(kr_s_worker_read(worker, 4) != 0 ? 0 : worker, job, false)
}

export fun kr_task_helper() -> int {
    current := kr_s_current_worker()
    if current != 0 {
        return current
    }
    worker := kr_s_worker_allocate_helper()
    kr_s_worker_write(worker, 3, 1)
    kr_s_global_lock()
    kr_s_worker_write(worker, 4, kr_s_global_read(8))
    kr_s_global_write(9, worker)
    kr_s_global_unlock()
    kr_s_current_worker_set(worker)
    return worker
}

@safe extern fun kr_s_execute_into(worker, job: int, after: ptr[int]) -> bool

@safe extern fun kr_s_job_free(job: int)

@safe extern fun kr_s_current_task_set(job: int)

@safe extern fun kr_s_worker_give_cas(worker, before, after: int) -> bool

@safe extern fun kr_s_global_cas(field, before, after: int) -> bool

@safe extern fun kr_s_mono_ns() -> int

@safe extern fun kr_s_nap()

@safe extern fun kr_s_sleep_ns(ns: int)

@safe extern fun kr_s_worker_wait(worker, ns: int)

@safe extern fun kr_s_done_wait()

@safe extern fun kr_s_deadlock()

@safe extern fun kr_s_worker_os_init(worker: int)

@safe extern fun kr_s_watch_os_init()

@safe extern fun kr_s_turn_reset(worker: int)

export fun kr_task_run_on(worker, job: int) {
    kr_s_turn_reset(worker)
    kr_s_worker_write(worker, 5, kr_counter(kr_s_worker_read(worker, 11) + 1))
    after := 0
    entered: bool
    unsafe {
        entered = kr_s_execute_into(worker, job, addr(after))
    }
    kr_s_worker_write(worker, 5, kr_counter(kr_s_worker_read(worker, 11) + 1))
    if !entered {
        return
    }
    if after != 0 {
        kr_task_back(worker, after)
    }
    if kr_s_task_read(job, 2) != 0 {
        kr_s_job_free(job)
        kr_s_global_add(4, -1)
        kr_task_check_end()
        return
    }
    if kr_s_task_read(job, 4) != 0 {
        kr_s_task_write(job, 2, 0)
        kr_task_ready(0, job, false)
        return
    }
    if kr_s_task_cas(job, 1, 2) {
        kr_s_global_add(1, 1)
        kr_task_check_end()
        return
    }
    kr_s_task_write(job, 1, 0)
    kr_task_back(worker, job)
}

export fun kr_task_stalled(allowed_threads: int, ending: bool) -> bool {
    live := kr_s_global_read(5)
    if (ending && live == 0) || live != kr_s_global_read(4) {
        return false
    }
    if kr_s_global_read(9) > allowed_threads {
        return false
    }
    return live == kr_s_global_read(4) && live == kr_s_global_read(5)
}

export fun kr_task_wait_all() {
    if kr_task_one() {
        worker := kr_task_helper()
        observation: KrObservation
        for kr_s_global_read(5) > 0 {
            job := kr_find(worker, *observation, 64)
            if job != 0 {
                kr_task_run_on(worker, job)
                continue
            }
            if kr_task_stalled(0, true) {
                kr_s_deadlock()
            }
            kr_s_pause()
        }
    }
    kr_s_global_lock()
    kr_s_global_write(11, 1)
    for kr_s_global_read(5) > 0 {
        if kr_task_stalled(0, true) {
            kr_s_global_unlock()
            kr_s_deadlock()
        }
        kr_s_done_wait()
    }
    kr_s_global_unlock()
}

export fun kr_task_one_turn() {
    if !kr_task_one() || kr_s_global_read(10) != 0 || kr_s_global_read(11) != 0 || !kr_s_is_main_thread() {
        return
    }
    job := kr_s_current_task()
    worker := job != 0 ? kr_s_current_worker() : kr_task_helper()
    if worker == 0 || kr_s_worker_read(worker, 15) != 0 || !kr_task_any(worker, true) || !kr_task_one_first() {
        return
    }
    if job != 0 && kr_s_task_read(job, 3) == 0 {
        kr_s_task_write(job, 2, 1)
        kr_s_leave(job)
        return
    }
    observation: KrObservation
    kr_s_worker_write(worker, 6, job != 0 ? 1 : 0)
    for {
        other := kr_find(worker, *observation, 64)
        if other == 0 {
            break
        }
        kr_task_run_on(worker, other)
        if !kr_task_one_first() {
            break
        }
    }

    kr_s_worker_write(worker, 6, 0)
    if job != 0 {
        kr_s_current_task_set(job)
    }
}

export fun kr_task_give() {
    if kr_s_global_read(7) > 0 {
        kr_task_one_turn()
        return
    }
    worker := kr_s_current_worker()
    if worker == 0 || !kr_s_worker_give_cas(worker, 1, 0) {
        return
    }
    kr_s_global_add(3, -1)
    job := kr_s_current_task()
    if job == 0 || kr_s_worker_read(worker, 15) != 0 || kr_s_global_read(10) != 0 || kr_s_global_read(11) != 0 {
        return
    }
    if kr_s_task_read(job, 3) == 0 {
        kr_s_task_write(job, 2, 1)
        kr_s_leave(job)
        return
    }
    kr_s_worker_write(worker, 6, 1)
    until := kr_s_mono_ns() + 10000000
    observation: KrObservation
    for kr_s_mono_ns() < until {
        other := kr_find(worker, *observation, 0)
        if other == 0 {
            break
        }
        kr_task_run_on(worker, other)
    }

    kr_s_worker_write(worker, 6, 0)
    kr_s_current_task_set(job)
}

export fun kr_task_give_step() -> bool {
    if kr_s_global_read(7) > 0 {
        turns := kr_counter(kr_s_global_read(13) + 1)
        kr_s_global_write(10, turns)
        job := kr_s_current_task()
        if (turns & 1023) != 0 || job == 0 || kr_s_global_read(10) != 0 || kr_s_global_read(11) != 0 || !kr_s_is_main_thread() {
            return false
        }
        worker := kr_s_current_worker()
        if worker == 0 || kr_s_worker_read(worker, 15) != 0 || !kr_task_any(worker, true) || !kr_task_one_first() {
            return false
        }
        kr_s_task_write(job, 2, 1)
        return true
    }
    worker := kr_s_current_worker()
    if worker == 0 || !kr_s_worker_give_cas(worker, 1, 0) {
        return false
    }
    kr_s_global_add(3, -1)
    job := kr_s_current_task()
    if job == 0 || kr_s_global_read(10) != 0 || kr_s_global_read(11) != 0 {
        return false
    }
    kr_s_task_write(job, 2, 1)
    return true
}

export fun kr_task_watch() {
    kr_s_watch_os_init()
    quiet := 0
    for {
        kr_s_sleep_ns(quiet > 10 ? 100000000 : 10000000)
        busy := false
        worker := kr_s_global_read(2)
        for worker != 0 {
            runs := kr_s_worker_read(worker, 11)
            if (runs & 1) != 0 {
                busy = true
                if runs == kr_s_worker_read(worker, 16) && kr_s_worker_give_cas(worker, 0, 1) {
                    kr_s_global_add(3, 1)
                }
            }
            kr_s_worker_write(worker, 8, runs)
            worker = kr_s_worker_read(worker, 5)
        }
        quiet = busy ? 0 : quiet + 1
    }
}

export fun kr_task_worker(worker: int) {
    kr_s_worker_os_init(worker)
    kr_s_current_worker_set(worker)
    for {
        observation: KrObservation
        job := kr_find(worker, *observation, 0)
        if job == 0 {
            looks := kr_s_global_read(0) == 0 && kr_s_global_cas(0, 0, 1)
            spin := 1
            for looks && job == 0 && spin < 576 {
                if (spin & 15) == 0 {
                    observed := observation.worker
                    stays := (spin & 63) == 0 && observed != 0 && kr_s_worker_read(observed, 9) == observation.sequence && kr_s_worker_read(observed, 2) != 0
                    if kr_task_any(worker, false) || (spin & 63) == 0 || (stays && spin - observation.at > 200) {
                        job = kr_find(worker, *observation, spin)
                    }
                }
                if job != 0 {
                    break
                }
                if spin < 64 {
                    kr_s_pause()
                }
                else {
                    if kr_s_worker_read(worker, 13) != 0 {
                        break
                    }
                    kr_s_nap()
                    spin += 15
                }
                spin += 1
            }
            if looks {
                kr_s_global_add(2, -1)
            }
            if job != 0 && kr_task_any(worker, false) {
                kr_task_wake_workers(false)
            }
            if job == 0 {
                kr_worker_lock(worker)
                kr_s_worker_write(worker, 7, 1)
                kr_s_global_add(0, 1)
                if kr_task_any(worker, false) {
                    kr_task_unidle(worker)
                    kr_s_worker_unlock(worker)

                    continue
                }
                if kr_task_any(worker, true) {
                    kr_s_worker_wait(worker, 1000000)
                    kr_task_unidle(worker)
                }
                for kr_s_worker_read(worker, 8) != 0 {
                    kr_s_worker_wait(worker, -1)
                }
                kr_s_worker_unlock(worker)

                continue
            }
        }

        kr_task_run_on(worker, job)
    }
}

@safe extern fun kr_n_spawn_read(field, worker: int) -> int

@safe extern fun kr_n_spawn_write(field, worker, value: int)

@safe extern fun kr_n_allocate_worker() -> int

@safe extern fun kr_n_launch_watch()

@safe extern fun kr_n_launch_worker(worker: int) -> bool

@safe extern fun kr_n_spawn_failure()

@safe extern fun kr_n_net_read(field: int) -> int

@safe extern fun kr_n_net_write(field, value: int)

@safe extern fun kr_n_net_lock()

@safe extern fun kr_n_net_unlock()

@safe extern fun kr_n_net_timer_arm(ns: int) -> bool

@safe extern fun kr_n_net_timer_failure()

export fun kr_task_net_guard(accepted: int) {
    grace := accepted == 2 ? 500000 : 1000000
    if accepted != 0 {
        kr_n_net_write(0, 1)
    }
    deadline := kr_n_net_read(0)
    if deadline != 0 && kr_n_net_read(1) != 0 {
        return
    }
    now := kr_s_mono_ns()
    if deadline - now > grace / 2 {
        return
    }
    kr_n_net_lock()
    deadline = kr_n_net_read(0)
    if deadline == 0 || (kr_n_net_read(1) == 0 && deadline - now <= grace / 2) {
        if !kr_n_net_timer_arm(grace) {
            kr_n_net_timer_failure()
        }
        kr_n_net_write(1, now + grace)
    }
    kr_n_net_unlock()
}

export fun kr_task_add_worker() {
    if kr_n_spawn_read(0, 0) == 0 && kr_n_spawn_read(2, 0) == 0 {
        kr_n_launch_watch()
    }
    worker := kr_n_allocate_worker()
    if kr_n_spawn_read(3, 0) != 0 && kr_s_cpus() > 1 {
        kr_n_spawn_write(3, worker, kr_n_spawn_read(8, 0))
    }
    kr_s_worker_write(worker, 4, kr_s_global_read(8))
    kr_s_global_write(9, worker)
    kr_n_spawn_write(0, 0, kr_n_spawn_read(0, 0) + 1)
    if !kr_n_launch_worker(worker) {
        kr_n_spawn_failure()
    }
}

export fun kr_task_grow(most: int) {
    if kr_n_spawn_read(1, 0) >= most || kr_task_one() {
        return
    }
    kr_s_global_lock()
    add := true
    worker := kr_s_global_read(8)
    for worker != 0 {
        if kr_s_worker_read(worker, 4) == 0 && kr_s_worker_read(worker, 6) != 0 {
            add = false
        }
        worker = kr_s_worker_read(worker, 5)
    }
    if add && kr_n_spawn_read(0, 0) < most {
        kr_task_add_worker()
    }
    kr_s_global_unlock()
}

export fun kr_task_start(job: int) {
    kr_s_global_add(4, 1)
    current := kr_s_current_task() != 0 ? kr_s_current_worker() : 0
    if current != 0 && kr_s_worker_read(current, 4) == 0 {
        kr_task_ready(current, job, false)
        accepted := kr_n_spawn_read(5, current)
        if accepted != 0 {
            kr_n_spawn_write(2, current, 0)
            pending := kr_counter(kr_s_worker_read(current, 1) - kr_s_worker_read(current, 0))
            if pending < 64 && kr_s_global_read(3) == 0 && kr_n_spawn_read(1, 0) >= kr_s_cpus() {
                kr_task_net_guard(accepted)
                return
            }
        }
        kr_task_grow(kr_s_cpus())
        kr_task_wake_workers(false)
        return
    }
    worker := kr_task_helper()
    if kr_counter(kr_s_worker_read(worker, 10) - kr_s_worker_read(worker, 0)) >= 256 && kr_s_current_task() == 0 && kr_s_global_read(10) == 0 && kr_s_global_read(11) == 0 {
        other := kr_task_rq_get(worker)
        if other != 0 {
            kr_task_run_on(worker, other)
        }
    }
    if kr_task_one_here() && kr_task_one_first() {
        kr_task_ready(worker, job, true)
    } else {
        kr_task_rq_put(worker, job)
    }
    cpus := kr_s_cpus()
    kr_task_grow(cpus > 1 ? cpus - 1 : 1)
    tail := kr_s_worker_read(worker, 1)
    burst := kr_counter(tail - kr_s_worker_read(worker, 0)) == 8 && kr_counter(tail - kr_n_spawn_read(4, worker)) >= 256 && kr_s_global_read(1) != 0
    if burst {
        kr_n_spawn_write(1, worker, tail)
    }
    kr_task_wake_workers(burst)
}

export fun kr_task_find(worker, seen, spin: int) -> int {
    observation := KrObservation{worker: int(kr_s_seen_read(seen, 0)), sequence: u32(kr_s_seen_read(seen, 1)), at: i32(kr_s_seen_read(seen, 2))}
    result := kr_find(worker, *observation, spin)
    kr_s_seen_write(seen, observation.worker, int(observation.sequence), int(observation.at))
    return result
}

@safe extern fun kr_x_read(collection, object, field: int) -> int

@safe extern fun kr_x_write(collection, object, field, value: int)

@safe extern fun kr_x_stack_at(index: int) -> int

@safe extern fun kr_x_publish_stack(index, stack: int)

@safe extern fun kr_x_allocate_stack() -> int

@safe extern fun kr_x_next_turn() -> int

@safe extern fun kr_x_lock(stack: int)

@safe extern fun kr_x_unlock(stack: int)

@safe extern fun kr_x_save(job: int)

@safe extern fun kr_x_load(job: int)

// Choose a shared stack, bounded by the existing per-runtime storage capacity.
export fun kr_stack_for(job: int) -> int {
    tried := 0
    for {
        count := kr_x_read(0, 0, 0)
        if count < 64 || (tried > count && count < 1024) {
            kr_s_global_lock()
            created := 0
            index := kr_x_read(0, 0, 1)
            if index < 1024 {
                created = kr_x_allocate_stack()
                kr_x_write(1, created, 0, job)
                kr_x_publish_stack(index, created)
                kr_x_write(0, 0, 0, index + 1)
            }
            kr_s_global_unlock()
            if created != 0 {
                return created
            }
            count = kr_x_read(0, 0, 0)
        }
        index := kr_x_next_turn()
        stack := kr_x_stack_at(index % count)
        kr_x_lock(stack)
        if kr_x_read(1, stack, 0) == 0 {
            kr_x_write(1, stack, 0, job)
            previous := kr_x_read(1, stack, 1)
            kr_x_write(1, stack, 1, 0)
            kr_x_unlock(stack)
            if previous != 0 {
                kr_x_save(previous)
            }
            return stack
        }
        kr_x_unlock(stack)
        tried += 1
    }
}

// A resumed task either claims its stack or waits behind its current owner.
export fun kr_stack_take(job: int) -> bool {
    stack := kr_x_read(2, job, 0)
    kr_x_lock(stack)
    owner := kr_x_read(1, stack, 0)
    if owner != 0 && owner != job {
        kr_x_write(2, job, 1, 0)
        tail := kr_x_read(1, stack, 3)
        if tail != 0 {
            kr_x_write(2, tail, 1, job)
        } else {
            kr_x_write(1, stack, 2, job)
        }
        kr_x_write(1, stack, 3, job)
        kr_x_unlock(stack)
        return false
    }
    kr_x_write(1, stack, 0, job)
    previous := kr_x_read(1, stack, 1)
    kr_x_write(1, stack, 1, 0)
    kr_x_unlock(stack)
    if previous != 0 && previous != job {
        kr_x_save(previous)
    }
    if previous != job && kr_x_read(2, job, 2) != 0 {
        kr_x_load(job)
    }
    return true
}

// Release the shared stack and hand its ownership to one queued resumption.
export fun kr_stack_leave(job: int) -> int {
    stack := kr_x_read(2, job, 0)
    kr_x_lock(stack)
    kr_x_write(1, stack, 1, kr_s_task_read(job, 2) != 0 ? 0 : job)
    next := kr_x_read(1, stack, 2)
    if next != 0 {
        following := kr_x_read(2, next, 1)
        kr_x_write(1, stack, 2, following)
        if following == 0 {
            kr_x_write(1, stack, 3, 0)
        }
    }
    kr_x_write(1, stack, 0, next)
    kr_x_unlock(stack)
    return next
}

struct KrTime {
    seconds, nanoseconds: int
}

@safe extern fun kr_y_read(collection, object, field: int) -> int

@safe extern fun kr_y_write(collection, object, field, value: int)

@safe extern fun kr_y_heap_get(index: int) -> int

@safe extern fun kr_y_heap_set(index, timer: int)

@safe extern fun kr_y_resize_heap(capacity: int) -> bool

@safe extern fun kr_y_clock_init()

@safe extern fun kr_y_now(seconds, nanoseconds: ptr[int])

@safe extern fun kr_y_lock()

@safe extern fun kr_y_unlock()

@safe extern fun kr_y_wait(timed: bool)

@safe extern fun kr_y_signal()

@safe extern fun kr_y_launch() -> bool

@safe extern fun kr_y_os_init()

@safe extern fun kr_y_slack_supported() -> bool

@safe extern fun kr_y_set_slack(ns: int)

@safe extern fun kr_y_threads_add(count: int)

@safe extern fun kr_y_pool_flush()

@safe extern fun kr_y_new_timer() -> int

@safe extern fun kr_y_free_timer(timer: int)

@safe extern fun kr_y_wait_timer(wait: int) -> int

@safe extern fun kr_y_literal(kind: int) -> int

@safe extern fun kr_y_error(where, code: int)

@safe extern fun kr_y_channel_new(where: int) -> int

@safe extern fun kr_y_channel_ref(channel: int) -> int

@safe extern fun kr_y_channel_unref(channel: int) -> bool

@safe extern fun kr_y_channel_free(channel: int)

@safe extern fun kr_y_channel_close(channel: int)

@safe extern fun kr_y_channel_recv_bool(channel, where: int)

fun kr_timer_before(a, b: KrTime) -> bool = a.seconds < b.seconds || (a.seconds == b.seconds && a.nanoseconds < b.nanoseconds)

export fun kr_timer_times_before(a_seconds, a_nanos, b_seconds, b_nanos: int) -> bool {
    return kr_timer_before(KrTime{seconds: a_seconds, nanoseconds: a_nanos}, KrTime{seconds: b_seconds, nanoseconds: b_nanos})
}

fun kr_timer_time(timer: int) -> KrTime = KrTime{seconds: kr_y_read(1, timer, 0), nanoseconds: kr_y_read(1, timer, 1)}

fun kr_timer_now() -> KrTime {
    value: KrTime
    unsafe {
        kr_y_now(addr(value.seconds), addr(value.nanoseconds))
    }
    return value
}

export fun kr_timer_put(index, timer: int) {
    kr_y_heap_set(index, timer)
    kr_y_write(1, timer, 2, index)
}

export fun kr_timer_fix(index: int) {
    at := index
    timer := kr_y_heap_get(at)
    for at > 0 && kr_timer_before(kr_timer_time(timer), kr_timer_time(kr_y_heap_get((at - 1) / 2))) {
        kr_timer_put(at, kr_y_heap_get((at - 1) / 2))
        at = (at - 1) / 2
    }
    for {
        child := 2 * at + 1
        count := kr_y_read(0, 0, 0)
        if child >= count {
            break
        }
        if child + 1 < count && kr_timer_before(kr_timer_time(kr_y_heap_get(child + 1)), kr_timer_time(kr_y_heap_get(child))) {
            child += 1
        }
        if !kr_timer_before(kr_timer_time(kr_y_heap_get(child)), kr_timer_time(timer)) {
            break
        }
        kr_timer_put(at, kr_y_heap_get(child))
        at = child
    }
    kr_timer_put(at, timer)
}

export fun kr_timer_take(timer: int) {
    at := kr_y_read(1, timer, 2)
    kr_y_write(1, timer, 2, -1)
    count := kr_y_read(0, 0, 0) - 1
    kr_y_write(0, 0, 0, count)
    last := kr_y_heap_get(count)
    if last != timer {
        kr_timer_put(at, last)
        kr_timer_fix(at)
    }
}

fun kr_timer_threads_end() {
    kr_y_pool_flush()
    kr_y_threads_add(-1)
    kr_task_check_end()
}

fun kr_timer_resume_values(values: &int[32], count: int, first: bool) {
    worker := kr_task_helper()
    queued := false
    for i in 0..count {
        if kr_task_unpark(values[i]) {
            kr_task_rq_put(worker, values[i])
            queued = true
        }
    }
    if queued {
        kr_task_wake_workers(first)
    }
    kr_y_threads_add(-count)
    kr_task_check_end()
}

export fun kr_timer_resume(array, count: int, first: bool) {
    values: int[32]
    for i in 0..count {
        values[i] = kr_s_native_task_array_at(array, i, count)
    }
    kr_timer_resume_values(values, count, first)
}

export fun kr_timer_loop() {
    kr_y_os_init()
    precise := false
    first := true
    kr_y_lock()
    for {
        for kr_y_read(0, 0, 0) == 0 {
            kr_y_wait(false)
            first = true
        }
        now := kr_timer_now()
        timer := kr_y_heap_get(0)
        due := kr_timer_time(timer)
        if kr_timer_before(now, due) {
            count := kr_y_read(0, 0, 0)
            if kr_y_slack_supported() && (precise ? count > 256 : count <= 64) {
                precise = !precise
                kr_y_set_slack(precise ? 1000 : 50000)
            }
            kr_y_write(0, 0, 4, due.seconds)
            kr_y_write(0, 0, 5, due.nanoseconds)
            kr_y_write(0, 0, 3, 1)
            kr_y_wait(true)
            kr_y_write(0, 0, 3, 0)
            first = true
            continue
        }
        if kr_y_read(1, timer, 3) == 2 {
            values: int[32]
            count := 0
            for {
                values[count] = kr_y_read(1, timer, 5)
                count += 1
                kr_timer_take(timer)
                if count == 32 || kr_y_read(0, 0, 0) == 0 {
                    break
                }
                timer = kr_y_heap_get(0)
                if kr_y_read(1, timer, 3) != 2 || kr_timer_before(now, kr_timer_time(timer)) {
                    break
                }
            }
            prompt := first && kr_y_read(0, 0, 0) <= 256
            kr_y_unlock()
            kr_timer_resume_values(values, count, prompt)
            first = false
        } else {
            kr_timer_take(timer)
            kind := kr_y_read(1, timer, 3)
            channel := kr_y_read(1, timer, 4)
            kr_y_unlock()
            if kind == 1 {
                kr_y_channel_close(channel)
            }
            else {
                _ = kr_chan_timer_send_bool(channel)
                kr_y_free_timer(timer)
            }
            if kr_y_channel_unref(channel) {
                kr_y_channel_free(channel)
            }
            kr_timer_threads_end()
        }
        kr_y_lock()
    }
}

export fun kr_timer_schedule(timer: int, seconds: f64, where: int) {
    kr_y_clock_init()
    at := kr_timer_now()
    if !(seconds < 9223372036.0) {
        kr_y_error(where, 0)
    }
    delay := seconds < 0 ? 0.0 : seconds
    ns := int(delay * 1e9)
    at.seconds += ns / 1000000000
    at.nanoseconds += ns % 1000000000
    if at.nanoseconds >= 1000000000 {
        at.seconds += 1
        at.nanoseconds -= 1000000000
    }
    kr_y_write(1, timer, 0, at.seconds)
    kr_y_write(1, timer, 1, at.nanoseconds)
    kr_y_threads_add(1)
    kr_y_lock()
    count := kr_y_read(0, 0, 0)
    capacity := kr_y_read(0, 0, 1)
    if count == capacity {
        next := capacity != 0 ? capacity * 2 : 64
        if !kr_y_resize_heap(next) {
            kr_y_error(where, 3)
        }
    }
    kr_y_write(0, 0, 0, count + 1)
    kr_timer_put(count, timer)
    kr_timer_fix(kr_y_read(1, timer, 2))
    if kr_y_read(0, 0, 2) == 0 {
        kr_y_write(0, 0, 2, 1)
        if !kr_y_launch() {
            kr_y_error(where, 1)
        }
    }
    if kr_y_read(1, timer, 2) == 0 {
        awake := KrTime{seconds: kr_y_read(0, 0, 4), nanoseconds: kr_y_read(0, 0, 5)}
        if kr_y_read(0, 0, 3) == 0 || kr_timer_before(kr_timer_time(timer), awake) {
            kr_y_signal()
        }
    }
    kr_y_unlock()
}

export fun kr_timer_sleep_step(wait: int, seconds: f64, where: int) -> bool {
    kr_task_one_turn()
    if kr_s_global_read(10) != 0 {
        kr_y_error(where, 2)
    }
    timer := kr_y_wait_timer(wait)
    kr_y_write(1, timer, 3, 2)
    kr_y_write(1, timer, 5, kr_s_current_task())
    kr_timer_schedule(timer, seconds, where)
    return kr_task_park_step()
}

export fun kr_timer_add(seconds: f64, channel: int, close: bool, where: int) -> int {
    timer := kr_y_new_timer()
    kr_y_write(1, timer, 3, close ? 1 : 0)
    kr_y_write(1, timer, 4, kr_y_channel_ref(channel))
    kr_timer_schedule(timer, seconds, where)
    return close ? timer : 0
}

export fun kr_timer_after(seconds: f64, where: int) -> int {
    channel := kr_y_channel_new(where)
    _ = kr_timer_add(seconds, channel, false, where)
    return channel
}

export fun kr_timer_deadline(seconds: f64, channel: int) -> int = kr_timer_add(seconds, channel, true, kr_y_literal(0))

export fun kr_timer_cancel(timer: int) {
    kr_y_lock()
    pending := kr_y_read(1, timer, 2) >= 0
    channel := pending ? kr_y_read(1, timer, 4) : 0
    if pending {
        kr_timer_take(timer)
    }
    kr_y_unlock()
    if pending {
        if kr_y_channel_unref(channel) {
            kr_y_channel_free(channel)
        }
        kr_timer_threads_end()
    }
    kr_y_free_timer(timer)
}

export fun kr_timer_task_sleep(ns: int) -> bool {
    if kr_s_current_task() == 0 {
        return false
    }
    where := kr_y_literal(2)
    channel := kr_timer_after(f64(ns) / 1e9, where)
    kr_y_channel_recv_bool(channel, where)
    if kr_y_channel_unref(channel) {
        kr_y_channel_free(channel)
    }
    return true
}

@safe extern fun kr_l_read(job, field: int) -> int

@safe extern fun kr_l_write(job, field, value: int)

@safe extern fun kr_l_temp_get() -> int

@safe extern fun kr_l_temp_set(value: int)

@safe extern fun kr_l_temp_trim() -> int

@safe extern fun kr_l_temp_release()

@safe extern fun kr_l_call_step(job: int) -> int

@safe extern fun kr_l_call_run(job: int)

@safe extern fun kr_l_context_make(job: int)

@safe extern fun kr_l_context_enter(worker, job: int)

@safe extern fun kr_l_stack_pointer(job: int)

@safe extern fun kr_l_is_windows() -> bool

@safe extern fun kr_l_pool_put(memory, size: int)

@safe extern fun kr_l_destroy_fiber(job: int)

@safe extern fun kr_l_delete_windows_fiber(job: int)

@safe extern fun kr_l_allocate_frame(size: int) -> int

@safe extern fun kr_l_frame_error()

@safe extern fun kr_l_frame_head(stepped: bool) -> int

@safe extern fun kr_l_frame_job(frame: int, stepped: bool) -> int

@safe extern fun kr_l_set_callback(job, callback: int, stepped: bool)

@safe extern fun kr_l_pool_step() -> int

@safe extern fun kr_l_pool_max() -> int

@safe extern fun kr_l_size_max() -> int

export fun kr_life_frame(head, size: int) -> int {
    if size < 0 || head < 0 || size > kr_l_size_max() - head {
        kr_l_frame_error()
    }
    bytes := head + size
    memory := kr_l_allocate_frame(bytes)
    if bytes <= kr_l_pool_max() {
        kr_l_write(memory, 8, (bytes + kr_l_pool_step() - 1) / kr_l_pool_step())
    }
    return memory + head
}

export fun kr_life_run(callback, frame: int, stepped: bool) {
    job := kr_l_frame_job(frame, stepped)
    kr_l_set_callback(job, callback, stepped)
    kr_task_start(job)
}

export fun kr_life_free(job: int) {
    if kr_s_task_read(job, 3) == 0 {
        if kr_l_is_windows() {
            if kr_l_read(job, 1) != 0 {
                kr_l_delete_windows_fiber(job)
            }
        } else {
            kr_l_pool_put(kr_l_read(job, 4), kr_l_read(job, 5))
        }
        kr_l_pool_put(kr_l_read(job, 6), kr_l_read(job, 7))
        kr_l_destroy_fiber(job)
    }
    kr_l_pool_put(job, kr_l_read(job, 8) * kr_l_pool_step())
}

export fun kr_life_main(job: int) {
    kr_l_call_run(job)
    kr_l_temp_release()
    kr_l_write(job, 9, 1)
    kr_s_leave(job)
}

export fun kr_life_enter(worker, job: int, after: ptr[int]) -> bool {
    if kr_s_task_read(job, 3) != 0 {
        mine := kr_l_temp_get()
        kr_l_temp_set(kr_l_read(job, 0))
        kr_l_write(job, 0, 0)
        kr_s_current_task_set(job)
        done := kr_l_call_step(job) != 0
        kr_l_write(job, 9, done ? 1 : 0)
        if done {
            kr_l_temp_release()
        }
        temporary := kr_l_temp_trim()
        kr_s_current_task_set(0)
        kr_l_write(job, 0, temporary)
        kr_l_temp_set(mine)
        unsafe {
            after[0] = 0
        }
        return true
    }
    if !kr_l_is_windows() && kr_l_read(job, 1) != 0 && !kr_stack_take(job) {
        return false
    }
    kr_l_write(job, 2, worker)
    if kr_l_read(job, 1) == 0 {
        kr_l_write(job, 1, 1)
        if !kr_l_is_windows() {
            kr_l_write(job, 3, kr_stack_for(job))
        }
        kr_l_context_make(job)
    }
    mine := kr_l_temp_get()
    kr_l_temp_set(kr_l_read(job, 0))
    kr_l_write(job, 0, 0)
    kr_s_current_task_set(job)
    kr_l_context_enter(worker, job)
    temporary := kr_l_temp_trim()
    kr_s_current_task_set(0)
    kr_l_write(job, 0, temporary)
    kr_l_temp_set(mine)
    next := 0
    if !kr_l_is_windows() {
        kr_l_stack_pointer(job)
        next = kr_stack_leave(job)
    }
    unsafe {
        after[0] = next
    }
    return true
}

@safe extern fun kr_p_affinity_read(mask: ptr[u64]) -> int
@safe extern fun kr_p_affinity_set(mask: ptr[u64], bytes: int) -> bool
@safe extern fun kr_p_word_bytes() -> int

export fun kr_task_place_worker(creator: int) {
    if creator == 0 || kr_n_spawn_read(8, 0) != creator {return}
    allowed: u64[16]
    bytes := 0
    unsafe {bytes = kr_p_affinity_read(addr(allowed[0]))}
    cpu := creator - 1
    width := kr_p_word_bytes() * 8
    if bytes <= 0 || cpu >= bytes * 8 {return}
    other := allowed
    other[cpu / width] &= ~(u64(1) << (cpu % width))
    for index in 0..bytes / kr_p_word_bytes() {
        if other[index] != 0 {
            unsafe {if kr_p_affinity_set(addr(other[0]), bytes) {_ = kr_p_affinity_set(addr(allowed[0]), bytes)}}
            return
        }
    }
}

// Channel and select policy. Handles refer to native storage; the bridge
// implements only typed field access, atomics, byte copies and OS primitives.
@safe extern fun kr_c_word_mask() -> u64

@safe extern fun kr_c_word_bits() -> int

@safe extern fun kr_c_cursor(channel: int, send: bool) -> u64

@safe extern fun kr_c_cas_cursor(channel: int, send: bool, before, after: u64) -> bool

@safe extern fun kr_c_slots(channel: int) -> u64

@safe extern fun kr_c_capacity(channel: int) -> u64

@safe extern fun kr_c_mask(channel: int) -> u64

@safe extern fun kr_c_slot(channel: int, index: u64) -> int

@safe extern fun kr_c_sequence(slot: int) -> u64

@safe extern fun kr_c_publish(slot: int, sequence: u64)

@safe extern fun kr_c_copy_slot(channel, slot, value: int, send: bool)

@safe extern fun kr_c_q_read(queue, field: int) -> int

@safe extern fun kr_c_q_write(queue, field, value: int)

@safe extern fun kr_c_case_read(node, field: int) -> int

@safe extern fun kr_c_case_write(node, field, value: int)

@safe extern fun kr_c_claim(waiter, claim: int, competing: bool) -> bool

@safe extern fun kr_c_channel_read(channel, field: int) -> int

@safe extern fun kr_c_channel_mutex(channel: int) -> int

@safe extern fun kr_c_fence()

@safe extern fun kr_c_copy_value(channel, target, source: int)

@safe extern fun kr_c_thread_read(waiter, field: int) -> int

@safe extern fun kr_c_thread_write(waiter, field, value: int)

@safe extern fun kr_c_thread_event(waiter, operation: int)

@safe extern fun kr_c_waiter_task(waiter: int) -> int

@safe extern fun kr_c_channel_write(channel, field, value: int)

@safe extern fun kr_c_note_write(target, value: int)

@safe extern fun kr_c_wake_write(target, node: int)

@safe extern fun kr_c_timer_value() -> int

@safe extern fun kr_c_channel_header_size() -> u64

@safe extern fun kr_c_sequence_size() -> u64

@safe extern fun kr_c_channel_allocate(bytes: u64) -> int

@safe extern fun kr_c_channel_initialize(channel: int, size, stride, capacity, slots, mask: u64)

@safe extern fun kr_c_sequence_initialize(slot: int, sequence: u64)

@safe extern fun kr_c_ref_add(channel, delta: int) -> int

export fun kr_chan_new(size: u64, capacity, where: int) -> int {
    if capacity < 0 {
        kr_z_fail(where, 3)
    }
    maximum := u64(kr_c_word_mask())
    sequence_size := u64(kr_c_sequence_size())
    if size > maximum - sequence_size - 7 {
        kr_z_fail(where, 4)
    }
    stride := (sequence_size + size + 7) & ~u64(7)
    count := capacity < 2 ? u64(2) : u64(capacity)
    header_size := u64(kr_c_channel_header_size())
    if count > (maximum - header_size) / stride {
        kr_z_fail(where, 5)
    }
    channel := kr_c_channel_allocate(header_size + stride * count)
    mask := (count & (count - 1)) == 0 ? count - 1 : u64(0)
    kr_c_channel_initialize(channel, size, stride, u64(capacity), count, mask)
    index := u64(0)
    for index < count {
        kr_c_sequence_initialize(kr_c_slot(channel, index), index)
        index += 1
    }
    return channel
}

export fun kr_chan_ref(channel: int) -> int {
    if channel != 0 {
        _ = kr_c_ref_add(channel, 1)
    }
    return channel
}

export fun kr_chan_unref(channel: int) -> bool = kr_c_ref_add(channel, -1) == 0

// Timer channels have one byte and one slot. Closing the channel and its
// nonblocking timer delivery serialize under the same mutex.
export fun kr_chan_timer_send_bool(channel: int) -> bool {
    kr_mutex(channel, true)
    sent := !kr_chan_closed(channel) && kr_chan_ring_push(channel, kr_c_timer_value())
    kr_mutex(channel, false)
    if sent {
        kr_chan_notify(channel, true)
    }
    return sent
}

struct KrAttempt {
    code, note: i32
    wake: int
}

fun kr_word(value: u64) -> u64 = value & u64(kr_c_word_mask())

fun kr_difference(left, right: u64) -> int {
    bits := kr_word(left - right)
    return kr_c_word_bits() == 32 ? int((bits as u32) as i32) : bits as int
}

fun kr_mutex(channel: int, lock: bool) {
    mutex := kr_c_channel_mutex(channel)
    if lock {
        kr_mutex_mu_lock(mutex)
    } else {
        kr_mutex_mu_unlock(mutex)
    }
}

fun kr_slot(channel: int, position: u64) -> int {
    mask := u64(kr_c_mask(channel))
    index := mask != 0 ? position & mask : position % u64(kr_c_slots(channel))
    return kr_c_slot(channel, index)
}

export fun kr_chan_ring_push(channel, value: int) -> bool {
    position := u64(kr_c_cursor(channel, true))
    for {
        slot := kr_slot(channel, position)
        difference := kr_difference(u64(kr_c_sequence(slot)), position)
        if difference == 0 {
            capacity := u64(kr_c_capacity(channel))
            if capacity < u64(kr_c_slots(channel)) &&
            kr_word(position - u64(kr_c_cursor(channel, false))) >= capacity {
                return false
            }
            if kr_c_cas_cursor(channel, true, position, kr_word(position + 1)) {
                kr_c_copy_slot(channel, slot, value, true)
                kr_c_publish(slot, kr_word(position + 1))
                return true
            }
        } else if difference < 0 {
            return false
        }
        position = u64(kr_c_cursor(channel, true))
    }
}

export fun kr_chan_ring_pop(channel, value: int) -> bool {
    position := u64(kr_c_cursor(channel, false))
    for {
        slot := kr_slot(channel, position)
        difference := kr_difference(u64(kr_c_sequence(slot)), kr_word(position + 1))
        if difference == 0 {
            if kr_c_cas_cursor(channel, false, position, kr_word(position + 1)) {
                kr_c_copy_slot(channel, slot, value, false)
                kr_c_publish(slot, kr_word(position + u64(kr_c_slots(channel))))
                return true
            }
        } else if difference < 0 {
            return false
        }
        position = u64(kr_c_cursor(channel, false))
    }
}

export fun kr_chan_ring_ready(channel: int) -> bool {
    position := u64(kr_c_cursor(channel, false))
    return u64(kr_c_sequence(kr_slot(channel, position))) == kr_word(position + 1)
}

// Queue fields: head=0, tail=1, atomic count=2. Case fields: next=0,
// previous=1, queued=2, claim=3, waiter=4, task=5, value=6, ok=7, hand=8.
export fun kr_chan_q_push(queue, node: int) {
    tail := kr_c_q_read(queue, 1)
    kr_c_case_write(node, 0, 0)
    kr_c_case_write(node, 1, tail)
    if tail != 0 {
        kr_c_case_write(tail, 0, node)
    } else {
        kr_c_q_write(queue, 0, node)
    }
    kr_c_q_write(queue, 1, node)
    kr_c_case_write(node, 2, 1)
    kr_c_q_write(queue, 2, kr_c_q_read(queue, 3) + 1)
}

export fun kr_chan_q_del(queue, node: int) {
    if kr_c_case_read(node, 2) == 0 {
        return
    }
    previous := kr_c_case_read(node, 1)
    next := kr_c_case_read(node, 0)
    if previous != 0 {
        kr_c_case_write(previous, 0, next)
    } else {
        kr_c_q_write(queue, 0, next)
    }
    if next != 0 {
        kr_c_case_write(next, 1, previous)
    } else {
        kr_c_q_write(queue, 1, previous)
    }
    kr_c_case_write(node, 2, 0)
    kr_c_q_write(queue, 2, kr_c_q_read(queue, 3) - 1)
}

export fun kr_chan_q_take(queue, registering: int) -> int {
    for {
        node := kr_c_q_read(queue, 0)
        if node == 0 {
            return 0
        }
        claim := kr_c_case_read(node, 3)
        waiter := kr_c_case_read(node, 4)
        // Rechecking both directions of one rendezvous channel must never
        // match a select with itself. Its entries are last under the lock.
        if registering != 0 && claim > 0 && waiter == registering {
            return 0
        }
        kr_chan_q_del(queue, node)
        if claim < 0 {
            return node
        }
        if claim == 0 {
            _ = kr_c_claim(waiter, 1, false)
            return node
        }
        if kr_c_claim(waiter, claim, true) {
            return node
        }
    }
}

fun kr_case_wake(node: int) {
    if kr_c_case_read(node, 3) < 0 {
        kr_task_wake(kr_c_case_read(node, 5))
        return
    }
    waiter := kr_c_case_read(node, 4)
    job := kr_c_waiter_task(waiter)
    if job != 0 {
        kr_task_wake(job)
    } else {
        kr_c_thread_write(waiter, 0, 1)
        if kr_c_thread_read(waiter, 0) != 0 {
            kr_c_thread_event(waiter, 0)
            kr_c_thread_event(waiter, 1)
            kr_c_thread_event(waiter, 2)
        }
        kr_c_thread_write(waiter, 1, 1)
    }
}

// Channel fields: receive queue=0, send queue=1, atomic closed=2.
export fun kr_chan_notify(channel: int, receives: bool) {
    kr_c_fence()
    queue := kr_c_channel_read(channel, receives ? 0 : 1)
    if kr_c_q_read(queue, 2) == 0 {
        return
    }
    kr_mutex(channel, true)
    node := kr_chan_q_take(queue, 0)
    put := node != 0 && !receives && kr_c_channel_read(channel, 2) == 0 &&
    kr_chan_ring_push(channel, kr_c_case_read(node, 6))
    if put {
        kr_c_case_write(node, 7, 1)
        kr_c_case_write(node, 8, 1)
    }
    receiver := put ? kr_chan_q_take(kr_c_channel_read(channel, 0), 0) : 0
    kr_mutex(channel, false)
    if node != 0 {
        kr_case_wake(node)
    }
    if receiver != 0 {
        kr_case_wake(receiver)
    }
}

export fun kr_chan_hand(channel, value: int) -> bool {
    queue := kr_c_channel_read(channel, 0)
    if kr_c_q_read(queue, 2) == 0 {
        return false
    }
    kr_mutex(channel, true)
    node := !kr_chan_ring_ready(channel) ? kr_chan_q_take(queue, 0) : 0
    if node != 0 {
        kr_c_copy_value(channel, kr_c_case_read(node, 6), value)
        kr_c_case_write(node, 7, 1)
    }
    kr_mutex(channel, false)
    if node != 0 {
        kr_case_wake(node)
    }
    return node != 0
}

fun kr_go(channel, selection, registering: int) -> KrAttempt {
    send := kr_c_case_read(selection, 9) != 0
    value := kr_c_case_read(selection, 6)
    if u64(kr_c_capacity(channel)) == 0 && kr_c_channel_read(channel, 2) == 0 {
        queue := kr_c_channel_read(channel, send ? 0 : 1)
        node := kr_chan_q_take(queue, registering)
        if node != 0 {
            if send {
                kr_c_copy_value(channel, kr_c_case_read(node, 6), value)
                kr_c_case_write(node, 7, 1)
            } else {
                kr_c_copy_value(channel, value, kr_c_case_read(node, 6))
                kr_c_case_write(node, 7, 1)
                kr_c_case_write(node, 8, 1)
            }
            kr_c_case_write(selection, 7, 1)
            kr_c_case_write(selection, 8, 1)
            return KrAttempt{code: 1, note: 3, wake: node}
        }
        return KrAttempt{}
    }
    if send {
        if kr_c_channel_read(channel, 2) != 0 {
            return KrAttempt{code: -1}
        }
        if !kr_chan_ring_push(channel, value) {
            return KrAttempt{}
        }
        kr_c_case_write(selection, 7, 1)
        return KrAttempt{code: 1, note: 1}
    }
    if kr_chan_ring_pop(channel, value) {
        kr_c_case_write(selection, 7, 1)
        return KrAttempt{code: 1, note: 2}
    }
    if kr_c_channel_read(channel, 2) != 0 {
        // The final release can race with the failed first attempt; drain
        // again before reporting closed-and-empty, preserving sent values.
        got := kr_chan_ring_pop(channel, value)
        kr_c_case_write(selection, 7, got ? 1 : 0)
        return KrAttempt{code: 1, note: got ? 2 : 0}
    }
    return KrAttempt{}
}

export fun kr_chan_go(channel, selection, note, wake, registering: int) -> int {
    attempt := kr_go(channel, selection, registering)
    if attempt.note != 0 {
        kr_c_note_write(note, attempt.note)
    }
    if attempt.wake != 0 {
        kr_c_wake_write(wake, attempt.wake)
    }
    return attempt.code
}

export fun kr_chan_closed(channel: int) -> bool {
    if channel == 0 {
        kr_z_fail(0, 0)
    }
    return kr_c_channel_read(channel, 2) != 0
}

export fun kr_chan_close(channel: int) {
    if channel == 0 {
        kr_z_fail(0, 0)
    }
    all := 0
    kr_mutex(channel, true)
    kr_c_channel_write(channel, 2, 1)
    for {
        node := kr_chan_q_take(kr_c_channel_read(channel, 0), 0)
        if node == 0 {
            node = kr_chan_q_take(kr_c_channel_read(channel, 1), 0)
        }
        if node == 0 {
            break
        }
        kr_c_case_write(node, 0, all)
        all = node
    }
    kr_mutex(channel, false)
    for all != 0 {
        node := all
        all = kr_c_case_read(node, 0)
        kr_case_wake(node)
    }
}

// Channel probing and selection policy. Integer handles address native storage;
// all ordering, registration, retries and wake cleanup are expressed here.
@safe extern fun kr_z_case(cases, index: int) -> int

@safe extern fun kr_z_lock_get(locks, index: int) -> int

@safe extern fun kr_z_lock_set(locks, index, channel: int)

@safe extern fun kr_z_wait_read(wait, field: int) -> int

@safe extern fun kr_z_wait_write(wait, field, value: int)

@safe extern fun kr_z_many_waiter(wait: int) -> int

@safe extern fun kr_z_waiter_read(waiter: int) -> int

@safe extern fun kr_z_waiter_reset(waiter, task: int)

@safe extern fun kr_z_thread_reset(waiter, helper: int)

@safe extern fun kr_z_current() -> int

@safe extern fun kr_z_stepped(task: int) -> bool

@safe extern fun kr_z_locks_held() -> bool

@safe extern fun kr_z_parking(task: int)

@safe extern fun kr_z_thread_wait(waiter, where: int)

@safe extern fun kr_z_rotation(rotation: int) -> u32

@safe extern fun kr_z_size(kind: int) -> int

@safe extern fun kr_z_channel_size(channel: int) -> int

@safe extern fun kr_z_allocate(bytes: int) -> int

@safe extern fun kr_z_free(storage: int)

@safe extern fun kr_z_pool_get(bytes: int) -> int

@safe extern fun kr_z_pool_put(storage, bytes: int)

@safe extern fun kr_z_park_space(task, bytes: int) -> int

@safe extern fun kr_z_case_copy(target, source, value: int)

@safe extern fun kr_z_ch_lock(channel: int, lock: bool)

@safe extern fun kr_z_fail(where, reason: int)

@safe extern fun kr_z_select_stop(cases, count, rotation, where: int) -> int

fun kr_case_channel(selection: int) -> int = kr_c_case_read(selection, 10)

fun kr_case_send(selection: int) -> bool = kr_c_case_read(selection, 9) != 0

fun kr_case_ok(selection: int) -> bool = kr_c_case_read(selection, 7) != 0

fun kr_case_hand(selection: int) -> bool = kr_c_case_read(selection, 8) != 0

fun kr_case_value(selection: int) -> int = kr_c_case_read(selection, 6)

fun kr_case_queue(selection: int) -> int = kr_c_channel_read(kr_case_channel(selection), kr_case_send(selection) ? 1 : 0)

fun kr_selected(selection: int, handed: bool) {
    kr_c_case_write(selection, 7, 1)
    if handed {
        kr_c_case_write(selection, 8, 1)
    }
}

fun kr_select_notify(channel: int, note, wake: int) {
    if note == 3 {
        kr_case_wake(wake)
    }
    else if note != 0 {
        kr_chan_notify(channel, note == 1)
    }
}

export fun kr_select_first(rotation, count: int) -> int {
    if count <= 1 {
        return 0
    }
    return int(u32(kr_z_rotation(rotation))) % count
}

export fun kr_chan_has(channel: int) -> bool {
    if channel == 0 {
        kr_z_fail(0, 0)
    }
    kr_task_one_turn()
    if kr_c_capacity(channel) == 0 {
        return kr_c_q_read(kr_c_channel_read(channel, 1), 2) > 0 || kr_chan_closed(channel)
    }
    kr_z_ch_lock(channel, true)
    ready := kr_chan_ring_ready(channel) || kr_chan_closed(channel)
    kr_z_ch_lock(channel, false)
    return ready
}

export fun kr_chan_try_recv(channel, value, selection: int) -> bool {
    if channel == 0 {
        kr_z_fail(0, 0)
    }
    kr_task_one_turn()
    if kr_c_capacity(channel) == 0 {
        kr_mutex(channel, true)
        attempt := KrAttempt{}
        if !kr_chan_closed(channel) {
            attempt = kr_go(channel, selection, 0)
        }
        kr_mutex(channel, false)
        if attempt.note == 3 {
            kr_case_wake(attempt.wake)
        }
        return attempt.code > 0 && kr_case_ok(selection)
    }
    kr_z_ch_lock(channel, true)
    got := kr_chan_ring_pop(channel, value)
    kr_z_ch_lock(channel, false)
    if got {
        kr_chan_notify(channel, false)
    }
    return got
}

export fun kr_select_try(selection, where: int) -> bool {
    channel := kr_case_channel(selection)
    if kr_case_send(selection) && !kr_chan_closed(channel) && kr_chan_hand(channel, kr_case_value(selection)) {
        kr_selected(selection, true)
        return true
    }
    rendezvous := kr_c_capacity(channel) == 0
    if rendezvous {
        kr_mutex(channel, true)
    } else {
        kr_z_ch_lock(channel, true)
    }
    attempt := kr_go(channel, selection, 0)
    if rendezvous {
        kr_mutex(channel, false)
    } else {
        kr_z_ch_lock(channel, false)
    }
    if attempt.code < 0 {
        kr_z_fail(where, 1)
    }
    kr_select_notify(channel, attempt.note, attempt.wake)
    return attempt.code > 0
}

fun kr_unique_locks(cases, count, locks: int) -> int {
    unique := 0
    for index in 0..count {
        channel := kr_case_channel(kr_z_case(cases, index))
        at := unique
        for at > 0 && (kr_z_lock_get(locks, at - 1) as u64) > (channel as u64) {
            at -= 1
        }
        if at > 0 && kr_z_lock_get(locks, at - 1) == channel {
            continue
        }
        move := unique
        for move > at {
            kr_z_lock_set(locks, move, kr_z_lock_get(locks, move - 1))
            move -= 1
        }
        kr_z_lock_set(locks, at, channel)
        unique += 1
    }
    return unique
}

fun kr_select_locks(locks, count: int, lock: bool) {
    if lock {
        for index in 0..count {
            kr_mutex(kr_z_lock_get(locks, index), true)
        }
    } else {
        index := count
        for index > 0 {
            index -= 1
            kr_mutex(kr_z_lock_get(locks, index), false)
        }
    }
}

fun kr_select_unqueue(cases, registered, count, except: int, locked: bool) {
    for index in 0..count {
        if index == except {
            continue
        }
        selection := kr_z_case(cases, index)
        channel := kr_case_channel(selection)
        if !locked {
            kr_mutex(channel, true)
        }
        kr_chan_q_del(kr_case_queue(selection), kr_z_case(registered, index))
        if !locked {
            kr_mutex(channel, false)
        }
    }
}

fun kr_select_register(cases, registered, count, waiter: int) {
    for index in 0..count {
        selection := kr_z_case(registered, index)
        kr_c_case_write(selection, 7, 0)
        kr_c_case_write(selection, 4, waiter)
        kr_c_case_write(selection, 3, count == 1 ? 0 : index + 1)
        kr_chan_q_push(kr_case_queue(kr_z_case(cases, index)), selection)
    }
    kr_c_fence()
}

struct KrSelected {
    attempt: KrAttempt
    index: int
}

fun kr_select_attempt(cases, count, start, waiter: int) -> KrSelected {
    result := KrSelected{index: -1}
    for step in 0..count {
        index := (start + step) % count
        selection := kr_z_case(cases, index)
        result.index = index
        result.attempt = kr_go(kr_case_channel(selection), selection, waiter)
        if result.attempt.code != 0 {
            break
        }
    }
    return result
}

fun kr_wait_done(wait, count: int) {
    locks := kr_z_wait_read(wait, 1)
    if locks != 0 {
        kr_z_pool_put(locks, kr_z_size(2) * count)
    }
    kr_z_wait_write(wait, 1, 0)
    kr_z_wait_write(wait, 0, 0)
}

export fun kr_select_one_step(wait, selection: int, has_default: bool, where: int) -> int {
    channel := kr_case_channel(selection)
    phase := kr_z_wait_read(wait, 0)
    if phase == 0 {
        if channel == 0 {
            kr_z_fail(where, 0)
        }
        kr_c_case_write(selection, 7, 0)
        kr_c_case_write(selection, 8, 0)
        kr_task_one_turn()
    }
    if phase != 0 && kr_case_ok(selection) {
        kr_c_case_write(selection, 8, 1)
        kr_z_wait_write(wait, 0, 0)
        return 0
    }
    if kr_c_capacity(channel) != 0 || has_default || kr_z_locks_held() {
        if kr_select_try(selection, where) {
            if phase != 0 && kr_case_hand(selection) {
                kr_chan_notify(channel, !kr_case_send(selection))
            }
            kr_z_wait_write(wait, 0, 0)
            return 0
        }
        if has_default {
            return -1
        }
        if kr_z_locks_held() {
            kr_z_fail(where, 2)
        }
    }
    queue := kr_case_queue(selection)
    current := kr_z_current()
    kr_c_case_write(selection, 5, current)
    kr_c_case_write(selection, 3, -1)
    kr_mutex(channel, true)
    buffered := kr_c_capacity(channel) != 0
    if buffered {
        kr_chan_q_push(queue, selection)
        kr_c_fence()
    }
    attempt := kr_go(channel, selection, 0)
    if attempt.code == 0 {
        if !buffered {
            kr_chan_q_push(queue, selection)
        }
        kr_z_wait_write(wait, 0, 1)
        kr_z_parking(current)
        kr_mutex(channel, false)
        return -2
    }
    if buffered {
        kr_chan_q_del(queue, selection)
    }
    kr_mutex(channel, false)
    if attempt.code < 0 {
        kr_z_fail(where, 1)
    }
    kr_select_notify(channel, attempt.note, attempt.wake)
    kr_z_wait_write(wait, 0, 0)
    return 0
}

export fun kr_select_step(wait, cases, count: int, has_default: bool, rotation, where: int) -> int {
    if count == 0 {
        return -1
    }
    if count == 1 {
        return kr_select_one_step(wait, cases, has_default, where)
    }
    if kr_z_wait_read(wait, 0) == 0 {
        for index in 0..count {
            selection := kr_z_case(cases, index)
            if kr_case_channel(selection) == 0 {
                kr_z_fail(where, 0)
            }
            kr_c_case_write(selection, 7, 0)
            kr_c_case_write(selection, 8, 0)
        }
        kr_task_one_turn()
        kr_z_wait_write(wait, 1, 0)
        kr_z_wait_write(wait, 3, -1)
        kr_z_wait_write(wait, 4, kr_select_first(rotation, count))
    }
    start := kr_z_wait_read(wait, 4)
    for {
        locks := kr_z_wait_read(wait, 1)
        waiter := kr_z_many_waiter(wait)
        if kr_z_wait_read(wait, 0) == 1 {
            woken := kr_z_waiter_read(waiter) - 1
            kr_select_unqueue(cases, cases, count, woken, false)
            kr_z_wait_write(wait, 0, 2)
            selection := kr_z_case(cases, woken)
            if kr_case_ok(selection) {
                kr_c_case_write(selection, 8, 1)
                kr_wait_done(wait, count)
                return woken
            }
            kr_z_wait_write(wait, 3, woken)
        }
        woken := kr_z_wait_read(wait, 3)
        for step in 0..count {
            index := (start + step) % count
            selection := kr_z_case(cases, index)
            if kr_select_try(selection, where) {
                if woken >= 0 && (woken != index || kr_case_hand(selection)) {
                    previous := kr_z_case(cases, woken)
                    kr_chan_notify(kr_case_channel(previous), !kr_case_send(previous))
                }
                kr_wait_done(wait, count)
                return index
            }
        }
        if has_default {
            kr_wait_done(wait, count)
            return -1
        }
        if kr_z_locks_held() {
            kr_z_fail(where, 2)
        }
        if locks == 0 {
            locks = kr_z_pool_get(kr_z_size(2) * count)
            kr_z_wait_write(wait, 1, locks)
            kr_z_wait_write(wait, 2, kr_unique_locks(cases, count, locks))
        }
        unique := kr_z_wait_read(wait, 2)
        kr_z_waiter_reset(waiter, kr_z_current())
        kr_select_locks(locks, unique, true)
        kr_select_register(cases, cases, count, waiter)
        selected := kr_select_attempt(cases, count, start, waiter)
        if selected.attempt.code != 0 {
            kr_select_unqueue(cases, cases, count, -1, true)
        }
        kr_select_locks(locks, unique, false)
        if selected.attempt.code != 0 {
            if selected.attempt.code < 0 {
                kr_z_fail(where, 1)
            }
            kr_select_notify(kr_case_channel(kr_z_case(cases, selected.index)), selected.attempt.note, selected.attempt.wake)
            if woken >= 0 && woken != selected.index {
                previous := kr_z_case(cases, woken)
                kr_chan_notify(kr_case_channel(previous), !kr_case_send(previous))
            }
            kr_wait_done(wait, count)
            return selected.index
        }
        kr_z_wait_write(wait, 0, 1)
        if kr_task_park_step() {
            return -2
        }
    }
}

struct KrPark {
    storage, waiter, cases, locks, unique: int
    owned: bool
}

fun kr_align16(bytes: int) -> int = (bytes + 15) & ~15

fun kr_select_storage(cases, count: int) -> KrPark {
    at_cases := kr_align16(kr_z_size(0))
    at_locks := kr_align16(at_cases + kr_z_size(1) * count)
    at_values := kr_align16(at_locks + kr_z_size(2) * count)
    size := at_values
    for index in 0..count {
        size += kr_align16(kr_z_channel_size(kr_case_channel(kr_z_case(cases, index))))
    }
    current := kr_z_current()
    park := KrPark{}
    park.owned = current == 0 || kr_z_stepped(current)
    park.storage = park.owned ? kr_z_allocate(size) : kr_z_park_space(current, size)
    park.waiter = park.storage
    park.cases = park.storage + at_cases
    park.locks = park.storage + at_locks
    for index in 0..count {
        source := kr_z_case(cases, index)
        target := kr_z_case(park.cases, index)
        value := park.storage + at_values
        kr_z_case_copy(target, source, value)
        if kr_case_send(source) {
            kr_c_copy_value(kr_case_channel(source), value, kr_case_value(source))
        }
        at_values += kr_align16(kr_z_channel_size(kr_case_channel(source)))
    }
    park.unique = kr_unique_locks(cases, count, park.locks)
    return park
}

fun kr_select_release(park: &KrPark) {
    if park.owned {
        kr_z_free(park.storage)
    }
}

export fun kr_select_blocking(cases, count: int, has_default: bool, rotation, where: int) -> int {
    for index in 0..count {
        selection := kr_z_case(cases, index)
        if kr_case_channel(selection) == 0 {
            kr_z_fail(where, 0)
        }
        kr_c_case_write(selection, 7, 0)
    }
    kr_task_one_turn()
    start := kr_select_first(rotation, count)
    park := KrPark{}
    woken := -1
    for {
        for step in 0..count {
            index := (start + step) % count
            selection := kr_z_case(cases, index)
            if kr_select_try(selection, where) {
                if woken >= 0 && (woken != index || kr_case_hand(selection)) {
                    previous := kr_z_case(cases, woken)
                    kr_chan_notify(kr_case_channel(previous), !kr_case_send(previous))
                }
                kr_select_release(park)
                return index
            }
        }
        if has_default {
            return -1
        }
        if kr_z_locks_held() {
            kr_z_fail(where, 2)
        }
        if park.storage == 0 {
            park = kr_select_storage(cases, count)
        }
        current := kr_z_current()
        kr_z_waiter_reset(park.waiter, current)
        if current == 0 {
            kr_z_thread_reset(park.waiter, kr_task_helper())
        }
        kr_select_locks(park.locks, park.unique, true)
        kr_select_register(cases, park.cases, count, park.waiter)
        selected := kr_select_attempt(cases, count, start, park.waiter)
        if selected.attempt.code != 0 {
            kr_select_unqueue(cases, park.cases, count, -1, true)
        }
        kr_select_locks(park.locks, park.unique, false)
        if selected.attempt.code != 0 {
            if selected.attempt.code < 0 {
                kr_z_fail(where, 1)
            }
            kr_select_notify(kr_case_channel(kr_z_case(cases, selected.index)), selected.attempt.note, selected.attempt.wake)
            if woken >= 0 && woken != selected.index {
                previous := kr_z_case(cases, woken)
                kr_chan_notify(kr_case_channel(previous), !kr_case_send(previous))
            }
            kr_select_release(park)
            return selected.index
        }
        if current != 0 {
            kr_task_park()
        } else {
            kr_z_thread_wait(park.waiter, where)
        }
        woken = kr_z_waiter_read(park.waiter) - 1
        kr_select_unqueue(cases, park.cases, count, woken, false)
        selection := kr_z_case(park.cases, woken)
        if kr_case_ok(selection) {
            target := kr_z_case(cases, woken)
            if !kr_case_send(target) {
                kr_c_copy_value(kr_case_channel(target), kr_case_value(target), kr_case_value(selection))
            }
            kr_selected(target, true)
            kr_select_release(park)
            return woken
        }
    }
}

export fun kr_select(cases, count: int, has_default: bool, rotation, where: int) -> int {
    if !has_default {
        stopped := kr_z_select_stop(cases, count, rotation, where)
        if stopped != -4 {
            return stopped
        }
    }
    return kr_select_blocking(cases, count, has_default, rotation, where)
}

export fun kr_chan_send(channel, value, where, selection: int) -> bool {
    if channel == 0 {
        kr_z_fail(where, 0)
    }
    kr_task_one_turn()
    if !kr_chan_closed(channel) && kr_chan_hand(channel, value) {
        return true
    }
    kr_z_ch_lock(channel, true)
    went := !kr_chan_closed(channel) && kr_chan_ring_push(channel, value)
    kr_z_ch_lock(channel, false)
    if went {
        kr_chan_notify(channel, true)
        return true
    }
    _ = kr_select(selection, 1, false, 0, where)
    return kr_case_ok(selection)
}

export fun kr_chan_recv(channel, value, where, selection: int) -> bool {
    if channel == 0 {
        kr_z_fail(where, 0)
    }
    kr_task_one_turn()
    kr_z_ch_lock(channel, true)
    got := kr_chan_ring_pop(channel, value)
    kr_z_ch_lock(channel, false)
    if got {
        kr_chan_notify(channel, false)
        return true
    }
    _ = kr_select(selection, 1, false, 0, where)
    return kr_case_ok(selection)
}

// Task-group lifetime and cooperative cancellation policy.
// Native adapters expose raw storage, atomics, allocation and runtime ABI calls.
@safe extern fun kr_g_current() -> int

@safe extern fun kr_g_threaded() -> bool

@safe extern fun kr_g_stepped(job: int) -> bool

@safe extern fun kr_g_stacked(job: int) -> int

@safe extern fun kr_g_task_read(owner, field: int) -> int

@safe extern fun kr_g_task_write(owner, field, value: int)

@safe extern fun kr_g_read(group_id, field: int) -> int

@safe extern fun kr_g_write(group_id, field, value: int)

@safe extern fun kr_g_ref_add(group_id, delta: int) -> int

@safe extern fun kr_g_stop_claim(group_id: int) -> bool

@safe extern fun kr_g_deadline(group_id: int) -> f64

@safe extern fun kr_g_deadline_write(group_id: int, value: f64)

@safe extern fun kr_g_now() -> f64

@safe extern fun kr_g_alloc() -> int

@safe extern fun kr_g_free(group_id: int)

@safe extern fun kr_g_fail_memory()

@safe extern fun kr_g_fail_select()

@safe extern fun kr_g_channel_new() -> int

@safe extern fun kr_g_channel_closed(channel: int) -> bool

@safe extern fun kr_g_channel_close(channel: int)

@safe extern fun kr_g_channel_unref(channel: int) -> bool

@safe extern fun kr_g_channel_free(channel: int)

@safe extern fun kr_g_timer(seconds: f64, channel: int) -> int

@safe extern fun kr_g_timer_cancel(timer: int)

@safe extern fun kr_g_select_alloc(count: int) -> int

@safe extern fun kr_g_select_free(cases: int)

@safe extern fun kr_g_select_copy(destination, source, count: int)

@safe extern fun kr_g_select_case(cases, index, channel, junk: int)

@safe extern fun kr_g_select_result(destination, source, index: int)

@safe extern fun kr_g_select_wait(cases, count, rotation, location: int) -> int

@safe extern fun kr_g_channel_receive(channel, output, location: int) -> bool

export fun kr_group_owner(job: int) -> int {
    if job == 0 {
        return 0
    }
    if kr_g_threaded() {
        return kr_g_stepped(job) ? 0 : kr_g_stacked(job)
    }
    return job
}

export fun kr_group_task(job: int) -> int {
    owner := kr_group_owner(job)
    return owner != 0 ? kr_g_task_read(owner, 0) : 0
}

export fun kr_group_ref(group_id: int) -> int {
    if group_id != 0 {
        _ = kr_g_ref_add(group_id, 1)
    }
    return group_id
}

export fun kr_group_unref(group_id: int) {
    current := group_id
    for current != 0 && kr_g_ref_add(current, -1) == 0 {
        parent := kr_g_read(current, 0)
        timer := kr_g_read(current, 2)
        if timer != 0 {
            kr_g_timer_cancel(timer)
        }
        done := kr_g_read(current, 1)
        if kr_g_channel_unref(done) {
            kr_g_channel_free(done)
        }
        kr_g_free(current)
        current = parent
    }
}

export fun kr_group_new(timeout: f64) -> int {
    group_id := kr_g_alloc()
    if group_id == 0 {
        kr_g_fail_memory()
        return 0
    }
    kr_g_write(group_id, 3, 1)
    done := kr_g_channel_new()
    kr_g_write(group_id, 1, done)
    if timeout > 0.0 {
        kr_g_deadline_write(group_id, kr_g_now() + timeout)
        kr_g_write(group_id, 2, kr_g_timer(timeout, done))
    }
    parent := kr_group_ref(kr_group_task(kr_g_current()))
    kr_g_write(group_id, 0, parent)
    return group_id
}

export fun kr_group_stop(group_id: int) {
    if kr_g_stop_claim(group_id) {
        kr_g_channel_close(kr_g_read(group_id, 1))
    }
}

export fun kr_group_enter(group_id: int) {
    owner := kr_group_owner(kr_g_current())
    if owner != 0 {
        kr_g_task_write(owner, 0, group_id)
    }
}

export fun kr_group_leave() {
    owner := kr_group_owner(kr_g_current())
    if owner != 0 {
        kr_g_task_write(owner, 0, 0)
    }
}

export fun kr_group_stopping() -> bool {
    current := kr_group_task(kr_g_current())
    for current != 0 {
        if kr_g_read(current, 4) != 0 || kr_g_channel_closed(kr_g_read(current, 1)) {
            return true
        }
        deadline := kr_g_deadline(current)
        if deadline > 0.0 && kr_g_now() >= deadline {
            kr_group_stop(current)
            return true
        }
        current = kr_g_read(current, 0)
    }
    return false
}

export fun kr_group_select_stop(cases, count, rotation, location, stack_cases, junk: int) -> int {
    owner := kr_group_owner(kr_g_current())
    if owner == 0 || kr_g_task_read(owner, 0) == 0 || kr_g_task_read(owner, 1) != 0 {
        return -4
    }
    if count < 0 || count > 2147483639 {
        kr_g_fail_select()
        return -4
    }
    dones: int[8]
    size := 0
    current := kr_g_task_read(owner, 0)
    for current != 0 && size < 8 {
        dones[size] = kr_g_read(current, 1)
        size += 1
        current = kr_g_read(current, 0)
    }
    total := count + size
    all := total <= 9 ? stack_cases : kr_g_select_alloc(total)
    kr_g_select_copy(all, cases, count)
    for index in 0..size {
        kr_g_select_case(all, count + index, dones[index], junk)
    }
    selected := kr_g_select_wait(all, total, rotation, location)
    for index in 0..count {
        kr_g_select_result(cases, all, index)
    }
    if all != stack_cases {
        kr_g_select_free(all)
    }
    return selected >= count ? -3 : selected
}

export fun kr_group_receive_firm(channel, output, location: int) -> bool {
    owner := kr_group_owner(kr_g_current())
    if owner != 0 && kr_g_task_read(owner, 0) == 0 {
        owner = 0
    }
    if owner != 0 {
        kr_g_task_write(owner, 1, kr_g_task_read(owner, 1) + 1)
    }
    received := kr_g_channel_receive(channel, output, location)
    if owner != 0 {
        kr_g_task_write(owner, 1, kr_g_task_read(owner, 1) - 1)
    }
    return received
}

// Thread-side waits help run ready tasks before blocking on the helper condition.
// Atomics, native records and timed condition waits are provided by wait_adapter.c.
@safe extern fun kr_w_read(waiter, field: int) -> int

@safe extern fun kr_w_write(waiter, field, value: int)

@safe extern fun kr_w_worker_read(worker, field: int) -> bool

@safe extern fun kr_w_worker_write(worker, field: int, value: bool)

@safe extern fun kr_w_blocked() -> int

@safe extern fun kr_w_blocked_add(delta: int)

@safe extern fun kr_w_lock(worker: int)

@safe extern fun kr_w_unlock(worker: int)

@safe extern fun kr_w_timed_wait(worker, nanoseconds: int) -> bool

@safe extern fun kr_w_panic(where: int, initial: bool)

fun kr_wait_stalled(where: int) {
    kr_w_panic(where, false)
}

export fun kr_wait_thread_run(waiter, where: int) {
    stalled := kr_task_stalled(0, false)
    if stalled && kr_w_read(waiter, 0) == 0 {
        kr_w_panic(where, true)
    }
    worker := kr_w_read(waiter, 2)
    observation: KrObservation
    if kr_task_one_here() {
        for kr_w_read(waiter, 0) == 0 {
            job := kr_find(worker, *observation, 64)
            if job != 0 {
                kr_task_run_on(worker, job)
                continue
            }
            if kr_task_stalled(0, false) && kr_w_read(waiter, 0) == 0 {
                kr_wait_stalled(where)
            }
            kr_s_pause()
        }
        for kr_w_read(waiter, 1) == 0 {
            kr_s_pause()
        }
        return
    }
    spin := 0
    for spin < 4000 && kr_w_read(waiter, 0) == 0 {
        job := kr_task_any(worker, false) || (spin & 15) == 0 ? kr_find(worker, *observation, spin) : 0
        if job != 0 {
            kr_task_run_on(worker, job)
            // The native for loop's increment follows this reset.
            spin = 1
            continue
        }
        kr_s_pause()
        spin += 1
    }
    if kr_w_read(waiter, 0) == 0 {
        kr_w_blocked_add(1)
        mine: int[257]
        count := 0
        job := kr_s_next_exchange(worker, 0)
        if job != 0 {
            mine[count] = job
            count += 1
        }
        for count < 257 {
            job = kr_task_rq_get(worker)
            if job == 0 {
                break
            }
            mine[count] = job
            count += 1
        }
        if count != 0 {
            for i in 0..count - 1 {
                kr_s_task_write(mine[i], 0, mine[i + 1])
            }
            kr_s_task_write(mine[count - 1], 0, 0)
            kr_publish(mine[0], mine[count - 1])
            kr_task_wake_workers(true)
        }
        kr_w_lock(worker)
        kr_w_write(waiter, 0, 1)
        stuck := 0
        for kr_w_read(waiter, 0) == 0 {
            if kr_w_timed_wait(worker, 100000000) || kr_w_read(waiter, 0) != 0 {
                continue
            }
            stalled := kr_task_stalled(kr_w_blocked() - 1, false)
            stuck = stalled ? stuck + 1 : 0
            if stuck >= 2 {
                kr_w_unlock(worker)
                kr_wait_stalled(where)
            }
        }
        kr_w_unlock(worker)
        kr_w_blocked_add(-1)
    }
    for kr_w_read(waiter, 1) == 0 {
        kr_s_pause()
    }
}

export fun kr_wait_net_leave_driver(worker: int, previous: bool) {
    kr_w_worker_write(worker, 0, previous)
    if !previous && kr_w_worker_read(worker, 1) {
        kr_w_worker_write(worker, 1, false)
        job := kr_s_next_exchange(worker, 0)
        if job != 0 {
            kr_task_ready(0, job, false)
        }
    }
}

export fun kr_wait_thread(waiter, where: int) {
    worker := kr_w_read(waiter, 2)
    previous := kr_w_worker_read(worker, 0)
    kr_w_worker_write(worker, 0, true)
    kr_wait_thread_run(waiter, where)
    kr_wait_net_leave_driver(worker, previous)
}

// Shared mutex and read/write guard policy. OS locks and atomics stay native.
@safe extern fun kr_m_threaded() -> bool

@safe extern fun kr_m_current() -> int

@safe extern fun kr_m_tls() -> int

@safe extern fun kr_m_init(lock_id: int)

@safe extern fun kr_m_initial(lock_id, references, owner: int)

@safe extern fun kr_m_refs_add(lock_id, delta: int, release: bool) -> int

@safe extern fun kr_m_owner(lock_id: int) -> int

@safe extern fun kr_m_owner_write(lock_id, value: int)

@safe extern fun kr_m_acquire(lock_id: int)

@safe extern fun kr_m_release(lock_id: int)

@safe extern fun kr_m_destroy(lock_id: int)

@safe extern fun kr_m_locks_add(delta: int)

@safe extern fun kr_m_recursive(location: int)

@safe extern fun kr_m_rw_init(lock_id: int) -> int

@safe extern fun kr_m_rw_fail(operation, location: int)

@safe extern fun kr_m_rw_acquire(lock_id: int, read: bool) -> bool

@safe extern fun kr_m_rw_release(lock_id: int)

@safe extern fun kr_m_rw_destroy(lock_id: int)

@safe extern fun kr_m_guard_head() -> int

@safe extern fun kr_m_guard_head_write(guard_id: int)

@safe extern fun kr_m_guard_read(guard_id, field: int) -> int

@safe extern fun kr_m_guard_write(guard_id, field, value: int)

@safe extern fun kr_m_mu_futex_supported() -> bool

@safe extern fun kr_m_mu_load(mutex: int) -> int

@safe extern fun kr_m_mu_cas(mutex, before, after: int) -> bool

@safe extern fun kr_m_mu_add(mutex, delta: int, release: bool) -> int

@safe extern fun kr_m_mu_futex(mutex, expected: int, wake: bool)

@safe extern fun kr_m_mu_pthread(mutex, operation: int) -> bool

@safe extern fun kr_m_mu_cpus() -> int

@safe extern fun kr_m_mu_pause()

fun kr_mutex_mu_try(mutex: int) -> bool {
    state := kr_m_mu_load(mutex)
    return (state & 1) == 0 && kr_m_mu_cas(mutex, state, state | 1)
}

export fun kr_mutex_mu_lock(mutex: int) {
    if !kr_m_mu_futex_supported() {
        for _ in 0..8 {
            if kr_m_mu_cpus() <= 1 {
                break
            }
            if kr_m_mu_pthread(mutex, 0) {
                return
            }
            for _ in 0..30 {
                kr_m_mu_pause()
            }
        }
        _ = kr_m_mu_pthread(mutex, 1)
        return
    }
    if kr_m_mu_cas(mutex, 0, 1) {
        return
    }
    if kr_m_mu_cpus() > 1 {
        for _ in 0..4 {
            for _ in 0..50 {
                kr_m_mu_pause()
            }
            if kr_mutex_mu_try(mutex) {
                return
            }
        }
    }
    _ = kr_m_mu_add(mutex, 2, false)
    for {
        state := kr_m_mu_load(mutex)
        if (state & 1) == 0 {
            if kr_m_mu_cas(mutex, state, (state | 1) - 2) {
                return
            }
            continue
        }
        kr_m_mu_futex(mutex, state, false)
    }
}

export fun kr_mutex_mu_unlock(mutex: int) {
    if !kr_m_mu_futex_supported() {
        _ = kr_m_mu_pthread(mutex, 2)
        return
    }
    if kr_m_mu_add(mutex, -1, true) > 1 {
        kr_m_mu_futex(mutex, 1, true)
    }
}

export fun kr_mutex_init(lock_id: int) {
    kr_m_init(lock_id)
    kr_m_initial(lock_id, 1, 0)
}

export fun kr_mutex_ref(lock_id: int) {
    _ = kr_m_refs_add(lock_id, 1, false)
}

export fun kr_mutex_unref(lock_id: int) -> bool = kr_m_refs_add(lock_id, -1, true) == 0

export fun kr_mutex_self(lock_id: int) -> int {
    current := kr_m_current()
    if current != 0 {
        return current
    }
    return kr_m_threaded() ? kr_m_tls() : lock_id
}

export fun kr_mutex_held(lock_id: int) -> bool = kr_m_owner(lock_id) == kr_mutex_self(lock_id)

export fun kr_mutex_enter(lock_id, location: int) {
    me := kr_mutex_self(lock_id)
    if kr_mutex_held(lock_id) {
        kr_m_recursive(location)
        return
    }
    kr_m_acquire(lock_id)
    kr_m_owner_write(lock_id, me)
    kr_m_locks_add(1)
}

export fun kr_mutex_leave(lock_id: int) {
    kr_m_owner_write(lock_id, 0)
    kr_m_locks_add(-1)
    kr_m_release(lock_id)
}

export fun kr_mutex_free(lock_id: int) {
    kr_m_destroy(lock_id)
}

export fun kr_mutex_rw_init(lock_id: int) {
    if !kr_m_threaded() {
        kr_mutex_init(lock_id)
        return
    }
    status := kr_m_rw_init(lock_id)
    if status != 0 {
        kr_m_rw_fail(status, 0)
    }
}

export fun kr_mutex_rw_held(lock_id: int) -> bool {
    if !kr_m_threaded() {
        return kr_mutex_held(lock_id)
    }
    guard_id := kr_m_guard_head()
    for guard_id != 0 {
        if kr_m_guard_read(guard_id, 0) == lock_id {
            return true
        }
        guard_id = kr_m_guard_read(guard_id, 1)
    }
    return false
}

export fun kr_mutex_rw_enter(lock_id, guard_id: int, read: bool, location: int) {
    if !kr_m_threaded() {
        kr_mutex_enter(lock_id, location)
        return
    }
    if kr_mutex_rw_held(lock_id) {
        kr_m_recursive(location)
        return
    }
    if !kr_m_rw_acquire(lock_id, read) {
        kr_m_rw_fail(3, location)
        return
    }
    kr_m_guard_write(guard_id, 0, lock_id)
    kr_m_guard_write(guard_id, 1, kr_m_guard_head())
    kr_m_guard_head_write(guard_id)
    kr_m_locks_add(1)
}

export fun kr_mutex_rw_leave(lock_id, guard_id: int) {
    if !kr_m_threaded() {
        kr_mutex_leave(lock_id)
        return
    }
    kr_m_guard_head_write(kr_m_guard_read(guard_id, 1))
    kr_m_locks_add(-1)
    kr_m_rw_release(lock_id)
}

export fun kr_mutex_rw_free(lock_id: int) {
    if !kr_m_threaded() {
        kr_mutex_free(lock_id)
        return
    }
    kr_m_rw_destroy(lock_id)
}

