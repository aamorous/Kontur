@safe extern fun kc_ca_metadata(handle, field, index: int) -> int

@safe extern fun kc_ca_set(expression, field, value: int)

@safe extern fun kc_ca_full_reset(expression, count: int)

@safe extern fun kc_ca_full_set(expression, index, argument: int)

@safe extern fun kc_ca_callee_add(procedure, callee: int)

@safe extern fun kc_ca_parallel_call(expression, procedure: int)

@safe extern fun kc_ca_slice_pass(expression, procedure, parameter: int)

@safe extern fun kc_ca_moved_reason(expression, text: int)

@safe extern fun kc_ca_vector_new() -> int

@safe extern fun kc_ca_vector_push(vector, expression: int)

@safe extern fun kc_ca_statement(statement, field, index: int) -> int

@safe extern fun kc_la_cache(procedure, key, value: int, write: bool) -> int

@safe extern fun kc_la_set(procedure, field, index, value: int)

@safe extern fun kc_la_captures(procedure, count, starts: int)

@safe extern fun kc_la_name_taken(name: int) -> bool

@safe extern fun kc_la_reserve_name(procedure, name: int)

@safe extern fun kc_la_ident_name(expression, name: int)

@safe extern fun kc_la_parameter(procedure, name, type_id, origin, mode: int)

@safe extern fun kc_la_append_argument(expression, argument: int)

@safe extern fun kc_la_register(procedure: int)

fun tc_argument_unview(type_id: int) -> int = ti_unview(type_id)

