// Paths and callback targets use native arena records; all traversal and
// convergence rules live here. Native vector writes only publish chosen facts.
@safe extern fun kc_ep_read(kind, node, field: int) -> int

@safe extern fun kc_ep_item(kind, node, index: int) -> int

@safe extern fun kc_ep_resize(kind, node, count: int)

@safe extern fun kc_ep_store(kind, node, index, value: int)

@safe extern fun kc_ep_append(kind, node, value: int)

@safe extern fun kc_ep_path_copy(output, source: int)

@safe extern fun kc_ep_path_clear_via(path: int)

@safe extern fun kc_ep_path_append(path, text: int)

@safe extern fun kc_ep_proc_type(procedure: int) -> int

struct EpWork {
    node: int
    statement: bool
}

fun kc_effect_path_prefix(first, second: int) -> bool {
    count := kc_ep_read(0, first, 1)
    if kc_ep_read(0, first, 0) != kc_ep_read(0, second, 0) || count > kc_ep_read(0, second, 1) {
        return false
    }
    for index in 0..count {
        if !kc_bf_text_equal(kc_ep_item(0, first, index), kc_ep_item(0, second, index)) {
            return false
        }
    }
    return true
}

fun kc_effect_add_path(paths, path: int) -> bool {
    if kc_ep_read(0, path, 1) > 32 {
        kc_ep_resize(0, path, 0)
    }
    count := kc_ep_read(1, paths, 0)
    for index in 0..count {
        if kc_effect_path_prefix(kc_ep_item(1, paths, index), path) {
            return false
        }
    }
    kept := 0
    for index in 0..count {
        candidate := kc_ep_item(1, paths, index)
        if !kc_effect_path_prefix(path, candidate) {
            kc_ep_store(1, paths, kept, candidate)
            kept += 1
        }
    }
    kc_ep_resize(1, paths, kept)
    kc_ep_append(1, paths, path)
    return true
}

fun kc_effect_exported_path(procedure, path: int) -> bool {
    root := kc_ep_read(0, path, 0)
    if TcSymbolKind(kc_tc_symbol(root, 0)) == TcSymbolKind.Global {
        return true
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        if kc_tc_item(4, procedure, index) == root && kc_tc_parameter(procedure, index, 1) == 1 {
            return true
        }
    }
    return false
}

fun kc_effect_call_path(procedure, call, path, output: int) -> bool {
    root := kc_ep_read(0, path, 0)
    if TcSymbolKind(kc_tc_symbol(root, 0)) == TcSymbolKind.Global {
        kc_ep_path_copy(output, path)
        kc_ep_path_clear_via(output)
        return true
    }
    count := kc_tc_proc(procedure, 6)
    arguments := kc_tc_expr(call, 37)
    for index in 0..count {
        if index >= arguments {
            break
        }
        if kc_tc_item(4, procedure, index) != root || kc_tc_parameter(procedure, index, 1) != 1 {
            continue
        }
        argument := kc_tc_item(1, call, index)
        mapped := argument != 0 ? vc_place(argument) : 0
        if mapped == 0 {
            return false
        }
        kc_ep_path_copy(output, mapped)
        for part in 0..kc_ep_read(0, path, 1) {
            kc_ep_path_append(output, kc_ep_item(0, path, part))
        }
        return true
    }
    return false
}

fun ep_target(targets: *list[int], procedure: int) {
    if procedure == 0 || (kc_tc_proc(procedure, 12) != 0 && kc_tc_proc(procedure, 1) == 0) {
        return
    }
    for previous in &targets {
        if previous == procedure {
            return
        }
    }
    targets.push(procedure)
}

fun kc_effect_target_add(output, procedure: int) {
    if procedure == 0 || (kc_tc_proc(procedure, 12) != 0 && kc_tc_proc(procedure, 1) == 0) {
        return
    }
    for index in 0..kc_ep_read(2, output, 0) {
        if kc_ep_item(2, output, index) == procedure {
            return
        }
    }
    kc_ep_append(2, output, procedure)
}

