// Statement and case handles share the expression/ownership arena protocol.
@safe extern fun kc_sc_statement(node, field: int) -> int

@safe extern fun kc_sc_statement_set(node, field, value: int)

@safe extern fun kc_sc_item(kind, owner, index: int) -> int

@safe extern fun kc_sc_count(kind, owner: int) -> int

@safe extern fun kc_sc_case(node, field: int) -> int

@safe extern fun kc_sc_case_set(node, field, value: int)

@safe extern fun kc_sc_extra_expr(node, field: int) -> int

@safe extern fun kc_sc_extra_expr_set(node, field, value: int)

@safe extern fun kc_sc_proc_set(node, field, value: int)

@safe extern fun kc_sc_context(field, value: int, write: bool) -> int

@safe extern fun kc_sc_asm_operand(statement, index: int) -> int

@safe extern fun kc_sc_lock_shared(type_id: int)

@safe extern fun kc_sc_consume_list(statement: int)

@safe extern fun kc_sc_iteration_info(statement, field: int) -> int

@safe extern fun kc_sc_iteration_flags(statement, enum_type: int, strings, calls: bool)

iterator_serial: int

@safe extern fun kc_sc_append_argument(call, argument: int)

@safe extern fun kc_sc_iteration_key_alias(symbol, path: int)

@safe extern fun kc_sc_iteration_hint(statement, text, description: int, key: bool)

@safe extern fun kc_sc_iteration_call_hint(iterator, text, description: int)

fun sc_notes_active() -> bool = kc_borrow_notes()

@safe extern fun kc_sc_iteration_bind(symbol, statement: int)

@safe extern fun kc_sc_iteration_parallel(statement, index: int) -> int

@safe extern fun kc_sc_iteration_parallel_end(statement, context: int)

@safe extern fun kc_lane_statement(statement, field: int) -> int

@safe extern fun kc_lane_expr_checked(expression: int) -> bool

@safe extern fun kc_lane_shared_build() -> bool

@safe extern fun kc_lane_plan_store(statement, source, cost, repeat: int, tiled, gpu: bool)

@safe extern fun kc_sc_new_statement(kind, position: int) -> int

@safe extern fun kc_sc_append_statement(block, statement: int)

@safe extern fun kc_sc_append_name(statement, name: int)

@safe extern fun kc_sc_symbol_set(node, field, value: int)

@safe extern fun kc_sc_symbol_loop(node, loop_id: int)

fun kc_sc_symbol_loops(node: int) = kc_sc_symbol_loop(node, loan_tables[loan_frame].loop_id)

@safe extern fun kc_sc_switch_cname(node: int)

@safe extern fun kc_sc_append_expression(node, field, expression: int)

@safe extern fun kc_sc_clear_results(node: int)

@safe extern fun kc_sc_target_name(expression, symbol: int)

@safe extern fun kc_sc_text(kind, node: int) -> int

@safe extern fun kc_sc_error(kind, node, text: int)

fun sc_assign_local_name(symbol: int, lock_statement: int = 0) {
    code := kc_local_c_name(kc_tc_symbol(symbol, 37))
    if lock_statement != 0 {
        line := kc_vs_read(4, kc_sc_statement_position(lock_statement), 1)
        code = tc_native_text("{tr_text(code)}_in{line}")
    }
    kc_tc_symbol_set(symbol, 33, code)
}

@safe extern fun kc_sc_alias(symbol, path: int)

@safe extern fun kc_sc_scope_bind(symbol, statement: int)

@safe extern fun kc_sc_statement_position(statement: int) -> int

@safe extern fun kc_sc_push_scope() -> int

@safe extern fun kc_sc_loop(index: int) -> int

@safe extern fun kc_sc_loop_value(loop, field: int) -> int

@safe extern fun kc_sc_loop_snapshot(loop, snapshot: int, breaking: bool)

@safe extern fun kc_sc_fresh_label() -> int

@safe extern fun kc_sc_defer_new(statement: int) -> int

@safe extern fun kc_sc_defer(node, field: int) -> int

@safe extern fun kc_sc_defer_set(node, field, value: int)

@safe extern fun kc_sc_defer_item(node, index: int, consumed: bool) -> int

@safe extern fun kc_sc_defer_append(node, symbol: int, consumed: bool)

@safe extern fun kc_sc_defer_publish(node: int)

fun sc_context(field: int) -> int = kc_sc_context(field, 0, false)

fun sc_set_context(field, value: int) {
    _ = kc_sc_context(field, value, true)
}

fun sc_result_error(type_id: int) -> int {
    return type_id != 0 && tc_kind(type_id) == TcTypeKind.Result ? kc_tc_type(type_id, 2) : 0
}

fun sc_has_error(type_id: int) -> bool = type_id != 0 && tc_kind(type_id) == TcTypeKind.Result

fun sc_text(kind, node: int) -> string = tc_text(11, kc_sc_text(kind, node))

fun sc_error(kind, node: int, message: &string) {
    kc_sc_error(kind, node, tc_native_text(message))
}

fun sc_builtin_told(expression: int) -> bool {
    if kc_tc_expr(expression, 25) != 0 {
        return true
    }
    left := kc_tc_expr(expression, 3)
    if kc_tc_expr(expression, 7) != 0 || left == 0 || tc_expr_kind(left) != ExprKind.Field {
        return false
    }
    receiver := kc_tc_expr(left, 3)
    if receiver == 0 || kc_tc_expr(receiver, 2) == 0 {
        return false
    }
    type_id := kc_tc_expr(receiver, 2)
    if tc_kind(type_id) == TcTypeKind.Pointer {
        type_id = kc_tc_type(type_id, 1)
    }
    name := tc_text(0, left)
    if tc_kind(type_id) == TcTypeKind.List {
        call := tc_call_kind(expression)
        return call == CallKind.ListRemove || call == CallKind.ListSwapRemove || call == CallKind.ListPop
    }
    return name == "remove" || name == "add" || name == "sub" || name == "swap" || name == "compare_swap" || name == "clear"
}

fun sc_expression_statement(statement: int) {
    expression := kc_sc_statement(statement, 1)
    callee := tc_expr_kind(expression) == ExprKind.Call ? kc_tc_expr(expression, 3) : expression
    if callee != 0 && tc_expr_kind(callee) == ExprKind.Ident && tc_text(1, callee).len == 0 {
        name := tc_text(0, callee)
        if (name == "ok" || name == "fail") && tc_lookup_ident(callee) == 0 {
            tc_error(callee, (kc_english() ? "{name} constructs a T or E value. Use 'return {name} …' to exit or assign it to a typed variable" : "{name} создаёт значение T or E: используйте «return {name} …» для выхода или сохраните результат в переменную с типом"))
            return
        }
    }
    errors_before := sc_context(16)
    type_id := kc_typecheck_expr(expression, 0)
    kc_use_value(expression, false)
    valid := sc_context(16) == errors_before
    kind := tc_expr_kind(expression)
    if kind != ExprKind.Call && kind != ExprKind.Switch && kind != ExprKind.Conditional && kind != ExprKind.Catch &&
    kind != ExprKind.Group && !(kind == ExprKind.Fallback && type_id == builtins.void_id) {
        tc_error(expression, (kc_english() ? "unused expression value" : "значение вычислено и не использовано"))
    }
    procedure := kc_tc_expr(expression, 7)
    if tc_kind(type_id) == TcTypeKind.Future && kind == ExprKind.Call && procedure != 0 {
        name := tc_text(6, procedure)
        tc_error(expression, (kc_english() ? "the result of {name} ({tc_name(kc_tc_type(type_id, 1))}) would be lost. Use h := task {name}(...) and call h.wait()" : "результат {name} ({tc_name(kc_tc_type(type_id, 1))}) пропал бы: h := task {name}(...), потом h.wait()"))
    }
    if sc_has_error(type_id) && kind == ExprKind.Group {
        tc_error(expression, (kc_english() ? "handle the errors from this group with group {{ ... }}? or err := group {{ ... }}" : "у задач group есть ошибки, а здесь их никто не смотрит: group {{ ... }}?, или err := group {{ ... }}"))
    } else if sc_has_error(type_id) {
        tc_error(expression, (kc_english() ? "unhandled result. Match ok/fail with switch, use or, pass the value on, or explicitly discard it with _ = ..." : "результат проигнорирован: используйте switch с ok/fail, or, передайте значение или явно отбросьте через _ = ..."))
    } else if (kind == ExprKind.Conditional || kind == ExprKind.Switch) && type_id != builtins.void_id {
        tc_error(expression, (kc_english() ? "unused result ({tc_name(type_id)}). Bind it with x := ... or explicitly discard it with _ = ..." : "результат ({tc_name(type_id)}) не взят: x := ..., или _ = ... — выбросить нарочно"))
    } else if valid && kind == ExprKind.Call && type_id != builtins.void_id && tc_kind(type_id) != TcTypeKind.Future &&
    tc_call_kind(expression) != CallKind.Panic &&
    !(procedure != 0 && (kc_tc_proc(procedure, 5) != 0 || ts_has_attr(procedure, "discardable"))) && !sc_builtin_told(expression) {
        left := kc_tc_expr(expression, 3)
        receiver := kc_sc_extra_expr(expression, 4) != 0 && left != 0 ? kc_tc_expr(left, 3) : 0
        name := procedure != 0 ? tc_text(6, procedure) : ""
        if receiver != 0 && procedure != 0 && tc_context(25) != 0 && kc_tc_proc(procedure, 4) == tc_context(25) && (name == "where" || name == "map") {
            hint: string
            if name == "where" {
                hint = (kc_english() ? " Use retain(...) to filter in place." : " Для фильтрации на месте есть retain(...).").clone()
            }
            else if kc_tc_expr(receiver, 2) == type_id {
                previous := kc_tc_expr(receiver, 7)
                filtered := tc_expr_kind(receiver) == ExprKind.Call && previous != 0 && kc_tc_proc(previous, 4) == tc_context(25) && tc_text(6, previous) == "where"
                if filtered {
                    hint = (kc_english() ? " Use retain(...).each(...) to modify the original list." : " Для изменения исходного списка есть retain(...).each(...).").clone()
                }
                else {
                    hint = (kc_english() ? " Use each(...) to modify items in place." : " Для изменения элементов на месте есть each(...).").clone()
                }
            }
            tc_error(expression, (kc_english() ? "{name} creates a new list. Store the result with x := {tc_expr_name(expression)}.{hint}" : "{name} создаёт новый список. Сохраните результат через x := {tc_expr_name(expression)}.{hint}"))
        } else {
            name := tc_expr_name(expression)
            tc_error(expression, (kc_english() ? "unused result of {name} ({tc_name(type_id)}). Use x := {name} or explicitly discard it with _ = {name}" : "результат {name} ({tc_name(type_id)}) не взят: x := {name}, или _ = {name} — выбросить нарочно"))
        }
    }
    if kind == ExprKind.Call && tc_call_kind(expression) == CallKind.Panic {
        sc_set_context(2, 1)
    }
}

