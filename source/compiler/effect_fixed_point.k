@safe extern fun kc_ep_mutation_context(text: int)

@safe extern fun kc_ep_cur_statement(statement: int)

fun ep_effect_paths(procedure: int) -> int = kc_ep_read(11, procedure, 4)

fun ep_new_path() -> int = kc_bf_root_path(0)

// Source vectors grow monotonically during this fixed point. Keep their
// deterministic insertion order (also used by error and loan diagnostics)
// while avoiding a full scan per edge on shared mutable renderer state.
struct EpSourceIndex {
    members: map[int, bool]
    consumed: map[int, int]
}

struct EpSources {
    by_symbol: map[int, int]
    rows: list[EpSourceIndex]
}

fun ep_source_row(cache: *EpSources, symbol: int) -> int {
    if row := cache.by_symbol.get(symbol) {
        return row
    }
    row := cache.rows.len
    cache.rows.push({})
    cache.by_symbol[symbol] = row
    return row
}

fun ep_include_source(cache: *EpSources, symbol, expression: int) -> bool {
    if symbol == 0 || expression == 0 {
        return false
    }
    count := kc_ep_read(3, symbol, 0)
    if count < 24 {
        return kc_effect_add_source(symbol, expression)
    }
    row := ep_source_row(*cache, symbol)
    members := *cache.rows[row].members
    if members.len == 0 {
        for i in 0..count {
            members[kc_ep_item(3, symbol, i)] = true
        }
    }
    if members.has(expression) {
        return false
    }
    members[expression] = true
    kc_ep_source_append(symbol, expression)
    return true
}

fun ep_merge_sources(cache: *EpSources, root, parameter: int) -> bool {
    if root == 0 || root == parameter {
        return false
    }
    count := kc_ep_read(3, parameter, 0)
    if count == 0 {
        return false
    }
    row := ep_source_row(*cache, root)
    start := cache.rows[row].consumed.get(parameter) or 0
    if start == count {
        return false
    }
    changed := false
    for i in start..count {
        if ep_include_source(*cache, root, kc_ep_item(3, parameter, i)) {
            changed = true
        }
    }
    cache.rows[row].consumed[parameter] = count
    return changed
}

// Callee resolution is stable once the source fixed point is reached.
// Paths can shorten and subsume longer paths. Record a revision, not a
// cursor into that vector. Revisit a recursive edge on the next sweep
// whenever processing it changed the callee itself.
struct EpWriteEdge {
    procedure, expression, target, observed: int
}

fun ep_propagate_writes() {
    edges: list[EpWriteEdge]
    for index in 0..kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        for call_index in 0..loan_tables[borrow_table(procedure)].calls.len {
            expression := loan_tables[borrow_table(procedure)].calls[call_index].expression
            if kc_effect_unknown_call(expression) {
                edges.push({procedure, expression, 0, -1})
            }
            for target in &ep_callees(expression, true) {
                edges.push({procedure, expression, target, -1})
            }
        }
    }
    revisions: map[int, int]
    changed := true
    for changed {
        changed = false
        for edge in *edges {
            rev := revisions.get(edge.target) or 0
            if rev == edge.observed {
                continue
            }
            edge.observed = rev
            out := ep_effect_paths(edge.procedure)
            more := false
            if edge.target == 0 {
                opaque := kc_ep_new_list(1)
                kc_effect_unknown_arguments(edge.expression, opaque)
                for i in 0..kc_ep_read(1, opaque, 0) {
                    path := kc_ep_item(1, opaque, i)
                    if kc_effect_exported_path(edge.procedure, path) && kc_effect_add_path(out, path) {
                        more = true
                    }
                }
                kc_ep_free_list(1, opaque)
            } else {
                paths := ep_effect_paths(edge.target)
                source := 0
                for source < kc_ep_read(1, paths, 0) {
                    path := ep_new_path()
                    if kc_effect_call_path(edge.target, edge.expression, kc_ep_item(1, paths, source), path) && kc_effect_exported_path(edge.procedure, path) && kc_effect_add_path(out, path) {
                        more = true
                    }
                    source += 1
                }
            }
            if more {
                previous := revisions.get(edge.procedure) or 0
                revisions[edge.procedure] = previous + 1
                changed = true
            }
        }
    }
}