fun tc_address_view_result(type_id: int) -> bool {
    if type_id == 0 {
        return false
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.View {
        return true
    }
    if kind == TcTypeKind.Option {
        return tc_address_view_result(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Result {
        return tc_address_view_result(kc_tc_type(type_id, 1)) || tc_address_view_result(kc_tc_type(type_id, 2))
    }
    if kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if tc_address_view_result(kc_tc_field(type_id, index, 0)) {
                return true
            }
        }
    }
    return false
}

fun tc_unmarked_owner(value, actual: int) -> bool {
    return tc_expr_kind(value) == ExprKind.Ident && kc_tc_expr(value, 65) == 0 &&
    actual != 0 && kc_tc_type(actual, 12) != 0 && !tc_auto_copy(actual) &&
    kc_tc_symbol(kc_tc_expr(value, 8), 4) != 0
}

fun tc_borrowed_parameter_address(procedure, index: int) -> bool {
    type_id := kc_tc_parameter(procedure, index, 0)
    return tc_address_view_result(kc_tc_proc(procedure, 1)) && kc_tc_parameter(procedure, index, 1) == 0 &&
    kc_tc_parameter(procedure, index, 2) == 0 && kc_tc_proc(procedure, 5) == 0 && kc_ts_proc(procedure, 5, 0) == 0 &&
    type_id != 0 && !tc_string(type_id) && tc_kind(type_id) != TcTypeKind.List && tc_kind(type_id) != TcTypeKind.View
}

// Locate the first later use when evaluating the remaining arguments.
fun tc_argument_find_statement(statement, symbol: int) -> int {
    if statement == 0 {
        return 0
    }
    for group in 0..4 {
        for index in 0..kc_ca_statement(statement, group, -1) {
            child := kc_ca_statement(statement, group, index)
            found := group == 0 ? tc_argument_find_statement(child, symbol) : tc_argument_find_use(child, symbol)
            if found != 0 {
                return found
            }
        }
    }
    for field in 4..7 {
        found := tc_argument_find_use(kc_ca_statement(statement, field, 0), symbol)
        if found != 0 {
            return found
        }
    }
    for field in 7..10 {
        found := tc_argument_find_statement(kc_ca_statement(statement, field, 0), symbol)
        if found != 0 {
            return found
        }
    }
    for arm in 0..kc_ca_statement(statement, 10, -1) {
        clause := kc_ca_statement(statement, 10, arm)
        for index in 0..kc_ca_statement(clause, 11, -1) {
            found := tc_argument_find_use(kc_ca_statement(clause, 11, index), symbol)
            if found != 0 {
                return found
            }
        }
        found := tc_argument_find_use(kc_ca_statement(clause, 12, 0), symbol)
        if found != 0 {
            return found
        }
        for index in 0..kc_ca_statement(clause, 13, -1) {
            found = tc_argument_find_statement(kc_ca_statement(clause, 13, index), symbol)
            if found != 0 {
                return found
            }
        }
    }
    return 0
}

fun tc_argument_find_use(expression, symbol: int) -> int {
    if expression == 0 {
        return 0
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Ident && kc_tc_expr(expression, 8) == symbol {
        return expression
    }
    if kind == ExprKind.Procedure {
        procedure := kc_tc_expr(expression, 7)
        for index in 0..kc_tc_proc(procedure, 2) {
            if kc_tc_item(3, procedure, index) == symbol {
                return expression
            }
        }
    }
    for field in 3..6 {
        found := tc_argument_find_use(kc_tc_expr(expression, field), symbol)
        if found != 0 {
            return found
        }
    }
    found := tc_argument_find_use(kc_ca_metadata(expression, 12, 0), symbol)
    if found != 0 {
        return found
    }
    for index in 0..kc_tc_expr(expression, 12) {
        found = tc_argument_find_use(kc_tc_item(0, expression, index), symbol)
        if found != 0 {
            return found
        }
    }
    left := kc_tc_expr(expression, 3)
    for index in 0..kc_tc_expr(expression, 37) {
        argument := kc_tc_item(1, expression, index)
        seen := left != 0 && tc_expr_kind(left) == ExprKind.Field && argument == kc_tc_expr(left, 3)
        for explicit in 0..kc_tc_expr(expression, 12) {
            if argument == kc_tc_item(0, expression, explicit) {
                seen = true
            }
        }
        if !seen {
            found = tc_argument_find_use(argument, symbol)
            if found != 0 {
                return found
            }
        }
    }
    return tc_argument_find_statement(kc_tc_expr(expression, 16), symbol)
}

fun tc_prechecked_move(call: int, order: &list[int], at, value: int) {
    if value == 0 || kc_gg_errors() != 0 {
        return
    }
    kind := tc_expr_kind(value)
    if kind == ExprKind.Conditional {
        tc_prechecked_move(call, order, at, kc_tc_expr(value, 3))
        tc_prechecked_move(call, order, at, kc_tc_expr(value, 4))
    } else if kind == ExprKind.Switch {
        for index in 0..kc_tc_expr(value, 28) {
            tc_prechecked_move(call, order, at, tc_switch_arm(value, index))
        }
    } else if kind == ExprKind.Ident && kc_ca_metadata(value, 10, 0) != 0 && kc_tc_expr(value, 8) != 0 {
        symbol := kc_tc_expr(value, 8)
        for index in at + 1..order.len {
            found := tc_argument_find_use(kc_tc_item(1, call, order[index]), symbol)
            if found != 0 {
                tc_error(found, (kc_english() ? "{tc_text(4, symbol)} was moved by an earlier argument of {tc_text(6, kc_tc_expr(call, 7))}(...) on line {kc_ca_metadata(value, 11, 0)}. Compute the required value before the call" : "{tc_text(4, symbol)} уже забран в предыдущем аргументе {tc_text(6, kc_tc_expr(call, 7))}(...) (строка {kc_ca_metadata(value, 11, 0)}), вычислите нужное значение до вызова"))
                return
            }
        }
    }
}

fun tc_lift_arrow_arguments(expression, procedure: int) -> int {
    extra := 0
    count := kc_tc_proc(procedure, 6)
    for index in 0..count {
        argument := kc_tc_item(1, expression, index)
        if tc_is_arrow(argument) {
            extra += kc_tc_proc(kc_tc_expr(argument, 7), 2)
        }
    }
    if extra == 0 {
        return procedure
    }
    if kc_tc_proc(procedure, 17) == 0 || kc_tc_proc(procedure, 5) != 0 || kc_tc_proc(procedure, 12) != 0 || kc_ca_metadata(procedure, 17, 0) != 0 || expression == kc_ca_metadata(0, 16, 0) || kc_contains_view(kc_tc_proc(procedure, 1)) {
        tc_error(expression, (kc_english() ? "capturing requires a synchronous function with a body and an owned return value" : "захват требует синхронной функции с телом и без заимствованного результата"))
        return procedure
    }
    shape: string
    for index in 0..count {
        argument := kc_tc_item(1, expression, index)
        if tc_is_arrow(argument) && kc_tc_proc(kc_tc_expr(argument, 7), 2) != 0 {
            type_id := tc_procedure_value(argument, kc_tc_expr(argument, 7))
            kc_tc_expr_set(argument, 2, type_id)
            shape = "{shape}{index}:{type_id};"
        }
    }
    native_shape := tc_native_text(&shape)
    specialization := kc_la_cache(procedure, native_shape, 0, false)
    fresh := specialization == 0
    if fresh {
        base := kc_ca_metadata(procedure, 18, 0)
        specialization = syntax_procedure(base != 0 ? base : procedure)
        kc_la_set(specialization, 0, 0, procedure)
        kc_la_set(specialization, 1, 0, 0)
        kc_la_set(specialization, 2, 0, 0)
        kc_la_set(specialization, 3, 0, 0)
        kc_la_set(specialization, 4, 0, 1)
        kc_la_captures(specialization, count + extra, count)
        name := "{tr_text(kc_ca_metadata(procedure, 19, 0))}__with_{tc_context(23)}"
        for kc_la_name_taken(tc_native_text(&name)) {
            name.push('_')
        }
        kc_la_reserve_name(specialization, tc_native_text(&name))
        _ = kc_la_cache(procedure, native_shape, specialization, true)
    }
    for index in 0..count {
        argument := kc_tc_item(1, expression, index)
        if !tc_is_arrow(argument) || kc_tc_proc(kc_tc_expr(argument, 7), 2) == 0 {
            continue
        }
        callback := kc_tc_expr(argument, 7)
        captures := kc_tc_proc(callback, 2)
        if fresh {
            kc_tc_parameter_set(specialization, index, 0, kc_tc_expr(argument, 2))
            kc_la_set(specialization, 5, index, kc_tc_proc(specialization, 6))
            kc_la_set(specialization, 6, index, captures)
        }
        for capture in 0..captures {
            outer := kc_tc_item(3, callback, capture)
            captured := ast_like(ExprKind.Ident, argument)
            kc_la_ident_name(captured, kc_ca_metadata(outer, 20, 0))
            type_id := kc_tc_parameter(callback, kc_tc_proc(callback, 6) - captures + capture, 0)
            _ = kc_typecheck_expr(captured, type_id)
            tc_expect_assignable(captured, type_id)
            tc_used(captured)
            if kc_tc_expr(captured, 8) != outer {
                tc_error(argument, (kc_english() ? "cannot resolve capture {tc_text(4, outer)}" : "не удалось разрешить захват {tc_text(4, outer)}"))
            }
            if fresh {
                kc_la_parameter(specialization, tc_native_text("$capture_{index}_{capture}"), type_id, procedure, 0)
            }
            kc_la_append_argument(expression, captured)
        }
    }
    if fresh {
        kc_la_register(specialization)
    }
    if tc_context(3) != 0 {
        kc_ca_callee_add(tc_context(3), specialization)
    }
    kc_tc_expr_set(expression, 7, specialization)
    return specialization
}

fun kc_typecheck_arguments(expression, procedure, receiver: int, first_checked, all_checked: bool) -> int {
    selected := procedure
    if kc_tc_proc(selected, 1) == 0 {
        saved := tc_generic_enter(kc_tc_proc(selected, 4))
        scope := kc_tc_proc(selected, 18)
        if scope != 0 {
            tc_set_context(19, scope)
        }
        kc_typecheck_signature(selected)
        tc_generic_restore(saved)
    }
    selected = tc_script_registry_context(expression, selected)
    tc_set_call_kind(expression, CallKind.Proc)
    kc_ca_set(expression, 0, selected)
    current := tc_context(3)
    owner := kc_tc_proc(selected, 4)
    if current == 0 || kc_tc_proc(current, 4) == 0 || kc_call_package(kc_tc_proc(current, 4), 0, 0) == 0 {
        kc_ca_set(selected, 1, 1)
    }
    if owner != 0 && kc_call_package(owner, 1, 0) != 0 {
        cxx_needed[tr_text(kc_gi_c_name(selected))] = true
    }
    left := kc_tc_expr(expression, 3)
    type_operation := false
    if current != 0 && kc_call_proc(current, 0, 0) != 0 && left != 0 && tc_expr_kind(left) == ExprKind.Ident && tc_text(1, left).len == 0 {
        for index in 0..kc_ca_metadata(current, 0, 0) {
            if kc_tc_type(kc_gc_argument(current, index), 24) == owner {
                type_operation = true
            }
        }
    }
    if kc_tc_proc(selected, 7) == 0 && !type_operation {
        tc_check_public_procedure(expression, selected)
    }
    if current != 0 {
        kc_ca_callee_add(current, selected)
    }
    foreign := kc_tc_proc(selected, 5) != 0
    if tc_context(2) != 0 && owner != 0 && !foreign {
        kc_ca_parallel_call(expression, selected)
    }
    name := tc_text(6, selected)
    if foreign && !kc_typecheck_has_attr(selected, tc_native_text("safe")) && !cw_permitted(selected) {
        if owner != 0 && kc_ca_metadata(owner, 6, 0) != 0 {
            package_name := tr_text(kc_ca_metadata(owner, 7, 0))
            tc_need_unsafe(expression, (kc_english() ? "call to C function {package_name}.{name} (if safe, declare @safe {package_name}.{name} in this file)" : "вызов C-функции {package_name}.{name} (или @safe {package_name}.{name} в файле, если она безопасна)"))
        } else {
            tc_need_unsafe(expression, (kc_english() ? "call to C function {name} (use @safe extern fun if it is safe)" : "вызов C-функции {name} (или @safe extern fun, если она безопасна)"))
        }
    }
    kc_typecheck_gather_variadic(expression, selected, receiver)
    count := kc_tc_proc(selected, 6)
    kc_ca_full_reset(expression, count)
    positional := 0
    if receiver != 0 {
        kc_ca_full_set(expression, 0, receiver)
        positional = 1
    }
    named_from := -1
    for index in 0..kc_tc_expr(expression, 12) {
        argument := kc_tc_item(0, expression, index)
        given_name := tc_text(18, expression, index)
        parameter := -1
        if given_name.len == 0 {
            if named_from >= 0 {
                tc_error(argument, (kc_english() ? "all arguments after a named argument must be named" : "после аргументов по имени — только по имени"))
            }
            parameter = positional
            positional += 1
        } else {
            if named_from < 0 {
                named_from = index
            }
            for candidate in 0..count {
                if tr_text(kc_call_proc(selected, 2, candidate)) == given_name {
                    parameter = candidate
                }
            }
            if parameter < 0 {
                tc_error(argument, (kc_english() ? "{name} has no parameter {given_name}" : "у {name} нет параметра {given_name}"))
                _ = kc_typecheck_expr(argument, 0)
                continue
            }
        }
        if parameter >= count {
            tc_error(argument, (kc_english() ? "{name} takes {count - (receiver != 0 ? 1 : 0)} arguments" : "{name} принимает {count - (receiver != 0 ? 1 : 0)} аргументов"))
            _ = kc_typecheck_expr(argument, 0)
            continue
        }
        if kc_tc_item(1, expression, parameter) != 0 {
            tc_error(argument, (kc_english() ? "parameter {tr_text(kc_call_proc(selected, 2, parameter))} was already supplied" : "параметр {tr_text(kc_call_proc(selected, 2, parameter))} уже задан"))
            continue
        }
        kc_ca_full_set(expression, parameter, argument)
    }
    for index in 0..count {
        default_value := kc_ts_proc(selected, 8, index)
        if kc_tc_item(1, expression, index) == 0 && default_value != 0 {
            kc_ca_full_set(expression, index, syntax_default(default_value, expression, false))
        }
    }
    order := tc_call_argument_order(expression, selected)
    held: list[int]
    mutations: list[int]
    for at in 0..order.len {
        index := order[at]
        parameter_type := kc_tc_parameter(selected, index, 0)
        mode := kc_tc_parameter(selected, index, 1)
        parameter_name := tr_text(kc_call_proc(selected, 2, index))
        argument := kc_tc_item(1, expression, index)
        given := argument == receiver
        for source in 0..kc_tc_expr(expression, 12) {
            if argument == kc_tc_item(0, expression, source) {
                given = true
            }
        }
        if argument == 0 {
            default_value := kc_ts_proc(selected, 8, index)
            if default_value != 0 {
                argument = syntax_default(default_value, expression, true)
                kc_ca_full_set(expression, index, argument)
            } else {
                if index == count - 1 && mode == 1 && tc_kind(kc_tc_proc(selected, 1)) == TcTypeKind.Option {
                    tc_error(expression, (kc_english() ? "missing iterator state {parameter_name} for {name}. A for loop creates it automatically in for x in {name}(...). Here declare {parameter_name}: {tc_name(parameter_type)} and pass it to {name}(..., &{parameter_name})" : "не хватает аргумента {parameter_name} для {name}: это место итератора — в for его заводит сам цикл (for x in {name}(...)), а здесь оно своё: {parameter_name}: {tc_name(parameter_type)}, потом {name}(..., &{parameter_name})"))
                } else {
                    tc_error(expression, (kc_english() ? "missing argument {parameter_name} for {name}" : "не хватает аргумента {parameter_name} для {name}"))
                }
                continue
            }
        }
        already := (index == 0 && (receiver != 0 || first_checked)) || (all_checked && given)
        if tc_expr_kind(argument) == ExprKind.Variadic {
            already = false
        }
        if tc_is_arrow(argument) && given && kc_tc_proc(selected, 17) != 0 {
            kc_tc_expr_set(argument, 10, 1)
        }
        if mode == 0 || mode == 2 {
            if already && tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp {
                tc_error(argument, (kc_english() ? "'*' passes write access to a * parameter only, as in f(*x)" : "«*» передаёт доступ для изменения только в *-параметр: f(*x)"))
                kc_tc_expr_set(argument, 2, kc_tc_expr(kc_tc_expr(argument, 3), 2))
                continue
            }
            if mode == 0 {
                tc_read_literal(argument)
            }
            if !already {
                _ = kc_typecheck_call_argument(argument, foreign && tc_integer(parameter_type) ? 0 : parameter_type, selected, given)
            }
            actual := kc_tc_expr(argument, 2)
            if actual != 0 && tc_kind(actual) == TcTypeKind.View && tc_kind(parameter_type) != TcTypeKind.View {
                _ = tc_unbox(argument)
                actual = kc_tc_expr(argument, 2)
            }
            // A bare owner would move. Existing loans, Copy values, temporary
            // arguments and method receivers do not need a new loan marker.
            if given && argument != receiver {
                shared := kc_tc_expr(argument, 65) != 0
                if mode == 2 && shared && (actual == 0 || kc_tc_type(actual, 12) == 0) {
                    tc_error(argument, (kc_english() ? "{name} takes {parameter_name} by value. Remove &" : "{name} принимает значение {parameter_name}. Уберите &"))
                }
                if mode == 0 && tc_unmarked_owner(argument, actual) {
                    tc_error(argument, (kc_english() ? "{name} reads {parameter_name} without taking ownership. Pass &{tc_text(0, argument)}" : "{name} читает {parameter_name} без передачи владения. Передайте &{tc_text(0, argument)}"))
                }
            }
            escaped_address := tc_borrowed_parameter_address(selected, index) && (kc_ca_metadata(selected, 1, 0) == 0 || index >= 64 || kc_ca_metadata(selected, 2, index) != 0)
            if escaped_address && (!tc_place(argument) || tc_unaligned(argument) || tc_soa_whole(argument)) {
                tc_error(argument, (kc_english() ? "{name} returns a borrow of {parameter_name}. Pass an existing aligned value instead of a temporary" : "{name} возвращает вид на {parameter_name}: передайте выровненное существующее значение, а не временное"))
            }
            if mode == 0 && actual != 0 && tc_kind(actual) == TcTypeKind.List && kc_tc_type(actual, 17) != 0 && (tc_argument_unview(actual) == parameter_type || actual == parameter_type) {
                tc_used(argument)
                continue
            }
            if mode == 2 && actual != 0 && tc_kind(actual) == TcTypeKind.List && kc_tc_type(actual, 17) != 0 && tc_argument_unview(actual) == parameter_type {
                tc_error(argument, (kc_english() ? "{name} takes ownership of the list. To pass a borrowed slice, make a copy with {tc_expr_name(argument)}.clone()" : "{name} забирает список, а это вид на часть чужого: дайте копию — {tc_expr_name(argument)}.clone()"))
                continue
            }
            if foreign && tc_integer(actual) && tc_integer(parameter_type) {
                tc_widen(argument, parameter_type)
                if tc_expr_kind(argument) == ExprKind.Call && tc_call_kind(argument) == CallKind.Convert {
                    kc_ca_set(argument, 3, 1)
                }
            } else {
                tc_expect_assignable(argument, parameter_type)
            }
            if mode == 2 {
                if !tc_retained_value(actual) {
                    kc_ca_set(argument, 2, 1)
                }
                kc_use_value_into(argument, parameter_type)
                if all_checked && at + 1 < order.len {
                    tc_prechecked_move(expression, &order, at, argument)
                }
                if tc_expr_kind(argument) == ExprKind.Ident && kc_ca_metadata(argument, 10, 0) != 0 && kc_tc_expr(argument, 8) != 0 {
                    line := kc_ca_metadata(argument, 11, 0)
                    kc_ca_moved_reason(argument, tc_native_text((kc_english() ? "pass {tc_text(0, argument)}.clone()|in {name}(...) on line {line}, parameter {parameter_name}: {tc_name(parameter_type)}" : "передайте {tc_text(0, argument)}.clone()|в {name}(...) (строка {line}): там {parameter_name}: {tc_name(parameter_type)}")))
                }
            } else {
                tc_used(argument)
            }
            if mode == 0 {
                later_effect := false
                for later in at + 1..order.len {
                    if kc_expression_has_effect(kc_tc_item(1, expression, order[later])) {
                        later_effect = true
                    }
                }
                if later_effect {
                    actual = kc_tc_expr(argument, 2)
                    if tc_auto_copy(actual) && !kc_contains_view(actual) && !escaped_address {
                        kc_snapshot_argument(argument)
                    } else {
                        loan := kc_borrow_call_argument(argument)
                        if loan != 0 {
                            held.push(loan)
                        }
                    }
                }
            }
            continue
        }
        place := argument
        if tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp {
            place = kc_tc_expr(argument, 3)
            if !already {
                _ = kc_typecheck_call_argument(place, 0, selected, given)
            }
            actual := kc_tc_expr(place, 2)
            kc_tc_expr_set(argument, 2, actual)
            kc_tc_expr_set(argument, 15, -1)
            right := kc_tc_expr(place, 4)
            if tc_expr_kind(place) == ExprKind.Index && right != 0 && tc_expr_kind(right) == ExprKind.Range && actual != 0 && tc_kind(actual) == TcTypeKind.List && kc_tc_type(actual, 17) != 0 {
                base := kc_tc_expr(place, 3)
                if !tc_place(base) {
                    tc_error(base, (kc_english() ? "{name} modifies its argument. Pass a variable, field or element instead of a temporary" : "{name} меняет значение: нужна переменная, поле или элемент, а не временное значение"))
                } else if kc_tc_expr(base, 2) != 0 && kc_tc_type(kc_tc_expr(base, 2), 17) != 0 {
                    tc_error(base, (kc_english() ? "{tc_expr_name(base)} is a read-only slice of a borrowed list" : "{tc_expr_name(base)} — сам вид на часть чужого списка, его только читают"))
                } else if !kc_place_mutable(base) {
                    tc_error(base, (kc_english() ? "cannot modify {tc_expr_name(base)}: {move_why_immutable(base)}" : "{tc_expr_name(base)} нельзя менять: {move_why_immutable(base)}"))
                }
                if tc_argument_unview(actual) != parameter_type {
                    tc_error(place, (kc_english() ? "expected {tc_name(parameter_type)}, found {tc_name(actual)}" : "нужен {tc_name(parameter_type)}, а здесь {tc_name(actual)}"))
                }
                if kc_tc_proc(selected, 17) == 0 && owner != 0 {
                    kc_note_mutation(base, kc_tc_expr(base, 54))
                    mutations.push(base)
                }
                kc_ca_slice_pass(place, selected, index)
                loan := kc_borrow_call_argument(place)
                if loan != 0 {
                    held.push(loan)
                }
                continue
            }
        } else if receiver == 0 || index != 0 {
            tc_error(argument, (kc_english() ? "{name} modifies {parameter_name}. Pass *{tc_expr_name(argument)}" : "{name} меняет {parameter_name}: передайте *{tc_expr_name(argument)}"))
            if !already {
                _ = kc_typecheck_call_argument(argument, parameter_type, selected, given)
            }
            continue
        }
        if !tc_place(place) {
            tc_error(place, (kc_english() ? "{name} modifies its argument. Pass a variable, field or element instead of a temporary" : "{name} меняет значение: нужна переменная, поле или элемент, а не временное значение"))
        } else if tc_soa_whole(place) {
            tc_error(place, (kc_english() ? "{tc_expr_name(place)} is a soa list element whose fields live in separate arrays. Modify fields directly ({tc_expr_name(place)}.x = ...) or pass the list and index" : "{tc_expr_name(place)} — элемент soa list: его поля в разных массивах, одного места у него нет; меняйте поля ({tc_expr_name(place)}.x = ...) или передайте список и номер"))
        } else if !kc_place_mutable(place) {
            tc_error(place, (kc_english() ? "cannot modify {tc_expr_name(place)}: {move_why_immutable(place)}" : "{tc_expr_name(place)} нельзя менять: {move_why_immutable(place)}"))
        }
        if tc_unaligned(place) {
            tc_error(place, (kc_english() ? "borrowing an unaligned @packed field for writing is unsafe. Copy it to a variable, update it and write it back" : "* на невыровненное поле @packed небезопасен: прочитайте поле в отдельную переменную, измените её и запишите обратно"))
        }
        actual := kc_tc_expr(place, 2)
        if kc_arena_string_memory(place) != 0 {
            tc_error(place, (kc_english() ? "this string belongs to an arena. Modify it through its struct to preserve the binding. Pass *{tc_expr_name(kc_tc_expr(place, 3))}" : "строка в арене: меняйте поле через структуру, чтобы сохранить привязку к её арене; передайте *{tc_expr_name(kc_tc_expr(place, 3))}"))
        } else if actual != 0 && tc_kind(actual) == TcTypeKind.List && kc_tc_type(actual, 17) != 0 && tc_argument_unview(actual) == parameter_type {
            tc_error(place, (kc_english() ? "{tc_expr_name(place)} is a read-only slice of a borrowed list. To modify a range, pass it directly to {name}(&xs[a..b])" : "{tc_expr_name(place)} — вид на часть чужого списка, через него только читают; менять часть — прямо в вызове: {name}(&xs[a..b])"))
        } else if actual != parameter_type {
            tc_error(place, (kc_english() ? "expected {tc_name(parameter_type)}, found {tc_name(actual)}" : "нужен {tc_name(parameter_type)}, а здесь {tc_name(actual)}"))
        }
        if tc_context(2) != 0 && parameter_type == kc_ca_metadata(0, 15, 0) {
            path := kc_bf_root_path(0)
            if kc_place_path(place, path) {
                kc_typecheck_parallel_mutation(place, path, kc_tc_expr(place, 54))
            }
        }
        if kc_tc_proc(selected, 17) == 0 && owner != 0 {
            kc_note_mutation(place, kc_tc_expr(place, 54))
            mutations.push(place)
        } else {
            kc_prepare_mutable_map_place(place, kc_tc_expr(place, 54))
        }
        kc_typecheck_note_given(place, selected, index)
        loan := kc_borrow_address_argument(place)
        if loan != 0 {
            held.push(loan)
        }
    }
    selected = tc_lift_arrow_arguments(expression, selected)
    mutable_args: list[int]
    read_args: list[int]
    for index in 0..kc_tc_proc(selected, 6) {
        argument := kc_tc_item(1, expression, index)
        if argument == 0 {
            continue
        }
        mode := kc_tc_parameter(selected, index, 1)
        if mode == 1 {
            if kc_tc_parameter(selected, index, 0) != kc_ca_metadata(0, 15, 0) || kc_tc_proc(selected, 17) == 0 {
                mutable_args.push(tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp ? kc_tc_expr(argument, 3) : argument)
            } else {
                read_args.push(argument)
            }
        } else if mode == 0 {
            read_args.push(argument)
        }
    }
    if mutable_args.len > 0 {
        mutable_vector := kc_ca_vector_new()
        read_vector := kc_ca_vector_new()
        for argument in &mutable_args {
            kc_ca_vector_push(mutable_vector, argument)
        }
        for argument in &read_args {
            kc_ca_vector_push(read_vector, argument)
        }
        kc_check_call_exclusive(expression, tc_text(6, selected), mutable_vector, read_vector)
    }
    for index in 0..kc_tc_proc(selected, 6) {
        argument := kc_tc_item(1, expression, index)
        if kc_tc_parameter(selected, index, 1) == 0 && argument != 0 {
            loan := kc_borrow_global_argument(argument)
            if loan != 0 {
                held.push(loan)
            }
        }
    }
    spawning := expression == kc_ca_metadata(0, 16, 0)
    if !spawning {
        borrow_record_effect(expression)
    }
    for loan in &held {
        kc_view_used(loan, kc_sc_position(kc_tc_expr(expression, 47) != 0 ? 4 : 0, expression))
    }
    if !spawning {
        kc_finish_effect_call()
    }
    for mutation in &mutations {
        kc_finish_argument_mutation(mutation)
    }
    return kc_tc_proc(selected, 1)
}
