@safe extern fun kc_ga_expr(expression, field, index: int) -> int

@safe extern fun kc_ga_variadic_done(expression: int)

@safe extern fun kc_ga_truncate(expression, count: int)

@safe extern fun kc_ga_detach_arguments(expression: int)

@safe extern fun kc_ga_push(expression, argument: int)

@safe extern fun kc_ga_push_named(expression, argument, name: int)

fun kc_typecheck_gather_variadic(expression, procedure, receiver: int) {
    count := kc_tc_proc(procedure, 6)
    if count <= 0 || kc_tc_parameter(procedure, count - 1, 2) == 0 || kc_ga_expr(expression, 0, 0) != 0 {
        return
    }
    kc_ga_variadic_done(expression)
    first := count - 1 - (receiver != 0 ? 1 : 0)
    given := kc_tc_expr(expression, 12)
    if first < 0 || first > given {
        return
    }
    origin := first < given ? kc_tc_item(0, expression, first) : expression
    gathered := ast_like(ExprKind.Variadic, origin)
    spread := given == first + 1 && kc_ga_expr(kc_tc_item(0, expression, first), 1, 0) != 0
    for index in first..given {
        argument := kc_tc_item(0, expression, index)
        if tc_text(18, expression, index).len != 0 {
            tc_error(argument, (kc_english() ? "..T arguments must be positional" : "аргументы ..T — без имён"))
        }
        if kc_ga_expr(argument, 1, 0) != 0 && !spread {
            tc_error(argument, (kc_english() ? "pass ..xs once in place of all remaining arguments, as in f(a, ..xs)" : "..xs — один, на месте всех остальных: f(a, ..xs)"))
        }
        kc_ga_push(gathered, argument)
    }
    kc_ga_truncate(expression, first)
    if spread {
        value := kc_tc_item(0, gathered, 0)
        all := ast_like(ExprKind.Index, value)
        kc_tc_expr_set(all, 3, value)
        kc_tc_expr_set(all, 4, ast_like(ExprKind.Range, value))
        kc_ga_push_named(expression, all, tc_native_text(""))
    } else {
        kc_ga_push_named(expression, gathered, tc_native_text(""))
    }
}

fun tc_call_argument_order(expression, procedure: int) -> list[int] {
    order: list[int]
    count := kc_tc_proc(procedure, 6)
    previous := kc_ga_expr(expression, 2, 0)
    if previous != 0 && previous == count {
        for index in 0..previous {
            order.push(kc_ga_expr(expression, 3, index))
        }
        return order
    }
    given := kc_tc_expr(expression, 12)
    callee := kc_tc_expr(expression, 3)
    for index in 0..count {
        explicit := false
        argument := kc_tc_item(1, expression, index)
        for source in 0..given {
            if argument == kc_tc_item(0, expression, source) {
                explicit = true
            }
        }
        if !explicit && index == 0 && callee != 0 && tc_expr_kind(callee) == ExprKind.Field && argument == kc_tc_expr(callee, 3) {
            order.push(index)
        }
    }
    for source in 0..given {
        for index in 0..count {
            if kc_tc_item(1, expression, index) == kc_tc_item(0, expression, source) {
                order.push(index)
            }
        }
    }
    for index in 0..count {
        found := false
        for existing in &order {
            if existing == index {
                found = true
            }
        }
        if !found {
            order.push(index)
        }
    }
    return order
}

fun kc_typecheck_call_argument(argument, hint, procedure: int, given: bool) -> int {
    if given {
        return kc_typecheck_expr(argument, hint)
    }
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    tc_set_context(18, kc_ts_proc(procedure, 6, 0))
    scope := kc_tc_proc(procedure, 18)
    if scope != 0 {
        tc_set_context(19, scope)
    }
    type_id := kc_typecheck_expr(argument, hint)
    tc_generic_restore(saved)
    return type_id
}
