// A global factory must construct its value independently of startup order.
// A successful traversal can reuse completed declarations and nested types.
// Separate visited sets are needed because cloning and dropping follow
// different edges (for example a borrowed view is only followed by a clone).
struct GlobalEffects {
    procedures: map[int, int]
    cloned, dropped: map[int, bool]
    problem: string
}

fun gv_resource(type_id: int, clone: bool, seen: *map[int, bool]) -> bool {
    if type_id == 0 || seen.has(type_id) {
        return false
    }
    seen[type_id] = true
    if kc_tc_type(type_id, 26) != 0 || kc_tc_type(type_id, 27) != 0 {
        return true
    }
    kind := tc_kind(type_id)
    part switch kind {
    case TcTypeKind.Thread, TcTypeKind.Future:
        return !clone
    case TcTypeKind.Result, TcTypeKind.Map:
        return gv_resource(kc_tc_type(type_id, 1), clone, *seen) || gv_resource(kc_tc_type(type_id, 2), clone, *seen)
    case TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Pool, TcTypeKind.Box, TcTypeKind.Option:
        return gv_resource(kc_tc_type(type_id, 1), clone, *seen)
    case TcTypeKind.Shared, TcTypeKind.Mutex, TcTypeKind.Channel:
        return !clone && gv_resource(kc_tc_type(type_id, 1), clone, *seen)
    case TcTypeKind.View:
        return clone && gv_resource(kc_tc_type(type_id, 1), clone, *seen)
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_tc_type(type_id, 23) {
            if gv_resource(kc_tc_field(type_id, index, 0), clone, *seen) {
                return true
            }
        }
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            if gv_resource(kc_tc_item(6, type_id, index), clone, *seen) {
                return true
            }
        }
    }
    return false
}

fun gv_reject(effects: *GlobalEffects, problem: string) -> bool {
    effects.problem = problem
    return false
}

fun gv_pure_procedure(effects: *GlobalEffects, procedure: int) -> bool {
    if procedure == 0 || kc_tc_proc(procedure, 5) != 0 || kc_tc_proc(procedure, 17) == 0 {
        return gv_reject(*effects, (kc_english() ? "call to external code" : "вызов внешнего кода"))
    }
    state := effects.procedures.get(procedure) or 0
    if state == 2 {
        return true
    }
    name := tc_text(6, procedure)
    if state == 1 {
        return gv_reject(*effects, (kc_english() ? "recursive call to {name}" : "рекурсивный вызов {name}").clone())
    }
    result_type := kc_tc_proc(procedure, 1)
    if sc_has_error(result_type) {
        return gv_reject(*effects, (kc_english() ? "{name} returns an error. Handle it at program startup" : "{name} возвращает ошибку; обработайте её при запуске программы").clone())
    }
    if kc_contains_view(result_type) {
        return gv_reject(*effects, (kc_english() ? "{name} returns a borrow. A global needs an owned value" : "{name} возвращает заимствованный вид; глобальному значению нужно своё владение").clone())
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        if ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Mutate || !tc_auto_copy(kc_tc_parameter(procedure, index, 0)) {
            return gv_reject(*effects, (kc_english() ? "{name} takes a mutable or non-Copy value" : "{name} принимает изменяемое или не-Copy значение").clone())
        }
    }
    if kc_tc_proc(procedure, 19) != 1 || StmtKind(kc_tc_proc(procedure, 20)) != StmtKind.Return {
        return gv_reject(*effects, (kc_english() ? "{name}: a global initializer function may only return a constructed value" : "{name}: глобальная фабрика содержит только return с конструкцией значения").clone())
    }
    effects.procedures[procedure] = 1
    statement := kc_sc_item(1, kc_tc_proc(procedure, 17), 0)
    for index in 0..kc_sc_statement(statement, 9) {
        if !gv_pure_expression(*effects, kc_sc_item(0, statement, index)) {
            return false
        }
    }
    effects.procedures[procedure] = 2
    return true
}

fun gv_pure_switch(effects: *GlobalEffects, expression: int) -> bool {
    block := kc_tc_expr(expression, 16)
    if !gv_pure_expression(*effects, kc_sc_statement(block, 1)) {
        return false
    }
    for index in 0..kc_tc_expr(expression, 28) {
        clause := kc_sc_item(2, block, index)
        for item in 0..kc_sc_count(1, clause) {
            pattern := kc_sc_item(3, clause, item)
            if tc_expr_kind(pattern) == ExprKind.Range {
                if !gv_pure_expression(*effects, kc_tc_expr(pattern, 3)) || !gv_pure_expression(*effects, kc_tc_expr(pattern, 4)) {
                    return false
                }
            } else if !gv_pure_expression(*effects, pattern) {
                return false
            }
        }
        if !gv_pure_expression(*effects, tc_switch_arm(expression, index)) {
            return false
        }
    }
    return true
}

