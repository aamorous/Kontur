@safe extern fun kc_ob_read(kind, node, field: int) -> int

@safe extern fun kc_ob_write(kind, node, field, value: int)

@safe extern fun kc_ob_list(kind, node: int) -> int

@safe extern fun kc_ob_count(node: int) -> int

@safe extern fun kc_ob_item(kind, node, index: int) -> int

@safe extern fun kc_ob_scope_new(parent, depth: int, loop: bool) -> int

@safe extern fun kc_ob_parameter(procedure, index, field: int) -> int

@safe extern fun kc_ob_parameter_symbol(procedure, index, symbol: int)

fun ob_context(field: int) -> int = kc_ob_read(0, 0, field)

fun ob_set(field, value: int) = kc_ob_write(0, 0, field, value)

fun kc_track_owned(symbol: int) {
    kc_ob_write(3, symbol, 3, 1)
    kc_ob_write(3, symbol, 4, mv_active.symbols.len)
    mv_append(symbol)
}

fun kc_untrack_owned(symbol: int) {
    kc_ob_write(3, symbol, 3, 0)
    mv_remove_last()
}

export fun kc_push_local_scope(loop: bool) -> int {
    parent := ob_context(0)
    depth := parent != 0 ? kc_tc_scope_info(parent, 1) + 1 : 0
    scope := kc_ob_scope_new(parent, depth, loop)
    ob_set(0, scope)
    return scope
}

export fun kc_pop_local_scope() {
    ob_set(0, kc_tc_scope_info(ob_context(0), 0))
}

// The same cleanup path can reference locals in several nested scopes.
// Keep shadowing names distinct through all deferred calls and drops.
fun kc_local_c_name(name: int) -> int {
    scope := ob_context(0)
    for scope != 0 {
        outer := kc_sp_scope_get(scope, name)
        if outer != 0 {
            kind := TcSymbolKind(kc_tc_symbol(outer, 0))
            if kind == TcSymbolKind.Variable || kind == TcSymbolKind.Parameter {
                identifier := ob_context(6) + 1
                ob_set(6, identifier)
                prefix := cp_flag(CpFlag.Readable) ? "shadow_" : "__kontur_shadow_"
                return tc_native_text("{prefix}{identifier}_{ci_local(tr_text(name))}")
            }
        }
        scope = kc_tc_scope_info(scope, 0)
    }
    return tc_native_text(ci_local(tr_text(name)))
}

fun kc_local_name_conflict(name, position: int) -> int {
    symbol := kc_tc_name(6, name, 0, kc_vs_read(4, position, 0))
    if symbol == 0 {
        symbol = kc_sp_scope_get(ob_context(1), name)
    }
    kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
    return symbol != 0 && (kind == TcSymbolKind.Type || kind == TcSymbolKind.Module || kind == TcSymbolKind.Package) ? symbol : 0
}

export fun kc_declare_local(name, position, type_id: int) -> int {
    symbol := ast_variable(name, position, type_id)
    kc_sc_symbol_set(symbol, 1, 1)
    kc_ob_write(3, symbol, 6, kc_local_c_name(name))
    kc_sc_symbol_set(symbol, 3, sc_context(4))
    kc_sc_symbol_set(symbol, 2, sc_context(10))
    kc_sc_symbol_loops(symbol)
    text := tc_text(11, name)
    if text == "_" {
        return symbol
    }
    old := kc_sp_scope_get(ob_context(0), name)
    if old != 0 {
        vm_error(position, (kc_english() ? "name {text} was already declared here on line {kc_ob_read(3, old, 0)}" : "имя {text} уже объявлено здесь (строка {kc_ob_read(3, old, 0)})"))
        return symbol
    }
    if kc_ti_lookup(name) != 0 {
        vm_error(position, (kc_english() ? "{text} is a type name. Choose another variable name" : "{text} — имя типа, переменную так назвать нельзя"))
        return symbol
    }
    conflict := kc_local_name_conflict(name, position)
    if conflict != 0 {
        kind := TcSymbolKind(kc_tc_symbol(conflict, 0))
        description := kind == TcSymbolKind.Type ? (kc_english() ? "type" : "типа") : (kind == TcSymbolKind.Package ? (kc_english() ? "package" : "пакета") : (kc_english() ? "module" : "модуля"))
        vm_error(position, (kc_english() ? "{text} names a {description}. Choose another variable name" : "{text} — имя {description}, переменную так назвать нельзя"))
        return symbol
    }
    kc_sp_scope_put(ob_context(0), name, symbol)
    if kc_tc_type(type_id, 12) != 0 {
        kc_track_owned(symbol)
    }
    return symbol
}

fun kc_borrow_begin_procedure() {
    loan_frame = loan_tables.len
    loan_tables.push({})
}

fun kc_borrow_save_procedure(procedure: int) {
    kc_ob_write(2, procedure, 10, loan_frame)
}