fun sc_if_statement(statement: int) {
    before_condition := kc_move_snapshot()
    bind_type, receiver := 0, 0
    expression := kc_sc_statement(statement, 1)
    bound := kc_sc_statement(statement, 29) != 0
    by_ref, explicit_view := kc_sc_statement(statement, 6) != 0, kc_sc_statement(statement, 7) != 0
    name := sc_text(0, statement)
    left := kc_tc_expr(expression, 3)
    is_get := bound && tc_expr_kind(expression) == ExprKind.Call && left != 0 && tc_expr_kind(left) == ExprKind.Field && tc_text(0, left) == "get"
    if bound && (by_ref || explicit_view) {
        if is_get {
            kc_sc_extra_expr_set(expression, 5, by_ref ? 1 : 0)
            kc_tc_expr_set(expression, 38, explicit_view ? 1 : 0)
        }
        kc_sc_statement_set(statement, 28, explicit_view ? 1 : 0)
        checked := kc_typecheck_expr(expression, 0)
        call := tc_call_kind(expression)
        if !is_get || (call != CallKind.PoolGet && call != CallKind.MapGet && call != CallKind.ListGet && call != CallKind.UnionGet) {
            tc_error(expression, (kc_english() ? "if {name} := *... requires get, as in if {name} := *xs.get(i), m.get(k) or p.get(h) {{ ... }}" : "if {name} := *... — только с get: if {name} := *xs.get(i), m.get(k) или p.get(h) {{ ... }}"))
            bind_type = tc_kind(checked) == TcTypeKind.Option ? kc_tc_type(checked, 1) : checked
        } else {
            bind_type = kc_tc_type(checked, 1)
            receiver = kc_tc_expr(kc_tc_expr(expression, 3), 3)
        }
    } else if bound {
        checked := kc_typecheck_expr(expression, 0)
        kc_use_value(expression, true)
        if tc_kind(checked) != TcTypeKind.Option {
            tc_error(expression, (kc_english() ? "if {name} := ... expects an optional T?, got {tc_name(checked)}" : "if {name} := ... — для T? (значение или ничего), а здесь {tc_name(checked)}"))
            bind_type = checked
        } else {
            bind_type = kc_tc_type(checked, 1)
        }
    } else {
        checked := kc_typecheck_expr(expression, builtins.bool_id)
        kc_use_value(expression, false)
        if checked != builtins.bool_id {
            tc_error(expression, (kc_english() ? "condition must be bool, got {tc_name(checked)}" : "условие должно быть bool, а здесь {tc_name(checked)}"))
        }
        kc_sc_statement_set(statement, 11, ce_bool(expression))
    }
    before := bound ? before_condition : kc_move_snapshot()
    sc_set_context(2, 0)
    then_ := kc_sc_statement(statement, 3)
    if bind_type != 0 && receiver != 0 {
        kc_tc_scope(true)
        symbol := ast_variable(kc_sc_text(0, statement), kc_sc_statement_position(statement), bind_type)
        kc_sc_symbol_set(symbol, 1, by_ref ? 1 : 0)
        kc_sc_symbol_set(symbol, 4, by_ref || explicit_view ? 1 : 0)
        kc_sc_symbol_set(symbol, 5, 1)
        sc_assign_local_name(symbol)
        kc_sc_symbol_set(symbol, 3, tc_context(8))
        kc_sc_symbol_set(symbol, 2, sc_context(10))
        kc_sc_symbol_loops(symbol)
        path := vc_place(receiver)
        if path != 0 {
            kc_sc_alias(symbol, path)
        }
        if name != "_" {
            kc_sc_scope_bind(symbol, statement)
        }
        kc_sc_statement_set(statement, 5, symbol)
        locked := kc_lock_push(receiver, kc_sc_statement_position(statement), symbol, false)
        if locked {
            kc_lock_mark_get()
        }
        kc_check_block(then_)
        if locked {
            kc_lock_pop()
        }
        kc_tc_scope(false)
    } else if bind_type != 0 {
        kc_tc_scope(true)
        symbol := kc_declare_local(kc_sc_text(0, statement), kc_sc_statement_position(statement), bind_type)
        kc_sc_statement_set(statement, 5, symbol)
        kc_record_cleanup(bind_type, kc_sc_statement_position(statement))
        kc_view_stored_part(symbol, expression, -1)
        kc_check_block(then_)
        kc_tc_scope(false)
    } else {
        kc_check_block(then_)
    }
    after_then := kc_move_snapshot()
    then_terminated := sc_context(2) != 0
    else_ := kc_sc_statement(statement, 4)
    kc_sc_statement_set(statement, 12, then_terminated && else_ == 0 && !bound ? 1 : 0)
    kc_move_restore(before)
    sc_set_context(2, 0)
    else_terminated := false
    after_else := before
    if else_ != 0 {
        sc_set_context(0, else_)
        if StmtKind(kc_sc_statement(else_, 0)) == StmtKind.If {
            kc_check_statement(else_)
        }
        else {
            kc_check_block(else_)
        }
        sc_set_context(0, statement)
        after_else = kc_move_snapshot()
        else_terminated = sc_context(2) != 0
    }
    if then_terminated && else_terminated {
        sc_set_context(2, 1)
    }
    else if then_terminated {
        kc_move_restore(after_else)
        sc_set_context(2, 0)
    }
    else if else_terminated {
        kc_move_restore(after_then)
        sc_set_context(2, 0)
    }
    else {
        kc_move_merge(after_then, after_else)
        kc_move_restore(after_then)
        sc_set_context(2, 0)
    }
}

fun sc_loop_exit(statement: int) {
    breaking := StmtKind(kc_sc_statement(statement, 0)) == StmtKind.Break
    name := breaking ? "break" : "continue"
    count := tc_context(8)
    if count == 0 {
        sc_error(0, statement, (kc_english() ? "{name} outside a loop" : "{name} вне цикла"))
        return
    }
    target := count - 1
    label := sc_text(1, statement)
    if kc_sc_statement(statement, 33) != 0 {
        for target >= 0 {
            candidate := kc_sc_loop_value(kc_sc_loop(target), 0)
            if candidate != 0 && kc_sc_statement(candidate, 33) != 0 && sc_text(1, candidate) == label {
                break
            }
            target -= 1
        }
        if target < 0 {
            sc_error(0, statement, (kc_english() ? "no enclosing loop named {label}. Put the label before for, as in {label}: for ..." : "цикла с меткой {label} снаружи нет: метка — перед for ({label}: for ...)"))
            return
        }
        loop_statement := kc_sc_loop_value(kc_sc_loop(target), 0)
        kc_sc_statement_set(statement, 13, loop_statement)
        kc_sc_statement_set(statement, 14, count - 1 - target)
        if kc_sc_statement(loop_statement, 15) == 0 {
            kc_sc_statement_set(loop_statement, 15, kc_sc_fresh_label())
        }
        kc_sc_statement_set(loop_statement, breaking ? 16 : 17, 1)
    }
    if sc_context(1) != 0 && sc_context(7) != 0 && target < sc_context(22) {
        sc_error(0, statement, (kc_english() ? "defer cannot break or continue an outer loop" : "из defer нельзя break или continue внешнего цикла"))
        return
    }
    loop := kc_sc_loop(target)
    kc_run_deferred_ownership(kc_sc_loop_value(loop, 1))
    if tc_context(6) != 0 && target + 1 <= sc_context(20) {
        sc_error(0, statement, (kc_english() ? "cannot use {name} to leave a group before its tasks finish" : "{name} из group нельзя: group сначала дожидается своих задач"))
    }
    if tc_context(2) != 0 && target + 1 <= sc_context(21) && (breaking || target + 1 < sc_context(21)) {
        sc_error(0, statement, (kc_english() ? "{name} cannot exit parallel for because its iterations run concurrently. Use continue to skip an iteration" : "{name} из parallel for нельзя: круги идут на разных ядрах сразу (continue — можно)"))
    }
    kc_sc_loop_snapshot(loop, kc_move_snapshot(), breaking)
    sc_set_context(2, 1)
}

