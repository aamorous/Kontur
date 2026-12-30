@safe extern fun kc_gg_explicit(expression, index: int) -> int

@safe extern fun kc_gg_inputs(node: int) -> int

@safe extern fun kc_gg_checked_math() -> bool

@safe extern fun kc_gg_errors() -> int

fun tc_retain_integer_expression(expression: int) -> bool {
    if expression == 0 {
        return false
    }
    type_id := kc_tc_expr(expression, 2)
    if !tc_integer(type_id) && type_id != builtins.bool_id {
        return false
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Integer || kind == ExprKind.Boolean {
        return true
    }
    if kind == ExprKind.Ident {
        symbol := kc_tc_expr(expression, 8)
        return symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Parameter
    }
    if kind != ExprKind.Binary {
        return false
    }
    switch LexKind(kc_tc_expr(expression, 1)) {
    case LexKind.Eq, LexKind.Ne, LexKind.Lt, LexKind.Le, LexKind.Gt, LexKind.Ge, LexKind.Plus, LexKind.Minus, LexKind.Star, LexKind.Amp, LexKind.Pipe, LexKind.Caret:
        return tc_retain_integer_expression(kc_tc_expr(expression, 3)) && tc_retain_integer_expression(kc_tc_expr(expression, 4))
    default:
        return false
    }
}

fun tc_retain_integer_arrow(expression: int, action: bool) -> bool {
    if !tc_is_arrow(expression) {
        return false
    }
    procedure := kc_tc_expr(expression, 7)
    if kc_tc_proc(procedure, 17) == 0 || kc_tc_proc(procedure, 19) != 1 {
        return false
    }
    statement := ast_statement(kc_tc_proc(procedure, 17), 0)
    kind := StmtKind(kc_sc_statement(statement, 0))
    if !action {
        return kind == StmtKind.Return && kc_sc_statement(statement, 9) == 1 && tc_retain_integer_expression(ast_result(statement, 0))
    }
    if kind != StmtKind.Assign || kc_sc_statement(statement, 36) != 1 || kc_sc_statement(statement, 37) != 1 || kc_tc_proc(procedure, 6) == 0 {
        return false
    }
    left := ast_target(statement, 0)
    op := LexKind(kc_sc_statement(statement, 30))
    return tc_expr_kind(left) == ExprKind.Ident && kc_tc_expr(left, 8) == ast_parameter_symbol(procedure, 0) && (op == LexKind.Assign || op == LexKind.PlusAssign || op == LexKind.MinusAssign || op == LexKind.StarAssign) && tc_retain_integer_expression(ast_value(statement, 0))
}

fun tc_generic_place(expression: int) -> int {
    return tc_expr_kind(expression) == ExprKind.Unary && LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp ? kc_tc_expr(expression, 3) : expression
}

fun tc_generic_argument_error(expression, procedure, type_id, index: int) {
    tc_error(expression, (kc_english() ? "{tc_text(6, procedure)}: got {tc_name(type_id)}, expected {tc_text(9, kc_gu_proc_pattern(procedure, index))} for parameter {tr_text(kc_call_proc(procedure, 2, index))}" : "{tc_text(6, procedure)}: {tc_name(type_id)} — не {tc_text(9, kc_gu_proc_pattern(procedure, index))} (параметр {tr_text(kc_call_proc(procedure, 2, index))})"))
}

fun kc_typecheck_generic_call(expression, procedure, receiver: int, first_checked: bool) -> int {
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    kc_typecheck_gather_variadic(expression, procedure, receiver)
    count := kc_tc_proc(procedure, 6)
    args: list[int]
    for _ in 0..count {
        args.push(0)
    }
    position := 0
    if receiver != 0 {
        if count > 0 {
            args[0] = receiver
        }
        position = 1
    }
    for index in 0..kc_tc_expr(expression, 12) {
        argument := kc_tc_item(0, expression, index)
        name := tc_text(18, expression, index)
        if name.len == 0 {
            if position < count {
                args[position] = argument
            }
            position += 1
        } else {
            for parameter in 0..count {
                if tr_text(kc_call_proc(procedure, 2, parameter)) == name {
                    args[parameter] = argument
                }
            }
        }
    }
    spread := 0
    if count > 0 && kc_tc_parameter(procedure, count - 1, 2) != 0 && args[count - 1] != 0 {
        argument := args[count - 1]
        if tc_expr_kind(argument) == ExprKind.Variadic {
            args[count - 1] = kc_tc_expr(argument, 12) != 0 ? kc_tc_item(0, argument, 0) : 0
        } else {
            spread = argument
            args[count - 1] = 0
        }
    }
    provided: list[int]
    if receiver != 0 && count != 0 {
        provided.push(0)
    }
    for source in 0..kc_tc_expr(expression, 12) {
        argument := kc_tc_item(0, expression, source)
        for index in 0..count {
            if args[index] != 0 && (args[index] == argument || (tc_expr_kind(argument) == ExprKind.Variadic && kc_tc_expr(argument, 12) != 0 && kc_tc_item(0, argument, 0) == args[index])) {
                provided.push(index)
            }
        }
    }
    loans: list[int]
    for at in 0..provided.len {
        index := provided[at]
        argument := args[index]
        if kc_tc_parameter(procedure, index, 1) == 0 {
            tc_read_literal(argument)
        }
        if kc_typecheck_check_later(argument, kc_gu_proc_pattern(procedure, index), kc_gu_proc_parameters(procedure)) {
            continue
        }
        if !(index == 0 && (receiver != 0 || first_checked)) {
            place := tc_generic_place(argument)
            _ = kc_typecheck_expr(place, 0)
            if place != argument {
                kc_tc_expr_set(argument, 2, kc_tc_expr(place, 2))
            }
        }
        type_id := kc_tc_expr(argument, 2)
        if kc_tc_parameter(procedure, index, 1) == 0 && type_id != 0 && (!tc_auto_copy(type_id) || kc_contains_view(type_id)) {
            for later in at + 1..provided.len {
                if !kc_expression_has_effect(args[provided[later]]) {
                    continue
                }
                held := kc_borrow_call_argument(argument)
                if held != 0 {
                    loans.push(held)
                }
                break
            }
        }
    }
    bindings := kc_gu_bindings(0, 0, 0, 0)
    matched := true
    explicit := kc_call_expr(expression, 2)
    if explicit != 0 {
        if explicit != parameters.len {
            tc_error(expression, (kc_english() ? "{tc_text(6, procedure)}: expected {parameters.len} types, got {explicit}" : "{tc_text(6, procedure)}: нужно {parameters.len} типов, а дано {explicit}"))
            return builtins.int_id
        }
        for index in 0..parameters.len {
            _ = kc_gu_bindings(bindings, 2, kc_tr_constraint(parameters[index], 1), tr_generic_argument(parameters[index], kc_gg_explicit(expression, index)))
        }
    }
    if spread != 0 {
        type_id := kc_typecheck_expr(spread, 0)
        saved := tc_generic_enter(kc_tc_proc(procedure, 4))
        if tc_kind(type_id) == TcTypeKind.List && !tc_unify(kc_gu_proc_pattern(procedure, count - 1), kc_tc_type(type_id, 1), &parameters, bindings) {
            matched = false
        }
        tc_generic_restore(saved)
    }
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    for index in 0..count {
        argument := args[index]
        if argument == 0 || (kc_typecheck_check_later(argument, kc_gu_proc_pattern(procedure, index), kc_gu_proc_parameters(procedure)) && !(receiver != 0 && index == 0)) {
            continue
        }
        type_id := kc_tc_expr(tc_generic_place(argument), 2)
        if type_id != 0 && !tc_unify(kc_gu_proc_pattern(procedure, index), type_id, &parameters, bindings) {
            tc_generic_argument_error(argument, procedure, type_id, index)
            matched = false
        }
    }
    tc_generic_restore(saved)
    order: list[int]
    for index in 0..count {
        if args[index] != 0 && !tc_is_arrow(args[index]) && kc_typecheck_has_float(args[index]) {
            order.push(index)
        }
    }
    for index in 0..count {
        if args[index] != 0 && !tc_is_arrow(args[index]) && !kc_typecheck_has_float(args[index]) {
            order.push(index)
        }
    }
    first_arrow := order.len
    for index in 0..count {
        if tc_is_arrow(args[index]) {
            order.push(index)
        }
    }
    for at in 0..order.len {
        if at == first_arrow && !kc_typecheck_bind_generic_result(expression, procedure, bindings) {
            matched = false
        }
        index := order[at]
        argument := args[index]
        if !kc_typecheck_check_later(argument, kc_gu_proc_pattern(procedure, index), kc_gu_proc_parameters(procedure)) {
            continue
        }
        if index == 0 && (receiver != 0 || first_checked) {
            continue
        }
        pattern := kc_gu_proc_pattern(procedure, index)
        hint := kc_typecheck_bound_now(procedure, pattern, bindings)
        if tc_is_arrow(argument) && (kc_tr_node(pattern, 6, 0) != 0 || (hint != 0 && tc_kind(hint) == TcTypeKind.Procedure)) && kc_tc_proc(procedure, 17) != 0 {
            kc_tc_expr_set(argument, 10, 1)
        }
        place := tc_generic_place(argument)
        type_id := 0
        if hint == 0 && tc_is_arrow(argument) && kc_tr_node(pattern, 6, 0) != 0 && kc_tr_node(pattern, 9, 0) == 1 {
            input_hint := kc_typecheck_bound_now(procedure, kc_gg_inputs(pattern), bindings)
            type_id = tc_check_arrow(argument, input_hint, true)
            kc_tc_expr_set(argument, 2, type_id)
            callee := kc_tc_expr(argument, 7)
            if kc_tc_proc(callee, 1) != 0 && kc_tc_proc(callee, 2) == 0 {
                _ = tc_procedure_value(argument, callee)
            }
        } else {
            type_id = kc_typecheck_expr(place, place == argument ? hint : 0)
        }
        if place != argument {
            kc_tc_expr_set(argument, 2, kc_tc_expr(place, 2))
        }
        if hint == 0 {
            local_saved := tc_generic_enter(kc_tc_proc(procedure, 4))
            if !tc_unify(pattern, type_id, &parameters, bindings) {
                tc_generic_argument_error(argument, procedure, type_id, index)
                matched = false
            }
            tc_generic_restore(local_saved)
        }
    }
    if first_arrow == order.len && !kc_typecheck_bind_generic_result(expression, procedure, bindings) {
        matched = false
    }
    for parameter in &parameters {
        if kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0) == 0 {
            tc_error(expression, (kc_english() ? "{tc_text(6, procedure)}: cannot infer {tr_text(kc_tr_constraint(parameter, 1))} from the arguments" : "{tc_text(6, procedure)}: не понять, что такое {tr_text(kc_tr_constraint(parameter, 1))} — по аргументам его не видно"))
            matched = false
        }
    }
    native_name := tc_native_text(tc_text(6, procedure))
    for parameter in &parameters {
        if !matched {
            break
        }
        matched = tc_type_has(parameter, kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0), native_name, expression)
    }
    if !matched {
        return builtins.int_id
    }
    selected := procedure
    name := tc_text(6, procedure)
    owner := tc_context(25)
    if owner != 0 && kc_tc_proc(procedure, 4) == owner && kc_gg_errors() == 0 && tc_context(13) == 0 && !kc_gg_checked_math() && tc_context(14) == 0 && (name == "retain" || name == "retain_each") && tc_integer(kc_gu_bindings(bindings, 1, tc_native_text("T"), 0)) && count > 1 && tc_retain_integer_arrow(args[1], false) && (count == 2 || (count > 2 && tc_retain_integer_arrow(args[2], true))) {
        fast := kc_tc_name(0, tc_native_text(count == 2 ? "retain_int" : "retain_each_int"), kc_tc_package_scope(owner), 0)
        selected = kc_tc_item(2, fast, 0)
    }
    callee := kc_tc_expr(expression, 3)
    origin := callee != 0 && tc_expr_kind(callee) == ExprKind.Ident ? callee : expression
    instance := kc_gc_instantiate(selected, bindings, origin)
    result := kc_typecheck_arguments(expression, instance, receiver, first_checked, true)
    for loan in &loans {
        kc_view_used(loan, kc_sc_position(kc_tc_expr(expression, 47) != 0 ? 4 : 0, expression))
    }
    return result
}