fun kc_check_procedure_body(procedure: int) {
    if kc_tc_proc(procedure, 10) != 0 {
        return
    }
    body := kc_tc_proc(procedure, 17)
    if body != 0 && kc_tc_proc(procedure, 12) == 0 && kc_ob_read(2, procedure, 0) == 0 {
        for index in 0..kc_tc_proc(procedure, 6) {
            type_id := kc_tc_parameter(procedure, index, 0)
            if type_id != 0 && tc_kind(type_id) == TcTypeKind.Procedure {
                kc_ob_write(2, procedure, 5, syntax_procedure(procedure))
                break
            }
        }
    }
    kc_ob_write(2, procedure, 9, 1)
    kc_lower_procedure_returns(procedure)
    errors := sc_context(16)
    position := kc_sp_position(2, procedure)
    ob_set(3, kc_vs_read(4, position, 0))
    name := tc_text(6, procedure)
    if ts_has_attr(procedure, "drop") && kc_ob_read(2, procedure, 1) == 0 {
        vm_error(position, (kc_english() ? "@drop {name}: the first parameter must be *T or T, where T is a struct defined in this package" : "@drop {name}: первый параметр — *T или T, где T — структура этого пакета (её и отпускает)"))
    }
    if (kc_declares_view_result(procedure) || ts_has_attr(procedure, "view")) && kc_ob_read(2, procedure, 2) == 0 && kc_tc_proc(procedure, 0) == 0 {
        reason := kc_ob_read(2, procedure, 3)
        suffix := reason != 0 ? ": {tc_text(11, reason)}" : ""
        vm_error(position, (kc_english() ? "a borrowed result may refer only to borrowed parameters or static data{suffix}" : "заимствование требует результат, который ссылается только на заимствованные параметры или статические данные{suffix}"))
    }
    if kc_tc_proc(procedure, 5) != 0 {
        kc_ob_write(2, procedure, 9, 2)
        return
    }
    when build.os != "web" {
        if ir_settings.check_leaves && sc_context(16) == errors && ir_leaf_hit(procedure) {
            kc_ob_write(2, procedure, 9, 3)
            return
        }
    }
    ob_set(8, procedure)
    mv_begin()
    kc_sc_context(2, 0, true)
    ob_set(4, 0)
    kc_sc_context(11, 0, true)
    kc_sc_context(7, 0, true)
    kc_sc_context(1, 0, true)
    kc_sc_context(8, 0, true)
    kc_sc_context(9, 0, true)
    outer_mutex_depth := ob_context(5)
    ob_set(5, 0)
    kc_borrow_begin_procedure()
    scope := kc_push_local_scope(false)
    if kc_tc_proc(procedure, 12) != 0 {
        kc_tc_proc_set(procedure, 14, scope)
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        type_id := kc_tc_parameter(procedure, index, 0)
        symbol := kc_declare_local(kc_ob_parameter(procedure, index, 0), kc_ob_parameter(procedure, index, 1), type_id)
        mode := kc_tc_parameter(procedure, index, 1)
        if mode == 0 {
            kc_ob_write(3, symbol, 1, int(TcSymbolKind.Parameter))
            kc_sc_symbol_set(symbol, 1, 0)
            if kc_tc_symbol(symbol, 4) != 0 {
                kc_untrack_owned(symbol)
            }
        } else if mode == 1 {
            kc_ob_write(3, symbol, 1, int(TcSymbolKind.Parameter))
            kc_sc_symbol_set(symbol, 4, 1)
            if kc_tc_symbol(symbol, 4) != 0 {
                kc_untrack_owned(symbol)
            }
        } else if mode == 2 {
            kc_ob_write(3, symbol, 1, int(TcSymbolKind.Parameter))
            kc_record_cleanup(type_id, kc_ob_read(3, symbol, 5))
        }
        kc_ob_write(3, symbol, 2, mode)
        kc_ob_parameter_symbol(procedure, index, symbol)
    }
    when build.os != "web" {
        if sc_context(16) == errors && ir_restore_scalar(procedure) {
            kc_sc_context(2, 1, true)
        } else {
            kc_check_block(body)
        }
    } else {
        kc_check_block(body)
    }
    ob_set(5, outer_mutex_depth)
    kc_bounds_mark_unchecked(body)
    if sc_context(16) == errors {
        kc_check_error_flow(procedure)
    }
    result := kc_tc_proc(procedure, 1)
    if sc_context(2) == 0 && result != builtins.void_id && result != builtins.error_id {
        vm_error(position, (kc_english() ? "function {name} must return {tc_name(result)} on every path. Missing return at the end" : "процедура {name} должна вернуть {tc_name(result)} на каждом пути (нет return в конце)"))
    }
    kc_borrow_save_procedure(procedure)
    kc_pop_local_scope()
    kc_ob_write(2, procedure, 9, 2)
    if sc_context(16) != errors {
        kc_ob_write(2, procedure, 4, 3)
    }
}