fun kc_check_call_effects() {
    ep_memo = {}
    kc_connect_cleanup_calls()
    for index in 0..kc_sp_count(12, 0) {
        value := kc_sp_item(10, 0, index)
        _ = kc_effect_add_source(kc_ep_read(14, value, 0), kc_ep_read(14, value, 1))
    }
    index := 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        kc_effect_sources_statement(kc_tc_proc(procedure, 17))
        if borrow_table(procedure) != 0 {
            for mutation in 0..loan_tables[borrow_table(procedure)].mutations.len {
                path := ep_new_path()
                kc_ep_path_copy(path, loan_tables[borrow_table(procedure)].mutations[mutation].path)
                kc_ep_path_clear_via(path)
                if kc_effect_exported_path(procedure, path) {
                    _ = kc_effect_add_path(ep_effect_paths(procedure), path)
                }
            }
        }
        index += 1
    }
    sources: EpSources
    changed := true
    for changed {
        changed = false
        index = 0
        for index < kc_sp_count(11, 0) {
            procedure := kc_sp_item(9, 0, index)
            for call_index in 0..loan_tables[borrow_table(procedure)].calls.len {
                expression := loan_tables[borrow_table(procedure)].calls[call_index].expression
                targets := ep_callees(expression, false)
                for target in &targets {
                    for parameter_index in 0..kc_tc_proc(target, 6) {
                        if parameter_index >= kc_tc_expr(expression, 37) {
                            break
                        }
                        parameter := kc_tc_item(4, target, parameter_index)
                        argument := kc_tc_item(1, expression, parameter_index)
                        if ep_include_source(*sources, parameter, argument) {
                            changed = true
                        }
                        if parameter == 0 || argument == 0 || kc_tc_parameter(target, parameter_index, 1) != 1 {
                            continue
                        }
                        place := ast_address_of(argument) ? kc_tc_expr(argument, 3) : argument
                        path := vc_place(place)
                        if path == 0 {
                            continue
                        }
                        if ep_merge_sources(*sources, kc_ep_read(0, path, 0), parameter) {
                            changed = true
                        }
                    }
                }
            }
            index += 1
        }
    }
    ep_memo.frozen = true
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        kept := 0
        for target in 0..kc_ep_read(4, procedure, 0) {
            callee := kc_ep_item(4, procedure, target)
            if kc_tc_proc(callee, 4) != 0 {
                kc_ep_store(4, procedure, kept, callee)
                kept += 1
            }
        }
        kc_ep_resize(4, procedure, kept)
        for call_index in 0..loan_tables[borrow_table(procedure)].calls.len {
            site := loan_tables[borrow_table(procedure)].calls[call_index]
            expression := site.expression
            targets := ep_callees(expression, true)
            for target in &targets {
                kc_effect_target_add(kc_ep_read(4, procedure, 1), target)
                if site.parallel && tc_call_kind(expression) == CallKind.ProcValue {
                    kc_ep_parallel(target, ast_expression_at(expression))
                }
            }
        }
        index += 1
    }
    ep_propagate_writes()
    kc_check_script_bindings()
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        index += 1
        if borrow_table(procedure) == 0 {
            continue
        }
        ob_set(8, procedure)
        loan_frame = borrow_table(procedure)
        for call_index in 0..loan_tables[loan_frame].calls.len {
            site := loan_tables[loan_frame].calls[call_index]
            expression := site.expression
            kc_check_lock_call(site)
            borrow_set_site(site)
            targets := ep_callees(expression, true)
            for parameter_effect in 0..2 {
                writes := kc_ep_new_list(1)
                if parameter_effect != 0 {
                    kc_effect_unknown_arguments(expression, writes)
                }
                for target in &targets {
                    for source_index in 0..kc_ep_read(1, ep_effect_paths(target), 0) {
                        source := kc_ep_item(1, ep_effect_paths(target), source_index)
                        parameter := TcSymbolKind(kc_tc_symbol(kc_ep_read(0, source, 0), 0)) != TcSymbolKind.Global
                        path := ep_new_path()
                        if parameter == (parameter_effect != 0) && kc_effect_call_path(target, expression, source, path) {
                            _ = kc_effect_add_path(writes, path)
                        }
                    }
                }
                for write in 0..kc_ep_read(1, writes, 0) {
                    path := kc_ep_item(1, writes, write)
                    via := kc_ep_read(0, path, 0) == loan_temp ? tc_native_text(tc_expr_name(kc_tc_expr(expression, 3))) : 0
                    kc_ep_mutation_context(via)
                    mutation := kc_note_path_mutation(path, ast_expression_at(expression))
                    statement := site.statement
                    order := parameter_effect != 0 && site.mutation_order != 0 ? site.mutation_order : site.order
                    loan_tables[loan_frame].mutations[mutation].statement = statement
                    loan_tables[loan_frame].mutations[mutation].order = order
                    loan_tables[loan_frame].mutations[mutation].deferred = site.deferred
                    loan_tables[loan_frame].mutations[mutation].defer_id = site.defer_id
                    if site.defer_id != 0 {
                        block := kc_sc_defer(site.defer_id, 1)
                        if block != 0 && kc_ep_read(15, block, 0) != 0 {
                            loan_tables[loan_frame].mutations[mutation].position = kc_ep_read(15, block, 1)
                        }
                    }
                    reads := kc_ep_new_list(14)
                    callee := kc_tc_expr(expression, 7)
                    for parameter in 0..kc_tc_proc(callee, 6) {
                        if parameter >= kc_tc_expr(expression, 37) {
                            break
                        }
                        mode := kc_tc_parameter(callee, parameter, 1)
                        is_arena := kc_tc_type(kc_tc_parameter(callee, parameter, 0), 29) != 0
                        argument := kc_tc_item(1, expression, parameter)
                        if (mode == 0 || is_arena || (parameter_effect == 0 && mode == 1)) && argument != 0 {
                            kc_ep_append(14, reads, argument)
                        }
                    }
                    kc_ep_cur_statement(statement)
                    kc_check_call_read_path(expression, tc_expr_name(kc_tc_expr(expression, 3)), path, reads, 0, parameter_effect != 0)
                    kc_ep_free_list(14, reads)
                }
                kc_ep_free_list(1, writes)
            }
        }
        kc_ep_mutation_context(0)
        loan_tables[loan_frame].guards.clear()
        kc_borrow_end()
    }
    ob_set(8, 0)
    // All effect and liveness passes have consumed their snapshots.
    ep_memo = {}
    borrow_reset(loan_temp)
}