fun sc_defer_statement(statement: int) {
    body := kc_sc_statement(statement, 2)
    kind := StmtKind(kc_sc_statement(body, 0))
    on_error := kc_sc_statement(statement, 10) != 0
    if kind == StmtKind.Return || kind == StmtKind.Break || kind == StmtKind.Continue || kind == StmtKind.Defer {
        name := on_error ? "errdefer" : "defer"
        sc_error(0, statement, (kc_english() ? "return, break, continue and defer are not allowed in {name}" : "в {name} нельзя return, break, continue, defer"))
    }
    if on_error {
        procedure := tc_context(3)
        result := procedure != 0 ? kc_tc_proc(procedure, 1) : 0
        if sc_result_error(result) == 0 {
            name := procedure != 0 ? tc_text(6, procedure) : (kc_english() ? "function" : "процедура")
            sc_error(0, statement, (kc_english() ? "errdefer runs on an error return from T or E, but {name} has no error result. Use defer to run on every exit" : "errdefer — для выхода с ошибкой из T or E, а {name} такой результат не возвращает; всегда — defer"))
        }
    }
    before := kc_move_snapshot()
    positions := mv_active.positions.clone()
    for index in 0..mv_active.words.len {
        mv_active.words[index] = 0
    }
    sc_set_context(0, body)
    sc_set_context(1, 1)
    deferred := kc_sc_defer_new(statement)
    kc_sc_defer_set(deferred, 0, on_error ? 1 : 0)
    kc_sc_defer_set(deferred, 1, sc_context(8))
    kc_sc_defer_set(deferred, 2, sc_context(11))
    kc_sc_defer_set(deferred, 3, sc_context(10))
    kc_sc_defer_set(deferred, 4, tc_context(8))
    kc_sc_defer_set(deferred, 5, sc_context(9))
    outer := sc_context(7)
    sc_set_context(7, deferred)
    kc_check_statement(body)
    index := 0
    for index < kc_sc_defer(deferred, 6) {
        symbol := kc_sc_defer_item(deferred, index, false)
        if kc_tc_symbol(symbol, 8) < kc_sc_snapshot_size(before) && kc_tc_symbol(symbol, 4) != 0 && mv_symbol_moved(symbol) {
            present := false
            for item in 0..kc_sc_defer(deferred, 7) {
                if kc_sc_defer_item(deferred, item, true) == symbol {
                    present = true
                }
            }
            if !present {
                kc_sc_defer_append(deferred, symbol, true)
            }
        }
        index += 1
    }
    kc_move_restore(before)
    mv_restore_positions(&positions)
    sc_set_context(7, outer)
    sc_set_context(1, 0)
    kc_sc_defer_publish(deferred)
}

// A trailing mutable Copy parameter can hold the iterator state.
// Only insert the argument if every matching overload agrees on its type.
fun sc_iterator_state(statement, call: int) {
    procedure := tc_context(3)
    callee := kc_tc_expr(call, 3)
    if procedure == 0 || callee == 0 {
        return
    }
    count := kc_tc_expr(call, 12) + (tc_expr_kind(callee) == ExprKind.Field ? 2 : 1)
    state := 0
    context := VrBody{procedure: procedure}
    for candidate in &vf_callees(*context, call) {
        if kc_tc_proc(candidate, 6) != count ||
        ParameterMode(kc_tc_parameter(candidate, count - 1, 1)) != ParameterMode.Mutate {
            continue
        }
        type_id := kc_tc_parameter(candidate, count - 1, 0)
        if type_id == 0 || kc_tc_type(type_id, 12) != 0 {
            continue
        }
        if state != 0 && state != type_id {
            return
        }
        state = type_id
    }
    if state != 0 {
        iterator_serial += 1
        symbol := kc_declare_local(tc_native_text("it'{iterator_serial}"), ast_expression_at(call), state)
        kc_tc_symbol_set(symbol, 33, tc_native_text("k_it{iterator_serial}"))
        kc_sc_statement_set(statement, 53, symbol)
        name := ast_like(ExprKind.Ident, call)
        kc_sc_target_name(name, symbol)
        address := ast_like(ExprKind.Unary, call)
        kc_tc_expr_set(address, 1, int(LexKind.Amp))
        kc_tc_expr_set(address, 3, name)
        kc_sc_append_argument(call, address)
    }
}

fun sc_iterator_has_next(type_id: int) -> bool {
    if tc_kind(type_id) != TcTypeKind.Struct {
        return false
    }
    name := tc_native_text("next")
    symbol := tc_lookup_name(name, tc_context(18), false)
    pick: TcProcedurePick
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Procedure {
        candidates := tc_symbol_candidates(symbol)
        pick = tc_pick_candidates(&candidates, type_id)
    }
    owner := kc_tc_type(type_id, 24)
    if pick.concrete == 0 && owner != 0 && owner != tc_context(12) {
        exported := kc_tc_name(0, name, kc_tc_package_scope(owner), 0)
        if exported != 0 && TcSymbolKind(kc_tc_symbol(exported, 0)) == TcSymbolKind.Procedure {
            candidates := tc_symbol_candidates(exported)
            if kc_tc_symbol(exported, 15) != 0 || kc_sp_package(owner, 0) != 0 {
                pick = tc_pick_candidates(&candidates, type_id, 0, pick.generic)
            }
            if pick.concrete == 0 {
                for candidate in &candidates {
                    if kc_tc_proc(candidate, 6) != 0 && kc_tc_parameter(candidate, 0, 0) == type_id &&
                    kc_tc_proc(candidate, 3) != 0 {
                        pick.concrete = candidate
                    }
                }
            }
        }
    }
    procedure := pick.concrete
    return procedure != 0 && kc_tc_proc(procedure, 6) == 1 &&
    ParameterMode(kc_tc_parameter(procedure, 0, 1)) == ParameterMode.Mutate &&
    tc_kind(kc_tc_proc(procedure, 1)) == TcTypeKind.Option
}

fun sc_range_value(statement, bounds: int, keyed, mutable: bool) -> int {
    first := kc_tc_expr(bounds, 3)
    last := kc_tc_expr(bounds, 4)
    a := kc_typecheck_expr(first, 0)
    b := kc_typecheck_expr(last, a)
    if tc_literal(first) && !tc_literal(last) {
        a = kc_typecheck_expr(first, b)
    }
    common := tc_widen_pair(first, last)
    if common != 0 {
        a = common
        b = common
    }
    if !tc_integer(a) || a != b {
        tc_error(bounds, (kc_english() ? "range bounds must be integers of the same type ({tc_name(a)} .. {tc_name(b)})" : "диапазон — целые числа одного типа ({tc_name(a)} .. {tc_name(b)})"))
    }
    kc_use_value(first, false)
    kc_use_value(last, false)
    kc_tc_expr_set(bounds, 2, a)
    if keyed {
        sc_error(0, statement, (kc_english() ? "use one name for a range, as in for i in a..b" : "у диапазона одно имя: for i in a..b"))
    }
    if mutable {
        sc_error(0, statement, (kc_english() ? "for i in *xs requires a list" : "for i in *xs — только для списков"))
    }
    return a
}

// Return -1 for channel iteration, which is expressed as a receive loop.
fun sc_iteration_source(statement, iterator: int) -> int {
    keyed := kc_sc_iteration_info(statement, 0) != 0
    mutable := kc_sc_statement(statement, 6) != 0
    kind := tc_expr_kind(iterator)
    if kind == ExprKind.Range {
        return sc_range_value(statement, iterator, keyed, mutable)
    }
    if kind == ExprKind.Ident {
        symbol := tc_lookup_ident(iterator)
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
            enumeration := kc_tc_symbol(symbol, 1)
            if tc_kind(enumeration) == TcTypeKind.Enum {
                kc_sc_iteration_flags(statement, enumeration, false, false)
                kc_tc_expr_set(iterator, 2, enumeration)
                if keyed || mutable {
                    sc_error(0, statement, (kc_english() ? "iterate over an enum with for e in {tc_name(enumeration)}" : "по перечислению: for e in {tc_name(enumeration)}"))
                }
                return enumeration
            }
        }
    }

    type_id := 0
    if mutable {
        type_id = tc_check_place(iterator, true)
        kc_note_mutation(iterator, kc_sc_position(0, iterator))
    } else {
        if kind == ExprKind.Call {
            sc_iterator_state(statement, iterator)
        }
        type_id = kc_typecheck_expr(iterator, 0)
        if tc_boxed(type_id) {
            type_id = tc_unbox(iterator)
        }
        consume_list := tc_kind(type_id) == TcTypeKind.List && kc_tc_type(type_id, 17) == 0 && kc_sc_iteration_info(statement, 10) == 0
        if consume_list {
            if kc_sc_iteration_info(statement, 5) != 0 || kc_tc_type(type_id, 18) != 0 {
                sc_error(0, statement, (kc_english() ? "parallel and soa iteration require in &items or in *items" : "для parallel и soa укажите режим обхода: in &items или in *items"))
            }
            kc_sc_consume_list(statement)
        }
        kc_use_value(iterator, consume_list)
        if consume_list && kind == ExprKind.Ident && kc_tc_expr(iterator, 8) != 0 {
            kc_ca_moved_reason(iterator, tc_native_text((kc_english() ? "for read access use for item in &{tc_text(0, iterator)}|in the for loop (line {kc_ca_metadata(iterator, 11, 0)})" : "для чтения используйте for item in &{tc_text(0, iterator)}|в цикле for (строка {kc_ca_metadata(iterator, 11, 0)})")))
        }
    }
    subject := tc_kind(type_id)
    element := kc_tc_type(type_id, 1)
    if subject == TcTypeKind.Channel {
        kc_tc_scope(false)
        if keyed || mutable {
            sc_error(0, statement, (kc_english() ? "use a single name for a channel, as in for v in ch. The loop owns v" : "по каналу — одно имя: for v in ch (v — своё, из канала)"))
        }
        return -1
    }
    if subject == TcTypeKind.Set {
        if mutable {
            sc_error(0, statement, (kc_english() ? "iterate over a set with for x in s. Modify it with s += or s -=" : "по set — for x in s (менять — s += / s -=)"))
        }
        return element
    }
    if subject == TcTypeKind.String || subject == TcTypeKind.Str {
        if mutable {
            sc_error(0, statement, (kc_english() ? "iterate over a string with for c in s. Build a new string to change it" : "по строке — for c in s (менять строку на месте нельзя: соберите новую)"))
        }
        kc_sc_iteration_flags(statement, 0, true, false)
        return builtins.rune_id
    }
    if tc_expr_kind(iterator) == ExprKind.Call && subject == TcTypeKind.Option {
        kc_sc_iteration_flags(statement, 0, false, true)
        if mutable {
            sc_error(0, statement, (kc_english() ? "use for x in it.next() to own the return value of each iteration" : "по вызову — for x in it.next(): x — своё значение круга"))
        }
        call := tc_call_kind(iterator)
        if call == CallKind.PoolGet || call == CallKind.MapGet || call == CallKind.ListGet {
            source := expression_source_text(iterator)
            name := tc_text(11, kc_sc_iteration_info(statement, 1))
            tc_error(iterator, (kc_english() ? "for over {source} would never finish because get returns the same value each time. Use if {name} := {source} {{ ... }} for one lookup" : "for по {source}: get ничего не меняет — каждый круг то же значение, цикл не кончился бы; одно значение — if {name} := {source} {{ ... }}"))
        }
        return element
    }
    if sc_iterator_has_next(type_id) {
        name := tc_place(iterator) ? tc_expr_name(iterator) : "it"
        tc_error(iterator, (kc_english() ? "{tc_name(type_id)} is an iterator. Call it on each iteration with for x in {name}.next()" : "{tc_name(type_id)} — итератор: обход вызовом, он делается каждый круг — for x in {name}.next()"))
        return builtins.int_id
    }
    if subject != TcTypeKind.List && subject != TcTypeKind.Array && subject != TcTypeKind.Map && subject != TcTypeKind.Pool {
        tc_error(iterator, (kc_english() ? "expected a list, array, map, pool, set, string, range, enum or call returning T? (for x in it.next() until none), got {tc_name(type_id)}" : "обходить можно список, массив, map, pool, set, строку, диапазон a..b, перечисление или вызов, дающий T? (for x in it.next() — каждый круг, до none); здесь {tc_name(type_id)}"))
        return builtins.int_id
    }
    return element
}

