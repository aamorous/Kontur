@safe extern fun kc_ep_new_list(kind: int) -> int

@safe extern fun kc_ep_free_list(kind, node: int)

@safe extern fun kc_ep_type_cleanup(type_id: int) -> int

@safe extern fun kc_ep_type_cached(type_id: int, known: bool)

@safe extern fun kc_ep_parallel(procedure, position: int)

fun kc_cleanup_targets(type_id, visited, output: int) {
    work: list[int] = {type_id}
    seen: map[int, bool]
    for index in 0..kc_ep_read(6, visited, 0) {
        seen[kc_ep_item(6, visited, index)] = true
    }
    for {
        current := work.pop() or break
        if current == 0 || kc_tc_type(current, 12) == 0 || kc_tc_type(current, 17) != 0 || kc_tc_type(current, 27) != 0 {
            continue
        }
        drop := kc_tc_type(current, 26)
        element := kc_tc_type(current, 1)
        key := kc_tc_type(current, 2)
        fields := kc_tc_type(current, 23)
        cases := kc_tc_type(current, 19)
        if drop == 0 && element == 0 && key == 0 && fields == 0 && cases == 0 {
            continue
        }
        if kc_ep_read(5, current, 0) != 0 {
            cache := kc_ep_type_cleanup(current)
            for index in 0..kc_ep_read(2, cache, 0) {
                kc_effect_target_add(output, kc_ep_item(2, cache, index))
            }
            continue
        }
        if seen.get(current) or false {
            continue
        }
        seen[current] = true
        kc_ep_append(6, visited, current)
        kc_effect_target_add(output, drop)
        for cases > 0 {
            cases -= 1
            work.push(kc_tc_item(6, current, cases))
        }
        for fields > 0 {
            fields -= 1
            work.push(kc_tc_field(current, fields, 0))
        }
        work.push(key)
        work.push(element)
    }
}

fun kc_connect_cleanup_calls() {
    visited := kc_ep_new_list(6)
    cached: list[int]
    for index in 0..kc_ep_read(7, 0, 0) {
        use := kc_ep_item(7, 0, index)
        owner := kc_ep_read(8, use, 0)
        type_id := kc_ep_read(8, use, 1)
        cleanup := kc_ep_type_cleanup(type_id)
        if kc_ep_read(5, type_id, 0) == 0 {
            kc_ep_resize(6, visited, 0)
            kc_cleanup_targets(type_id, visited, cleanup)
            kc_ep_type_cached(type_id, true)
            cached.push(type_id)
        }
        for target in 0..kc_ep_read(2, cleanup, 0) {
            drop := kc_ep_item(2, cleanup, target)
            if drop == owner {
                continue
            }
            // The raw procedure vector pointer carries no call-graph policy.
            kc_effect_target_add(kc_ep_read(4, owner, 1), drop)
            if kc_ep_read(8, use, 2) != 0 {
                kc_ep_parallel(drop, kc_ep_read(8, use, 3))
            }
        }
    }
    for type_id in &cached {
        kc_ep_type_cached(type_id, false)
        kc_ep_free_list(2, kc_ep_type_cleanup(type_id))
    }
    kc_ep_free_list(6, visited)
    kc_ep_free_list(7, 0)
}