fun kc_effect_has_callback(type_id, depth: int) -> bool {
    if type_id == 0 || depth > 32 {
        return true
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Procedure || kind == TcTypeKind.Pointer {
        return true
    }
    element := kc_tc_type(type_id, 1)
    if element != 0 && kc_effect_has_callback(element, depth + 1) {
        return true
    }
    key := kc_tc_type(type_id, 2)
    if key != 0 && kc_effect_has_callback(key, depth + 1) {
        return true
    }
    for index in 0..kc_tc_type(type_id, 23) {
        if kc_effect_has_callback(kc_tc_field(type_id, index, 0), depth + 1) {
            return true
        }
    }
    for index in 0..kc_tc_type(type_id, 19) {
        if kc_effect_has_callback(kc_tc_item(6, type_id, index), depth + 1) {
            return true
        }
    }
    return false
}

// Arenas and type handles are local to this check. Callback containment
// depends only on the completed type graph. Cache whole queries, never a
// recursive subquery whose answer might depend on the depth cutoff.
struct EpResolution {
    known: bool
    targets: list[int]
}

struct EpMemo {
    callbacks: map[int, bool]
    frozen: bool
    indices: map[int, int]
    results: list[EpResolution]
    stored: int
}

ep_memo: EpMemo

fun ep_carries_callback(type_id: int) -> bool {
    if type_id == 0 {
        return true
    }
    if value := ep_memo.callbacks.get(type_id) {
        return value
    }
    value := kc_effect_has_callback(type_id, 0)
    ep_memo.callbacks[type_id] = value
    return value
}

// The graph of value sources grows during the first fixed point. Only
// reuse resolutions once that graph is immutable. Cache the unfiltered
// targets so each use still applies its own signature and fallback rules.
fun ep_targets(expression: int, targets: *list[int]) -> bool {
    if !ep_memo.frozen || expression == 0 || targets.len != 0 {
        return ep_walk(expression, *targets)
    }
    if index := ep_memo.indices.get(expression) {
        for target in &ep_memo.results[index].targets {
            targets.push(target)
        }
        return ep_memo.results[index].known
    }
    known := ep_walk(expression, *targets)
    if ep_memo.stored + targets.len < 65536 {
        ep_memo.indices[expression] = ep_memo.results.len
        ep_memo.stored += targets.len + 1
        copy: list[int]
        for target in &targets {
            copy.push(target)
        }
        ep_memo.results.push({known, copy.take()})
    }
    return known
}

fun ep_walk(expression: int, targets: *list[int]) -> bool {
    work: list[EpWork] = {{node: expression}}
    seen, expanded: map[int, bool]
    known := true
    for {
        current := work.pop() or break
        node := current.node
        if node == 0 {
            continue
        }
        if current.statement {
            // Push children in reverse of the native depth-first visitation.
            index := kc_sc_statement(node, 19)
            for index > 0 {
                index -= 1
                clause := kc_sc_item(2, node, index)
                child := kc_sc_count(2, clause)
                for child > 0 {
                    child -= 1
                    work.push({node: kc_sc_item(4, clause, child), statement: true})
                }
            }
            work.push({node: kc_sc_statement(node, 2), statement: true})
            work.push({node: kc_sc_statement(node, 4), statement: true})
            work.push({node: kc_sc_statement(node, 3), statement: true})
            index = kc_sc_statement(node, 18)
            for index > 0 {
                index -= 1
                work.push({node: kc_sc_item(1, node, index), statement: true})
            }
            index = kc_sc_statement(node, 9)
            for index > 0 {
                index -= 1
                work.push({node: kc_sc_item(0, node, index)})
            }
            continue
        }
        if seen.get(node) or false {
            continue
        }
        type_id := kc_tc_expr(node, 2)
        if !ep_carries_callback(type_id) {
            continue
        }
        seen[node] = true
        kind := tc_expr_kind(node)
        symbol := kc_tc_expr(node, 8)
        callee := kc_tc_expr(node, 7)
        if kind == ExprKind.Procedure || (kind == ExprKind.Ident && symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Procedure) {
            ep_target(*targets, callee)
        } else if kind == ExprKind.Ident && symbol != 0 {
            count := kc_ep_read(3, symbol, 0)
            if count == 0 {
                known = false
            } else if count > 1 {
                // Many distinct identifiers refer to the same symbol.
                // Its ordered source list cannot change during one walk.
                if expanded.has(symbol) {
                    continue
                }
                expanded[symbol] = true
            }
            for count > 0 {
                count -= 1
                work.push({node: kc_ep_item(3, symbol, count)})
            }
        } else if kind == ExprKind.Call && callee != 0 {
            if tc_call_kind(node) == CallKind.Convert && kc_tc_expr(node, 12) != 0 {
                work.push({node: kc_tc_item(0, node, 0)})
            } else {
                body := kc_tc_proc(callee, 17)
                if body == 0 {
                    known = false
                } else {
                    work.push({node: body, statement: true})
                }
            }
        } else if kind == ExprKind.Field || kind == ExprKind.Index {
            work.push({node: kc_tc_expr(node, 3)})
        } else {
            count := kc_tc_expr(node, 12)
            for count > 0 {
                count -= 1
                work.push({node: kc_tc_item(0, node, count)})
            }
            work.push({node: kc_tc_expr(node, 4)})
            work.push({node: kc_tc_expr(node, 3)})
        }
    }
    return known
}

fun ep_callees(expression: int, fallback: bool) -> list[int] {
    targets: list[int]
    if tc_call_kind(expression) == CallKind.Proc {
        ep_target(*targets, kc_tc_expr(expression, 7))
        return targets
    }
    left := kc_tc_expr(expression, 3)
    known := ep_targets(left, *targets)
    type_id := kc_tc_expr(left, 2)
    if type_id != 0 && tc_kind(type_id) == TcTypeKind.Procedure {
        compatible: list[int]
        for target in &targets {
            if tc_proc_compatible(type_id, kc_ep_proc_type(target)) {
                compatible.push(target)
            }
        }
        targets = compatible.take()
        if fallback && (!known || targets.len == 0) {
            signature := kc_tc_type(type_id, 15)
            for index in 0..kc_ep_read(4, signature, 0) {
                ep_target(*targets, kc_ep_item(4, signature, index))
            }
        }
    }
    return targets
}

fun kc_effect_unknown_call(expression: int) -> bool {
    if tc_call_kind(expression) == CallKind.Proc {
        return false
    }
    targets: list[int]
    known := ep_targets(kc_tc_expr(expression, 3), *targets)
    return !known || targets.len == 0
}

fun kc_effect_unknown_arguments(expression, paths: int) {
    callee := kc_tc_expr(expression, 7)
    if callee == 0 || !kc_effect_unknown_call(expression) {
        return
    }
    for index in 0..kc_tc_proc(callee, 6) {
        if index >= kc_tc_expr(expression, 37) {
            break
        }
        argument := kc_tc_item(1, expression, index)
        if kc_tc_parameter(callee, index, 1) == 1 && argument != 0 {
            path := vc_place(argument)
            if path != 0 {
                _ = kc_effect_add_path(paths, path)
            }
        }
    }
}