fun sc_iteration_key(statement, iterator, type_id: int, calls, strings: bool) -> int {
    kind := tc_kind(type_id)
    if kc_sc_iteration_info(statement, 0) == 0 {
        if kind == TcTypeKind.Map {
            sc_error(0, statement, (kc_english() ? "iterate over keys and values with for k, v in m" : "по map — ключ и значение: for k, v in m"))
        }
        return 0
    }
    name: string = (kc_english() ? "index" : "номер")
    description: string = (kc_english() ? "zero-based element index" : "номер элемента: 0, 1, 2 …")
    key_type := builtins.int_id
    if kind == TcTypeKind.Map {
        key_type = kc_typecheck_map_key_argument(type_id)
        name = (kc_english() ? "key" : "ключ").clone()
        description = (kc_english() ? "key of the map entry" : "ключ элемента map").clone()
    } else if kind == TcTypeKind.Pool {
        key_type = ti_type(TcTypeKind.Handle, kc_tc_type(type_id, 1))
        name = "handle"
        description = (kc_english() ? "handle used to look up the pool element" : "handle элемента pool — по нему его находят").clone()
    } else if strings {
        name = (kc_english() ? "byte" : "байт").clone()
        description = (kc_english() ? "byte offset of the character in the string" : "байт, где буква начинается в строке (не номер буквы)").clone()
    } else if calls {
        name = (kc_english() ? "iteration" : "круг").clone()
        description = (kc_english() ? "zero-based count of previous calls that returned a value" : "номер круга: 0, 1, 2 … — сколько раз вызов уже дал значение").clone()
    } else if kind == TcTypeKind.Array && kc_tc_type(type_id, 9) != 0 {
        key_type = kc_tc_type(type_id, 9)
    }
    key := kc_declare_local(kc_sc_iteration_info(statement, 12), kc_sc_statement_position(statement), key_type)
    kc_sc_statement_set(statement, 50, key)
    if kind == TcTypeKind.Map || kind == TcTypeKind.Pool {
        kc_sc_symbol_set(key, 1, 0)
    }
    if kind == TcTypeKind.Map {
        if kc_tc_symbol(key, 4) != 0 {
            kc_untrack_owned(key)
        }
        kc_sc_iteration_key_alias(key, vc_place(iterator))
    }
    if type_id != 0 && sc_notes_active() {
        kc_sc_iteration_hint(statement, tc_native_text(": {name}"), tc_native_text(&description), true)
    }
    return key
}

fun sc_iteration_value(statement, iterator, type_id, element: int, calls, borrowed: bool) -> int {
    raw_name := kc_sc_iteration_info(statement, 1)
    name := tr_text(raw_name)
    position := kc_sc_statement_position(statement)
    value := calls && name != "_" ? kc_declare_local(raw_name, position, element) : ast_variable(raw_name, position, element)
    at := kc_sc_position(5, statement)
    if kc_vs_read(4, at, 1) == kc_vs_read(4, position, 1) {
        kc_tc_symbol_set(value, 35, at)
    }
    kc_sc_statement_set(statement, 48, value)
    if calls {
        kc_record_cleanup(element, kc_sc_statement_position(statement))
    }
    mutable := kc_sc_statement(statement, 6) != 0
    if sc_notes_active() && name != "_" && tc_kind(kc_tc_expr(iterator, 2)) == TcTypeKind.List {
        consumes := kc_sc_iteration_info(statement, 11) != 0
        prefix := consumes ? "" : mutable ? "*" : "&"
        description := consumes ? (kc_english() ? "The loop takes ownership of the list. Use in &items for read access" : "Цикл забирает список. Для чтения используйте in &items") :
        mutable ? (kc_english() ? "Changes are written back to the list element" : "Изменения записываются в элемент списка") : (kc_english() ? "Read the element without moving it" : "Чтение элемента без передачи владения")
        kc_sc_iteration_hint(statement, tc_native_text(": {prefix}{tc_text(3, element)}"), tc_native_text(&description), false)
    }
    soa := kc_tc_type(type_id, 18) != 0
    reference := mutable || (!calls && type_id != 0 && !soa && tc_kind(element) == TcTypeKind.Struct &&
        kc_da_type_bytes(element) > 32)
    kc_sc_symbol_set(value, 1, mutable || calls ? 1 : 0)
    kc_sc_symbol_set(value, 4, reference ? 1 : 0)
    kind := tc_kind(type_id)
    if reference && kind == TcTypeKind.Array && tc_unaligned(iterator) {
        tc_error(iterator, (kc_english() ? "borrowing an unaligned @packed array during iteration is unsafe. Copy it to an aligned variable" : "обход по ссылке на невыровненный массив @packed небезопасен: скопируйте массив в выровненную переменную"))
    }
    kc_sc_symbol_set(value, 8, kind == TcTypeKind.List && soa ? 1 : 0)
    if !calls {
        sc_assign_local_name(value)
    }
    kc_sc_symbol_set(value, 3, sc_context(4) + 1)
    if name != "_" {
        if ti_lookup(&name) != 0 {
            sc_error(0, statement, (kc_english() ? "{name} is a type name" : "{name} — имя типа"))
        }
        kc_sc_iteration_bind(value, statement)
    }
    kc_sc_symbol_set(value, 2, sc_context(10))
    if borrowed {
        path := vc_place(iterator)
        if path != 0 {
            kc_sc_alias(value, path)
        }
    }
    if kind == TcTypeKind.Pool && (reference || kc_tc_type(element, 12) != 0) {
        kc_sc_symbol_set(value, 9, 1)
        kc_view_stored_part(value, iterator, -1)
    }
    return value
}

fun sc_iteration_call_loans(statement, iterator, value, element: int) -> int {
    position := kc_sc_statement_position(statement)
    if kc_contains_view(element) {
        count := kc_lock_origin_push(iterator, position, value)
        kc_view_stored_part(value, iterator, -1)
        return count
    }
    locks := 0
    if tc_expr_kind(iterator) == ExprKind.Call {
        for index in 0..kc_sc_iteration_info(statement, 6) {
            argument := kc_tc_item(1, iterator, index)
            if argument != 0 && tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp {
                argument = kc_tc_expr(argument, 3)
            }
            if argument != 0 && kc_contains_view(kc_tc_expr(argument, 2)) && tc_expr_kind(argument) == ExprKind.Ident {
                symbol := kc_tc_expr(argument, 8)
                if symbol != 0 {
                    locks += kc_lock_origin_push(argument, position, symbol)
                }
            }
        }
    }
    return locks
}

fun sc_iteration_parallel(statement, iterator, type_id, index: int, range, enumeration: bool) -> int {
    if kc_sc_iteration_info(statement, 5) == 0 {
        return 0
    }
    message: string
    kind := tc_kind(type_id)
    if sc_context(6) != 0 {
        message = (kc_english() ? "nested parallel for: use a regular for in the inner loop. The outer loop already uses the cores" : "parallel for внутри parallel for: внутренний — обычный for (ядра уже заняты внешним)").clone()
    } else if enumeration || (type_id != 0 && kind != TcTypeKind.List && kind != TcTypeKind.Array && !range) {
        message = (kc_english() ? "parallel for requires a range a..b, a list or an array" : "parallel for — по диапазону a..b, списку или массиву").clone()
    } else if kc_tc_type(type_id, 18) != 0 {
        name := tc_expr_name(iterator)
        message = (kc_english() ? "parallel for does not yet support soa lists. Use parallel for i in 0..{name}.len {{ {name}[i].x ... }}" : "parallel for по soa list пока нет: parallel for i in 0..{name}.len {{ {name}[i].x ... }}").clone()
    }
    if message.len != 0 {
        sc_error(0, statement, &message)
        kc_sc_statement_set(statement, 38, 0)
        return 0
    }
    return kc_sc_iteration_parallel(statement, index)
}

