@safe extern fun kc_vm_read(kind, node, field: int) -> int

@safe extern fun kc_vm_item(kind, node, index: int) -> int

@safe extern fun kc_vm_clone_expr(expression: int) -> int

@safe extern fun kc_vm_expr_copy(output, input: int)

fun kc_static_string_storage(expression: int) -> bool {
    type_id := kc_tc_expr(expression, 2)
    if expression == 0 || (type_id != builtins.text_view && type_id != builtins.string_id) {
        return false
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.String {
        text := tc_text(2, expression)
        for index in 0..text.len {
            if text[index] == '{' {
                return false
            }
        }
        return true
    }
    if kind == ExprKind.Conditional {
        return kc_static_string_storage(kc_tc_expr(expression, 3)) && kc_static_string_storage(kc_tc_expr(expression, 4))
    }
    symbol := kc_tc_expr(expression, 8)
    return kind == ExprKind.Ident && symbol != 0 && (TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant || kc_vm_read(1, symbol, 0) != 0)
}

fun kc_snapshot_argument(expression: int) {
    if kc_static_string_storage(expression) {
        return
    }
    type_id := kc_tc_expr(expression, 2)
    if type_id != 0 && kc_tc_type(type_id, 12) != 0 && !tc_place(expression) {
        kc_use_value(expression, false)
        return
    }
    if type_id != 0 && ((kc_tc_type(type_id, 12) != 0 && !tc_auto_copy(type_id)) || kc_contains_view(type_id)) {
        tc_error(expression, (kc_english() ? "a read argument overlaps a mutation of its source. Save an explicit .clone() before the call" : "читающий аргумент пересекается с изменением источника; сохраните явную .clone() до вызова"))
        return
    }
    if kc_vm_read(2, expression, 0) != 0 || (!tc_auto_copy(type_id) && type_id != builtins.text_view) {
        return
    }
    old := kc_vm_clone_expr(expression)
    kc_use_value(old, false)
    position := ast_expression_at(expression)
    method := ast_named(ExprKind.Field, position, "clone", old)
    copy := ast_call(position, method)
    kc_cv_expression_end(copy, expression)
    tc_set_call_kind(copy, CallKind.Clone)
    kc_tc_expr_set(copy, 2, type_id == builtins.text_view ? builtins.string_id : type_id)
    kc_tc_expr_set(copy, 61, tc_native_text((kc_english() ? "this argument preserves the value before another argument or the call modifies the source" : "аргумент сохраняет значение до изменения источника другим аргументом или вызовом")))
    kc_vm_expr_copy(expression, copy)
    kc_use_value(expression, false)
}

fun kc_expression_has_effect(expression: int) -> bool {
    work: list[int] = {expression}
    for {
        current := work.pop() or break
        if current == 0 {
            continue
        }
        if kc_vm_read(2, current, 1) != 0 {
            return true
        }
        kind := tc_expr_kind(current)
        left := kc_tc_expr(current, 3)
        left_ident := left != 0 && tc_expr_kind(left) == ExprKind.Ident
        numeric_cast := kind == ExprKind.Call && kc_tc_expr(current, 2) == 0 && left_ident && tc_text(1, left).len == 0 && tc_numeric(ti_lookup(tc_text(0, left)))
        type_test := kind == ExprKind.Call && left_ident && tc_text(0, left) == "#is"
        if kind == ExprKind.Call && !tc_argument_only(tc_call_kind(current)) && !numeric_cast && !type_test {
            return true
        }
        if kind == ExprKind.Group || kind == ExprKind.Catch || kind == ExprKind.Fallback || kind == ExprKind.Switch {
            return true
        }
        // Reverse push order keeps the original lhs/rhs/condition/argument walk.
        count := kc_tc_expr(current, 12)
        for count > 0 {
            count -= 1
            work.push(kc_tc_item(0, current, count))
        }
        work.push(kc_tc_expr(current, 5))
        work.push(kc_tc_expr(current, 4))
        work.push(left)
    }
    return false
}