fun gv_pure_args(effects: *GlobalEffects, expression: int, resolved: bool) -> bool {
    for index in 0..kc_tc_expr(expression, resolved ? 37 : 12) {
        if !gv_pure_expression(*effects, kc_tc_item(resolved ? 1 : 0, expression, index)) {
            return false
        }
    }
    return true
}

fun gv_pure_call(effects: *GlobalEffects, expression: int) -> bool {
    part switch tc_call_kind(expression) {
    case CallKind.Proc:
        return gv_pure_procedure(*effects, kc_tc_expr(expression, 7)) && gv_pure_args(*effects, expression, true)
    case CallKind.SizeOf:
        return true
    case CallKind.Convert, CallKind.TypeIs:
        return gv_pure_args(*effects, expression, false)
    }
    call := tc_call_kind(expression)
    if call == CallKind.Clone {
        receiver := kc_tc_expr(kc_tc_expr(expression, 3), 3)
        if !gv_pure_expression(*effects, receiver) {
            return false
        }
        if gv_resource(kc_tc_expr(receiver, 2), true, *effects.cloned) {
            return gv_reject(*effects, (kc_english() ? "cloning a resource with custom cleanup" : "клонирование ресурса с пользовательским освобождением"))
        }
        return true
    }
    if call == CallKind.BoxNew {
        return gv_pure_args(*effects, expression, false)
    }
    return gv_reject(*effects, (kc_english() ? "side effect in an initializer. Run it at program startup" : "действие во время инициализации; выполните его при запуске программы"))
}

fun gv_pure_expression(effects: *GlobalEffects, expression: int) -> bool {
    if expression == 0 {
        return true
    }
    if kc_tc_expr(expression, 48) != 0 && gv_resource(kc_tc_expr(expression, 2), false, *effects.dropped) {
        return gv_reject(*effects, (kc_english() ? "custom cleanup for a temporary resource" : "освобождение временного ресурса с пользовательскими действиями"))
    }
    part switch tc_expr_kind(expression) {
    case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean, ExprKind.None, ExprKind.Nil, ExprKind.Procedure:
        return true
    case ExprKind.Switch:
        return gv_pure_switch(*effects, expression)
    case ExprKind.Ident:
        symbol := kc_tc_expr(expression, 8)
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global {
            return gv_reject(*effects, (kc_english() ? "reading or modifying global variable {tc_text(4, symbol)}" : "чтение или изменение глобальной переменной {tc_text(4, symbol)}").clone())
        }
        return true
    case ExprKind.Field, ExprKind.OptionalField:
        return kc_tc_expr(expression, 15) >= 0 || gv_pure_expression(*effects, kc_tc_expr(expression, 3))
    case ExprKind.Index, ExprKind.Binary, ExprKind.Cast, ExprKind.Conditional:
        return gv_pure_expression(*effects, kc_tc_expr(expression, 5)) &&
        gv_pure_expression(*effects, kc_tc_expr(expression, 3)) && gv_pure_expression(*effects, kc_tc_expr(expression, 4))
    case ExprKind.Unary:
        if LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp {
            return gv_reject(*effects, (kc_english() ? "borrowing a mutable location" : "заимствование изменяемого места"))
        }
        return gv_pure_expression(*effects, kc_tc_expr(expression, 3))
    case ExprKind.String, ExprKind.Literal:
        return gv_pure_args(*effects, expression, false)
    case ExprKind.Call:
        return gv_pure_call(*effects, expression)
    }
    return gv_reject(*effects, (kc_english() ? "a global initializer must construct and return a value without side effects" : "глобальная фабрика возвращает конструкцию значения без действий"))
}

fun gv_check_effects() {
    for index in 0..kc_sp_count(12, 0) {
        value := kc_sp_item(10, 0, index)
        if kc_gv_read(value, 3) == 0 {
            continue
        }
        symbol := kc_gv_read(value, 1)
        if TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant || kc_sp_package(kc_tc_symbol(symbol, 19), 1) != 0 {
            continue
        }
        type_id, expression := kc_tc_symbol(symbol, 1), kc_tc_symbol(symbol, 20)
        effects: GlobalEffects
        if sc_has_error(type_id) {
            effects.problem = (kc_english() ? "the initializer can fail. Handle the error at program startup" : "инициализатор возвращает ошибку; обработайте её при запуске программы").clone()
        } else if kc_contains_view(type_id) {
            effects.problem = (kc_english() ? "the result is borrowed. A global needs an owned value" : "результат — заимствованный вид; глобальному значению нужно своё владение").clone()
        } else if gv_pure_expression(*effects, expression) {
            continue
        }
        tc_error(expression, (kc_english() ? "global variable {tc_text(4, symbol)}: {effects.problem}" : "глобальная переменная {tc_text(4, symbol)}: {effects.problem}"))
    }
}