// Closed unsigned lane expressions. The plan contains only the current
// element, constants and total operations, independent of C and GLSL.
enum LaneOp {
    Invalid
    Input
    Constant
    Add
    Subtract
    Multiply
    And
    Or
    Xor
    Shift_Left
    Shift_Right
}

struct LaneValue {
    op: LaneOp
    a, b, literal: int
}

struct LanePlan {
    values: list[LaneValue]
    updates: list[int]
    operations: int
}

fun lane_type(type_id: int) -> bool =
tc_kind(type_id) == TcTypeKind.Int && kc_tc_type(type_id, 14) == 32 &&
kc_tc_type(type_id, 7) == 0 && kc_tc_type(type_id, 13) == 0

fun lane_opcode(token: LexKind) -> LaneOp {
    switch token {
    case LexKind.Plus, LexKind.PlusWrap:
        return LaneOp.Add
    case LexKind.Minus, LexKind.MinusWrap:
        return LaneOp.Subtract
    case LexKind.Star, LexKind.StarWrap:
        return LaneOp.Multiply
    case LexKind.Amp:
        return LaneOp.And
    case LexKind.Pipe:
        return LaneOp.Or
    case LexKind.Caret:
        return LaneOp.Xor
    case LexKind.Shl:
        return LaneOp.Shift_Left
    case LexKind.Shr:
        return LaneOp.Shift_Right
    default:
        return LaneOp.Invalid
    }
}

fun lane_add(plan: *LanePlan, value: LaneValue) -> int {
    index := plan.values.len
    plan.values.push(value)
    return index
}

fun lane_lower(plan: *LanePlan, expression, lane: int, reads_lane: *bool) -> int {
    if expression == 0 || !lane_type(kc_tc_expr(expression, 2)) || kc_lane_expr_checked(expression) {
        return 0
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Ident && kc_tc_expr(expression, 8) == lane {
        reads_lane = true
        return lane_add(*plan, LaneValue{op: LaneOp.Input})
    }
    literal := kc_tc_expr(expression, 17)
    if kind == ExprKind.Integer && literal >= 0 && literal <= 4294967295 {
        return lane_add(*plan, LaneValue{op: LaneOp.Constant, literal: literal})
    }
    if kind != ExprKind.Binary || plan.operations >= 32 {
        return 0
    }
    plan.operations += 1
    op := lane_opcode(LexKind(kc_tc_expr(expression, 1)))
    if op == LaneOp.Invalid {
        return 0
    }
    left := lane_lower(*plan, kc_tc_expr(expression, 3), lane, *reads_lane)
    if left == 0 {
        return 0
    }
    right_expr := kc_tc_expr(expression, 4)
    right := 0
    if op == LaneOp.Shift_Left || op == LaneOp.Shift_Right {
        distance := kc_tc_expr(right_expr, 17)
        if tc_expr_kind(right_expr) != ExprKind.Integer || distance < 0 || distance >= 32 {
            return 0
        }
        right = lane_add(*plan, LaneValue{op: LaneOp.Constant, literal: distance})
    } else {
        right = lane_lower(*plan, right_expr, lane, *reads_lane)
    }
    return right != 0 ? lane_add(*plan, LaneValue{op: op, a: left, b: right}) : 0
}

fun lane_emit(out: *string, plan: &LanePlan, current: int) {
    value := plan.values[current]
    part switch value.op {
    case LaneOp.Input:
        out.push("x")
        return
    case LaneOp.Constant:
        out.push("{value.literal}u")
        return
    }
    out.push("(")
    lane_emit(*out, plan, value.a)
    part switch value.op {
    case LaneOp.Add:
        out.push("+")
    case LaneOp.Subtract:
        out.push("-")
    case LaneOp.Multiply:
        out.push("*")
    case LaneOp.And:
        out.push("&")
    case LaneOp.Or:
        out.push("|")
    case LaneOp.Xor:
        out.push("^")
    case LaneOp.Shift_Left:
        out.push("<<")
    case LaneOp.Shift_Right:
        out.push(">>")
    }
    lane_emit(*out, plan, value.b)
    out.push(")")
}

fun lane_block(body: int) -> bool =
body != 0 && kc_sc_statement(body, 8) == 0 && kc_sc_statement(body, 32) == 0 &&
kc_cv_statement(body, 12) == 0

fun lane_repeat(loop: int) -> int {
    if kc_sc_iteration_info(loop, 5) != 0 || kc_sc_statement(loop, 33) != 0 ||
    !lane_block(kc_sc_statement(loop, 2)) {
        return 0
    }
    range := kc_sc_iteration_info(loop, 7)
    first := kc_tc_expr(range, 3)
    last := kc_tc_expr(range, 4)
    if tc_expr_kind(range) != ExprKind.Range || kc_tc_expr(range, 40) != 0 ||
    tc_expr_kind(first) != ExprKind.Integer || kc_tc_expr(first, 17) != 0 ||
    tc_expr_kind(last) != ExprKind.Integer || kc_tc_expr(range, 2) != builtins.int_id {
        return 0
    }
    repeat := kc_tc_expr(last, 17)
    return repeat >= 1 && repeat <= 4096 ? repeat : 0
}

fun lane_compute_import(statement: int) -> bool {
    file := kc_lane_statement(statement, 2)
    if file < 0 {
        return false
    }
    imports := kc_call_source(file, 1)
    for index in 0..kc_call_map(imports, 0, 0) {
        owner := kc_call_map(imports, 1, index)
        if owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == "compute" {
            return true
        }
    }
    return false
}

fun sc_iteration_plan(statement: int) {
    if sc_context(16) != 0 || tc_context(13) != 0 || kc_cv_fold(1, 0, false) != 0 ||
    sc_context(6) != 0 || kc_sc_statement(statement, 6) == 0 || kc_sc_statement(statement, 33) != 0 ||
    kc_cv_statement(statement, 3) != 0 || kc_lane_statement(statement, 3) != 0 {
        return
    }
    target := tc_text(13, 0)
    iterator := kc_sc_iteration_info(statement, 7)
    type_id := kc_tc_expr(iterator, 2)
    lane := kc_cv_statement(statement, 2)
    outer := kc_sc_statement(statement, 2)
    if target.len == 0 || target == "web" || tc_expr_kind(iterator) != ExprKind.Ident ||
    lane == 0 || tc_kind(type_id) != TcTypeKind.List || kc_tc_type(type_id, 18) != 0 ||
    !lane_type(kc_tc_type(type_id, 1)) || !lane_block(outer) || kc_sc_statement(outer, 18) == 0 {
        return
    }
    repeated := false
    repeat := 1
    body := outer
    parallel := kc_sc_iteration_info(statement, 5) != 0
    first := kc_sc_item(1, outer, 0)
    if kc_sc_statement(outer, 18) == 1 && StmtKind(kc_sc_statement(first, 0)) == StmtKind.Range {
        repeat = lane_repeat(first)
        if repeat == 0 {
            return
        }
        repeated = true
        body = kc_sc_statement(first, 2)
    } else if parallel || sc_context(4) != 0 || tc_context(14) != 0 || kc_lane_shared_build() {
        // Detached workers cannot outlive an unloadable module. Leave
        // nested and explicit parallel loops to their normal path.
        return
    }
    count := kc_sc_statement(body, 18)
    if count > 16 {
        return
    }
    plan := LanePlan{values: {LaneValue{}}}
    for index in 0..count {
        step := kc_sc_item(1, body, index)
        if StmtKind(kc_sc_statement(step, 0)) != StmtKind.Assign ||
        LexKind(kc_sc_statement(step, 30)) != LexKind.Assign ||
        kc_sc_statement(step, 36) != 1 || kc_sc_statement(step, 37) != 1 {
            return
        }
        left := kc_lane_statement(step, 0)
        if tc_expr_kind(left) != ExprKind.Ident || kc_tc_expr(left, 8) != lane {
            return
        }
        reads_lane := false
        result := lane_lower(*plan, kc_lane_statement(step, 1), lane, *reads_lane)
        if result == 0 || !reads_lane {
            return
        }
        plan.updates.push(result)
    }
    cost := plan.operations * repeat
    if cost < (repeated ? 256 : 6) || cost > 32768 {
        return
    }
    source: string
    for step in &plan.updates {
        source.push("x=")
        lane_emit(*source, &plan, step)
        source.push(";")
    }
    gpu := repeated && parallel && target == "android" && lane_compute_import(statement)
    kc_lane_plan_store(statement, tc_native_text(&source), cost, repeat, repeated, gpu)
}

fun sc_iteration_body(statement, iterator, element: int) {
    type_id := kc_tc_expr(iterator, 2)
    calls := kc_sc_iteration_info(statement, 2) != 0
    strings := kc_sc_iteration_info(statement, 3) != 0
    enumeration := kc_sc_iteration_info(statement, 4) != 0
    range := tc_expr_kind(iterator) == ExprKind.Range
    consumes := kc_sc_iteration_info(statement, 11) != 0
    borrowed := !range && !enumeration && !calls && !consumes
    key := sc_iteration_key(statement, iterator, type_id, calls, strings)
    if calls && sc_notes_active() && kc_tc_expr(iterator, 47) != 0 {
        call := expression_source_text(iterator)
        name := tr_text(kc_sc_iteration_info(statement, 1))
        description := (kc_english() ? "{call} runs at the start of each iteration until it returns none. Its value is bound to {name}" : "{call} зовётся в начале каждого круга, пока не вернёт none; его значение — {name}")
        kc_sc_iteration_call_hint(iterator, tc_native_text((kc_english() ? "↻ each iteration" : "↻ каждый круг")), tc_native_text(&description))
    }
    value := sc_iteration_value(statement, iterator, type_id, element, calls || consumes, borrowed)
    locked := borrowed && kc_lock_push(iterator, kc_sc_statement_position(statement), value, false)
    loans := calls ? sc_iteration_call_loans(statement, iterator, value, element) : 0
    context := sc_iteration_parallel(statement, iterator, type_id, range ? value : key, range, enumeration)
    kc_check_loop_body(statement, false)
    if context != 0 {
        sc_set_context(6, 0)
        tc_parallel_scan_statement(context, kc_sc_statement(statement, 2))
        kc_sc_iteration_parallel_end(statement, context)
    }
    sc_iteration_plan(statement)
    if locked {
        kc_lock_pop()
    }
    kc_locks_drop(loans)
    kc_pop_local_scope()
}

fun sc_channel_iteration(statement, iterator: int) {
    position := kc_sc_position(0, iterator)
    receive := ast_call(position, ast_named(ExprKind.Field, position, "recv", iterator))
    fallback := kc_sc_new_statement(int(StmtKind.Block), position)
    kc_sc_append_statement(fallback, kc_sc_new_statement(int(StmtKind.Break), position))
    take := ast_like(ExprKind.Catch, iterator)
    kc_tc_expr_set(take, 3, receive)
    kc_tc_expr_set(take, 16, fallback)

    binding := kc_sc_new_statement(int(StmtKind.Variable), kc_sc_statement_position(statement))
    kc_sc_append_name(binding, kc_sc_iteration_info(statement, 1))
    kc_sc_append_expression(binding, 2, take)
    previous := kc_sc_statement(statement, 2)
    body := kc_sc_new_statement(int(StmtKind.Block), kc_sc_statement_position(previous))
    kc_sc_append_statement(body, binding)
    for index in 0..kc_sc_statement(previous, 18) {
        kc_sc_append_statement(body, kc_sc_item(1, previous, index))
    }
    kc_sc_statement_set(statement, 0, int(StmtKind.While))
    kc_sc_statement_set(statement, 1, 0)
    kc_sc_statement_set(statement, 39, 0)
    kc_sc_statement_set(statement, 2, body)
    kc_check_statement(statement)
}

fun sc_iteration_statement(statement: int) {
    kc_sc_statement_set(statement, 31, kc_push_local_scope(true))
    iterator := kc_sc_iteration_info(statement, 7)
    element := sc_iteration_source(statement, iterator)
    if element == -1 {
        sc_channel_iteration(statement, iterator)
    } else {
        sc_iteration_body(statement, iterator, element)
    }
}

fun sc_assembly_statement(statement: int) {
    sc_set_context(25, 1)
    if sc_context(19) == 0 {
        sc_error(0, statement, (kc_english() ? "asm requires unsafe {{ ... }} because the compiler cannot verify memory safety here" : "asm — только внутри unsafe {{ ... }}: компилятор тут не может проверить память"))
    }
    if tc_text(14, 0) == "wasm32" || tc_text(13, 0) == "web" {
        sc_error(0, statement, (kc_english() ? "asm requires a native target. Use when build.arch to select arm64 or amd64" : "asm требует нативную архитектуру: выберите arm64 или amd64 через when build.arch"))
    }
    outputs := kc_sc_statement(statement, 36)
    inputs := kc_sc_statement(statement, 37)
    for index in 0..(outputs + inputs) {
        operand := kc_sc_asm_operand(statement, index)
        output := index < outputs
        tc_set_context(0, output ? 1 : 0)
        type_id := output ? tc_check_place(operand, true) : kc_typecheck_expr(operand, 0)
        tc_set_context(0, 0)
        if !tc_integer(type_id) && tc_kind(type_id) != TcTypeKind.Pointer &&
        type_id != builtins.f32_id && type_id != builtins.f64_id {
            tc_error(operand, (kc_english() ? "asm: '{tc_text(0, operand)}' has type {tc_name(type_id)}. Expected an integer, pointer, f32 or f64" : "asm: «{tc_text(0, operand)}» имеет тип {tc_name(type_id)}; нужен целый тип, указатель, f32 или f64"))
        } else if output {
            kc_note_mutation(operand, kc_sc_position(3, statement))
        }
    }
}

fun sc_lock_statement(statement: int) {
    expression := kc_sc_statement(statement, 1)
    mutex := kc_typecheck_expr(expression, 0)
    kc_use_value(expression, false)
    sc_set_context(24, 1)
    reading := kc_sc_statement(statement, 7) != 0
    payload := builtins.int_id
    if tc_kind(mutex) == TcTypeKind.Mutex {
        payload = kc_tc_type(mutex, 1)
        if reading {
            kc_sc_lock_shared(mutex)
        }
    } else {
        tc_error(expression, (kc_english() ? "lock requires mutex[T], got {tc_name(mutex)}" : "lock — для mutex[T], а здесь {tc_name(mutex)}"))
    }
    kc_tc_scope(true)
    if kc_sc_statement(statement, 29) != 0 {
        symbol := ast_variable(kc_sc_text(0, statement), kc_sc_statement_position(statement), payload)
        kc_sc_symbol_set(symbol, 1, reading ? 0 : 1)
        kc_sc_symbol_set(symbol, 2, sc_context(10))
        kc_sc_symbol_set(symbol, 3, sc_context(4))
        kc_sc_symbol_set(symbol, 4, 1)
        kc_sc_symbol_set(symbol, 6, reading ? 1 : 0)
        kc_sc_symbol_set(symbol, 7, 1)
        sc_assign_local_name(symbol, statement)
        kc_sc_symbol_loops(symbol)
        kc_sc_scope_bind(symbol, statement)
        kc_sc_statement_set(statement, 5, symbol)
    }
    depth := sc_context(23)
    sc_set_context(23, depth + 1)
    kc_check_block(statement)
    sc_set_context(23, depth)
    kc_tc_scope(false)
}

struct SelectArm {
    payload, send: int
}

fun sc_select_timer(original: int) -> int {
    position := ast_expression_at(original)
    module := ast_named(ExprKind.Ident, position, "task")
    timer := ast_call(position, ast_named(ExprKind.Field, position, "after", module))
    _ = kc_tc_literal_storage(6, timer, original, 0)
    return ast_call(position, ast_named(ExprKind.Field, position, "recv", timer))
}

fun sc_select_arm(clause, original: int) -> SelectArm? {
    if original == 0 {
        return SelectArm{}
    }
    call := original
    callee := kc_tc_expr(call, 3)
    if tc_expr_kind(call) == ExprKind.Call && tc_expr_kind(callee) == ExprKind.Ident &&
    tc_text(0, callee) == "after" && tc_text(1, callee).len == 0 &&
    tc_lookup_name(tc_native_text("after"), tc_context(18), false) == 0 {
        call = sc_select_timer(call)
        kc_sc_case_set(clause, 9, call)
        callee = kc_tc_expr(call, 3)
        if kc_sc_case(clause, 4) != 0 {
            sc_error(1, clause, (kc_english() ? "after returns no value. Use case after(0.5):" : "у after нет значения: case after(0.5):"))
        }
    }
    if tc_expr_kind(call) != ExprKind.Call || tc_expr_kind(callee) != ExprKind.Field {
        tc_error(call, (kc_english() ? "select expects a channel operation such as x := ch.recv() or ch.send(v)" : "case в select — канал: x := ch.recv() или ch.send(v)"))
        return none
    }
    method := tc_text(0, callee)
    if method != "send" && method != "recv" {
        tc_error(call, (kc_english() ? "select expects a channel operation such as x := ch.recv() or ch.send(v)" : "case в select — канал: x := ch.recv() или ch.send(v)"))
        return none
    }
    receiver := kc_tc_expr(callee, 3)
    channel := kc_typecheck_expr(receiver, 0)
    kc_use_value(receiver, false)
    if tc_kind(channel) != TcTypeKind.Channel {
        tc_error(receiver, (kc_english() ? "{tc_name(channel)} is not a channel (chan[T])" : "{tc_name(channel)} — не канал (chan[T])"))
        return none
    }
    kc_tc_expr_set(call, 2, channel)
    arm := SelectArm{payload: kc_tc_type(channel, 1)}
    count := kc_tc_expr(call, 12)
    if method == "send" {
        if count != 1 {
            tc_error(call, (kc_english() ? ".send(v) takes one value" : ".send(v): одно значение"))
            return none
        }
        arm.send = kc_tc_item(0, call, 0)
        _ = kc_typecheck_expr(arm.send, arm.payload)
        tc_expect_assignable(arm.send, arm.payload)
        if kc_tc_type(arm.payload, 12) != 0 && !tc_place(arm.send) {
            tc_error(arm.send, (kc_english() ? "select sends a variable only if its case is chosen. Save the temporary to x before case ch.send(x)" : "в select отправляют переменную (оно уйдёт, только если выбран этот case), а здесь временное значение: x := ...; case ch.send(x)"))
        }
        if kc_sc_case(clause, 4) != 0 {
            sc_error(1, clause, (kc_english() ? "send returns no value. Use case ch.send(v):" : "у send нет значения: case ch.send(v):"))
        }
    } else if count != 0 {
        tc_error(call, (kc_english() ? ".recv() takes no arguments" : ".recv() без аргументов"))
    }
    return arm
}

fun sc_select_statement(statement: int) {
    tc_set_context(9, 1)
    before, merged := kc_move_snapshot(), kc_move_snapshot()
    any_open, has_default := false, false
    count := kc_sc_statement(statement, 19)
    for index in 0..count {
        clause := kc_sc_item(2, statement, index)
        call := kc_sc_case(clause, 9)
        if call == 0 {
            if has_default {
                sc_error(1, clause, (kc_english() ? "duplicate default branch" : "default уже есть"))
            }
            has_default = true
        }
        arm := sc_select_arm(clause, call) or continue
        kc_move_restore(before)
        sc_set_context(2, 0)
        kc_sc_case_set(clause, 3, kc_sc_push_scope())
        if arm.payload != 0 {
            if arm.send != 0 {
                kc_use_value_into(arm.send, arm.payload)
            } else {
                kc_record_cleanup(arm.payload, kc_sc_position(2, clause))
            }
            if kc_sc_case(clause, 4) != 0 {
                symbol := sc_declare_case(clause, statement, ti_type(TcTypeKind.Option, arm.payload), false)
                kc_sc_case_set(clause, 2, symbol)
            }
        }
        for child in 0..kc_sc_count(2, clause) {
            kc_check_statement(kc_sc_item(4, clause, child))
        }
        kc_tc_scope(false)
        if sc_context(2) == 0 {
            kc_move_merge(merged, kc_move_snapshot())
            any_open = true
        }
    }
    if count == 0 {
        sc_error(0, statement, (kc_english() ? "select without cases would wait forever" : "select без case ждал бы вечно"))
    } else if !has_default {
        tc_wait_at(kc_sc_statement_position(statement), (kc_english() ? "select without default" : "select без default"))
    }
    kc_move_restore(merged)
    sc_set_context(2, any_open ? 0 : 1)
}

fun kc_check_statement(statement: int) {
    kind := StmtKind(kc_sc_statement(statement, 0))
    if sc_context(1) != 0 && (kind == StmtKind.Return || kind == StmtKind.Defer) {
        sc_error(0, statement, (kc_english() ? "defer cannot contain return or another defer" : "в defer нельзя return или вложенный defer"))
        return
    }
    saved := sc_context(0)
    sc_set_context(0, statement)
    part switch kind {
    case StmtKind.Block:
        if kc_sc_statement(statement, 8) != 0 {
            sc_lock_statement(statement)
        } else {
            kc_check_block(statement)
        }
    case StmtKind.Variable:
        kc_check_var_decl(statement)
    case StmtKind.Assign:
        kc_check_assign(statement)
    case StmtKind.Assembly:
        sc_assembly_statement(statement)
    case StmtKind.Expression:
        sc_expression_statement(statement)
    case StmtKind.If:
        sc_if_statement(statement)
    case StmtKind.While:
        expression := kc_sc_statement(statement, 1)
        if expression != 0 {
            tc_set_context(4, tc_context(4) + 1)
            type_id := kc_typecheck_expr(expression, builtins.bool_id)
            tc_set_context(4, tc_context(4) - 1)
            kc_use_value(expression, false)
            if type_id != builtins.bool_id {
                tc_error(expression, (kc_english() ? "loop condition must be bool, got {tc_name(type_id)}" : "условие цикла должно быть bool, а здесь {tc_name(type_id)}"))
            }
        }
        kc_check_loop_body(statement, expression == 0)
    case StmtKind.Range:
        sc_iteration_statement(statement)
    case StmtKind.Switch:
        kc_check_switch(statement)
    case StmtKind.Select:
        sc_select_statement(statement)
    case StmtKind.Return:
        kc_check_return(statement)
        kc_run_deferred_ownership(1)
    case StmtKind.Break, StmtKind.Continue:
        sc_loop_exit(statement)
    case StmtKind.Defer:
        sc_defer_statement(statement)
    }
    sc_set_context(0, saved)
}

fun kc_check_block(statement: int) {
    outer := sc_context(8)
    sc_set_context(8, statement)
    kc_sc_statement_set(statement, 31, kc_sc_push_scope())
    unsafe_block := kc_sc_statement(statement, 32) != 0
    if unsafe_block {
        sc_set_context(19, sc_context(19) + 1)
    }
    sc_set_context(9, sc_context(9) + 1)
    defers := sc_context(11)
    index := 0
    for index < kc_sc_statement(statement, 18) {
        kc_check_statement(kc_sc_item(1, statement, index))
        index += 1
    }
    if sc_context(2) == 0 {
        kc_run_deferred_ownership(sc_context(9))
    }
    sc_set_context(11, defers)
    sc_set_context(9, sc_context(9) - 1)
    if unsafe_block {
        sc_set_context(19, sc_context(19) - 1)
    }
    kc_tc_scope(false)
    sc_set_context(8, outer)
}

enum ScReturnSyntax {
    Explicit
    Expression
    LegacyResult
    LegacyTail
}

fun kc_check_return(statement: int) {
    if tc_context(6) != 0 {
        sc_error(0, statement, (kc_english() ? "a group must wait for its tasks. Move return after the group" : "return из group нельзя: group сначала дожидается своих задач (выйти — после group)"))
    }
    if tc_context(2) != 0 {
        sc_error(0, statement, (kc_english() ? "cannot return from parallel for because iterations run concurrently" : "return из parallel for нельзя: круги идут на разных ядрах сразу"))
    }
    procedure := tc_context(3)
    sc_set_context(2, 1)
    count := kc_sc_statement(statement, 9)
    if kc_tc_proc(procedure, 16) != 0 && count == 1 {
        value := kc_sc_item(0, statement, 0)
        type_id := kc_typecheck_expr(value, 0)
        kc_tc_proc_set(procedure, 16, 0)
        result := type_id == builtins.text_view ? builtins.string_id : type_id
        kc_tc_proc_set(procedure, 1, result)
        if kc_contains_view(result) {
            tc_error(value, (kc_english() ? "a lambda cannot return a borrow. Return a copy" : "лямбда не может вернуть заимствованный вид: верните копию"))
        }
        kc_use_value_into(value, result)
        return
    }
    wanted := kc_tc_proc(procedure, 1)
    name := tc_text(6, procedure)
    if wanted == builtins.void_id {
        if count == 1 {
            value := kc_sc_item(0, statement, 0)
            if kc_typecheck_expr(value, builtins.void_id) != builtins.void_id {
                sc_error(0, statement, (kc_english() ? "{name} returns nothing. Only a void expression is allowed here" : "{name} ничего не возвращает: здесь допустимо выражение типа void"))
            }
            kc_use_value(value, false)
        } else if count > 1 {
            sc_error(0, statement, (kc_english() ? "{name} returns nothing" : "{name} ничего не возвращает"))
        }
        return
    }
    if count == 0 {
        if wanted != builtins.error_id {
            sc_error(0, statement, (kc_english() ? "{name} must return {tc_name(wanted)}" : "{name} должна вернуть {tc_name(wanted)}"))
        }
        return
    }
    if tc_kind(wanted) == TcTypeKind.Tuple && count > 1 {
        fields := kc_sc_count(0, wanted)
        if count != fields {
            sc_error(0, statement, (kc_english() ? "expected {fields} values, got {count}" : "нужно {fields} значений, а здесь {count}"))
            return
        }
        for index in 0..count {
            value := kc_sc_item(0, statement, index)
            field_type := kc_tc_field(wanted, index, 0)
            _ = kc_typecheck_expr(value, field_type)
            tc_expect_assignable(value, field_type)
            kc_use_value_into(value, field_type)
            kc_check_view_return(value, field_type, procedure)
        }
        return
    }
    if count > 1 {
        sc_error(0, statement, (kc_english() ? "{name} returns one value ({tc_name(wanted)})" : "{name} возвращает одно значение ({tc_name(wanted)})"))
        return
    }
    value := kc_sc_item(0, statement, 0)
    if tc_kind(wanted) == TcTypeKind.Tuple {
        kind := tc_expr_kind(value)
        if kind == ExprKind.Call || kind == ExprKind.Switch {
            received := kc_typecheck_expr(value, wanted)
            if received == wanted {
                kc_use_value_into(value, wanted)
                kc_check_view_return(value, wanted, procedure)
                return
            }
            sc_error(0, statement, (kc_english() ? "{name} returns {tc_name(wanted)}, but {tc_expr_name(value)} has type {tc_name(received)}" : "{name} возвращает {tc_name(wanted)}, а {tc_expr_name(value)} — {tc_name(received)}"))
            return
        }
        sc_error(0, statement, (kc_english() ? "{name} returns {kc_sc_count(0, wanted)} values ({tc_name(wanted)}). Use return a, b" : "{name} возвращает {kc_sc_count(0, wanted)} значения ({tc_name(wanted)}): return a, b"))
        return
    }
    _ = kc_typecheck_expr(value, wanted)
    received := kc_tc_expr(value, 2)
    if tc_kind(wanted) == TcTypeKind.Result && received != builtins.void_id &&
    (received == kc_tc_type(wanted, 1) || received == kc_tc_type(wanted, 2)) {
        prefix := ScReturnSyntax(kc_sc_statement(statement, 34)) == ScReturnSyntax.Expression ? "= " : "return "
        hint: string
        if kc_tc_type(wanted, 1) == kc_tc_type(wanted, 2) {
            hint = (kc_english() ? "Use '{prefix}ok value' or '{prefix}fail error'" : "Укажите «{prefix}ok значение» или «{prefix}fail ошибка»").clone()
        }
        else if received == kc_tc_type(wanted, 1) {
            hint = (kc_english() ? "Use '{prefix}ok value' for success" : "Для успеха пишите «{prefix}ok значение»").clone()
        }
        else {
            hint = (kc_english() ? "Use '{prefix}fail error' for failure" : "Для ошибки пишите «{prefix}fail ошибка»").clone()
        }
        tc_error(value, (kc_english() ? "expected {tc_name(wanted)}, found {tc_name(received)}. {hint}" : "нужен {tc_name(wanted)}, а здесь {tc_name(received)}. {hint}"))
        return
    }
    tc_expect_assignable(value, wanted)
    kc_use_value_into(value, wanted)
    kc_check_view_return(value, wanted, procedure)
}

fun sc_check_exit_block(block: int) {
    before := kc_move_snapshot()
    saved := sc_context(2)
    kc_tc_scope(true)
    sc_set_context(2, 0)
    kc_check_block(block)
    kc_tc_scope(false)
    kc_move_restore(before)
    sc_set_context(2, saved)
}

fun kc_check_catch(expression, wanted: int) -> int {
    left_type := kc_typecheck_unwrapped(expression, wanted)
    procedure := tc_context(3)
    procedure_type := procedure != 0 ? kc_tc_proc(procedure, 1) : 0
    block := kc_tc_expr(expression, 16)
    returns := kc_sc_extra_expr(expression, 0) != 0
    exit := returns ? kc_sc_item(1, block, 0) : 0
    if tc_kind(left_type) == TcTypeKind.Result {
        values := returns && kc_sc_statement(exit, 9) > 0
        if returns && !values {
            kc_sc_extra_expr_set(expression, 1, 1)
            left := kc_tc_expr(expression, 3)
            // A diagnosed, unresolved call can carry a recovery Result without a callee.
            if tc_expr_kind(left) == ExprKind.Call && tc_call_kind(left) == CallKind.Proc {
                callee := kc_tc_expr(left, 7)
                if callee != 0 {
                    kc_sc_proc_set(callee, 1, 1)
                }
            }
            payload := ast_like(ExprKind.Ident, expression)
            error_type := kc_tc_type(left_type, 2)
            kc_tc_expr_set(payload, 2, error_type)
            if procedure == 0 || tc_kind(procedure_type) != TcTypeKind.Result ||
            !tc_assignable_plain(payload, kc_tc_type(procedure_type, 2)) {
                name := tc_name(error_type)
                tc_error(expression, (kc_english() ? "? propagates a {name} error. The function must return T or {name}" : "? передаёт ошибку {name}: процедура должна возвращать T or {name}"))
            }
            if tc_context(2) != 0 {
                tc_error(expression, (kc_english() ? "cannot return from parallel for" : "return из parallel for нельзя"))
            }
            if tc_context(6) != 0 {
                tc_error(expression, (kc_english() ? "cannot return from a group" : "return из group нельзя"))
            }
            return kc_tc_type(left_type, 1)
        }
        kc_sc_extra_expr_set(expression, 2, 1)
        sc_check_exit_block(block)
        return kc_tc_type(left_type, 1)
    }
    errors := sc_has_error(left_type)
    if returns && errors && kc_sc_statement(exit, 9) == 1 &&
    tc_expr_kind(kc_sc_item(0, exit, 0)) == ExprKind.String && procedure != 0 &&
    (procedure_type == builtins.error_id || (tc_kind(procedure_type) == TcTypeKind.Tuple &&
        kc_tc_field(procedure_type, kc_sc_count(0, procedure_type) - 1, 0) == builtins.error_id)) {
        context := kc_sc_item(0, exit, 0)
        kc_sc_extra_expr_set(expression, 3, context)
        kc_sc_clear_results(exit)
        _ = kc_typecheck_expr(context, builtins.text_view)
        kc_use_value(context, false)
    }
    values := returns && kc_sc_statement(exit, 9) > 0
    if returns && errors && !values {
        kc_sc_extra_expr_set(expression, 1, 1)
        if procedure == 0 || sc_result_error(procedure_type) != sc_result_error(left_type) {
            name := procedure != 0 ? tc_text(6, procedure) : (kc_english() ? "function" : "процедура")
            hint := procedure != 0 ? tc_text(6, procedure) : "f"
            tc_error(expression, (kc_english() ? "? propagates an error, but {name} cannot return one. Add an error result ({hint}) or use or return false" : "? отдаёт ошибку наверх, а {name} её не возвращает: последний результат — err ({hint} fun(...) ..., err); или вернуть своё: or return false"))
        }
        if tc_context(2) != 0 {
            tc_error(expression, (kc_english() ? "cannot return from parallel for because iterations run concurrently" : "return из parallel for нельзя: круги идут на разных ядрах сразу"))
        }
        if tc_context(6) != 0 {
            tc_error(expression, (kc_english() ? "a group must wait for its tasks. Move return after the group" : "return из group нельзя: group сначала дожидается своих задач (выйти — после group)"))
        }
        if left_type == builtins.error_id {
            return builtins.void_id
        }
        if kc_sc_count(0, left_type) != 2 {
            tc_error(expression, (kc_english() ? "? requires a fallible call returning a value and an error or just an error, got {tc_name(left_type)}" : "? — у вызова с одним значением и err (T, err) или с одной err, а здесь {tc_name(left_type)}"))
        }
        return kc_tc_field(left_type, 0, 0)
    }
    if returns && tc_kind(left_type) == TcTypeKind.Option && procedure != 0 && procedure_type != builtins.void_id && !values {
        if tc_kind(procedure_type) == TcTypeKind.Option {
            absent := ast_like(ExprKind.None, expression)
            kc_sc_append_expression(exit, 0, absent)
        } else {
            hint := procedure_type == builtins.bool_id ? "false" : (kc_english() ? "value" : "значение")
            tc_error(expression, (kc_english() ? "? on T?: {tc_text(6, procedure)} returns {tc_name(procedure_type)}. Specify what to return on none with or return {hint}" : "? у T?: {tc_text(6, procedure)} возвращает {tc_name(procedure_type)} — что вернуть, когда ничего нет, скажите: or return {hint}"))
            return kc_tc_type(left_type, 1)
        }
    }
    value := tc_kind(left_type) == TcTypeKind.Option ? kc_tc_type(left_type, 1) : 0
    if errors {
        kc_sc_extra_expr_set(expression, 2, 1)
        value = left_type == builtins.error_id ? builtins.void_id : kc_sc_count(0, left_type) == 2 ? kc_tc_field(left_type, 0, 0) : 0
        if value == 0 {
            tc_error(expression, (kc_english() ? "or requires a fallible call returning a value and an error or just an error, got {tc_name(left_type)}" : "or — у вызова с одним значением и err (T, err) или с одной err, а здесь {tc_name(left_type)}"))
        }
    }
    if value == 0 {
        if !errors {
            tc_error(expression, (kc_english() ? "or break, or continue and or return require an optional or a result, got {tc_name(left_type)}" : "or break / or continue / or return — после T? или (T, err), а здесь {tc_name(left_type)}"))
        }
        return left_type
    }
    sc_check_exit_block(block)
    return value
}

fun kc_check_switch_expression(expression, wanted: int) -> int {
    statement := kc_tc_expr(expression, 16)
    if kc_sc_statement(statement, 20) != 0 {
        return kc_sc_statement(statement, 21)
    }
    kc_sc_statement_set(statement, 24, 1)
    kc_sc_statement_set(statement, 22, wanted)
    kc_sc_statement_set(statement, 21, 0)
    kc_sc_statement_set(statement, 23, 0)
    terminated := sc_context(2)
    tc_set_context(4, tc_context(4) + 1)
    kc_check_switch(statement)
    tc_set_context(4, tc_context(4) - 1)
    type_id := wanted != 0 ? wanted : kc_sc_statement(statement, 21)
    if type_id == 0 {
        tc_error(expression, (kc_english() ? "a switch expression needs at least one branch" : "switch-выражение должно иметь хотя бы одну ветку"))
        type_id = builtins.int_id
    }
    subject := kc_tc_expr(kc_sc_statement(statement, 1), 2)
    fallback, yes, no := false, false, false
    for index in 0..kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        fallback = fallback || (kc_sc_count(1, clause) == 0 && kc_sc_case(clause, 0) == 0)
        for item in 0..kc_sc_count(1, clause) {
            value := kc_sc_item(3, clause, item)
            known := ce_bool(value)
            if known == 0 && subject == builtins.bool_id {
                literal := ce_materialize(value, false)
                if literal != 0 && tc_expr_kind(literal) == ExprKind.Boolean {
                    known = kc_tc_expr(literal, 31) != 0 ? 2 : 1
                }
            }
            yes = yes || known == 2
            no = no || known == 1
        }
    }
    if subject == builtins.bool_id && !fallback {
        if !yes || !no {
            tc_error(expression, (kc_english() ? "a switch expression over bool requires case true and case false or a default" : "switch-выражение по bool: нужны case true и case false или default"))
        }
        else {
            kc_sc_statement_set(statement, 25, 1)
        }
    } else if tc_kind(subject) != TcTypeKind.Enum && tc_kind(subject) != TcTypeKind.Union &&
    tc_kind(subject) != TcTypeKind.Result && !fallback {
        tc_error(expression, (kc_english() ? "a switch expression over {tc_name(subject)} requires a default" : "switch-выражение по {tc_name(subject)} требует default"))
    }
    result := ast_variable(tc_native_text("$switch"), ast_expression_at(expression))
    kc_sc_symbol_set(result, 0, type_id)
    kc_sc_symbol_set(result, 1, 1)
    kc_sc_symbol_set(result, 2, sc_context(10) + 1)
    kc_sc_symbol_set(result, 3, tc_context(8))
    kc_sc_symbol_loops(result)
    tc_set_context(17, tc_context(17) + 1)
    kc_sc_switch_cname(result)
    kc_tc_expr_set(expression, 8, result)
    kc_sc_statement_set(statement, 20, result)
    for index in 0..kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        value := kc_switch_arm(statement, clause)
        if value == 0 {
            continue
        }
        if tc_literal(value) {
            _ = kc_typecheck_expr(value, type_id)
        }
        tc_expect_assignable(value, type_id)
        if type_id == builtins.text_view && kc_tc_expr(value, 2) == builtins.string_id {
            kc_use_value(value, false)
        }
        if type_id != builtins.void_id {
            arm := kc_sc_item(4, clause, kc_sc_count(2, clause) - 1)
            target := ast_like(ExprKind.Ident, expression)
            kc_tc_expr_set(target, 8, result)
            kc_tc_expr_set(target, 2, type_id)
            kc_sc_target_name(target, result)
            kc_sc_statement_set(arm, 0, int(StmtKind.Assign))
            kc_sc_statement_set(arm, 30, int(LexKind.Assign))
            kc_sc_statement_set(arm, 1, 0)
            kc_sc_append_expression(arm, 1, target)
            kc_sc_append_expression(arm, 2, value)
        }
    }
    kc_sc_statement_set(statement, 21, type_id)
    sc_set_context(2, terminated)
    return type_id
}

