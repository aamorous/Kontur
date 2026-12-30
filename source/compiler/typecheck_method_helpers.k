@safe extern fun kc_mh_expression(expression, field, value: int, write: bool) -> int

fun tc_builtin_type_literal(initial: int) -> bool {
    expression := initial
    if tc_expr_kind(expression) == ExprKind.Ident && kc_tc_expr(expression, 6) != 0 {
        return true
    }
    for tc_expr_kind(expression) == ExprKind.Index {
        expression = kc_tc_expr(expression, 3)
    }
    if tc_expr_kind(expression) != ExprKind.Ident || tc_text(1, expression).len != 0 {
        return false
    }
    name := tc_text(0, expression)
    return name == "list" || name == "map" || name == "set" || ti_lookup(&name) != 0
}

fun tc_check_place(expression: int, mutating: bool) -> int {
    type_id := kc_typecheck_expr(expression, 0)
    if !tc_place(expression) {
        tc_error(expression, (kc_english() ? "expected a variable, field or element, found a temporary value" : "здесь нужно место (переменная, поле, элемент), а это значение"))
        return type_id
    }
    if mutating && kc_tc_expr(expression, 65) != 0 {
        tc_error(expression, (kc_english() ? "& grants read access. Use * for mutation" : "через & нельзя менять значение. Используйте * для изменения"))
    }
    if mutating && !kc_place_mutable(expression) {
        tc_error(expression, (kc_english() ? "cannot modify {tc_expr_name(expression)}: {move_why_immutable(expression)}" : "{tc_expr_name(expression)} нельзя менять: {move_why_immutable(expression)}"))
    }
    left := kc_tc_expr(expression, 3)
    owner := kc_tc_expr(left, 2)
    if mutating && tc_expr_kind(expression) == ExprKind.Field && owner != 0 && tc_kind(owner) == TcTypeKind.Struct && kc_tc_type(owner, 27) != 0 {
        tc_need_unsafe(expression, (kc_english() ? "{tc_expr_name(left)}.ptr = ... would replace a resource pointer without releasing the old one" : "{tc_expr_name(left)}.ptr = ... — другой указатель в ресурсе (старый не отпущен)"))
    }
    return type_id
}

fun tc_clone_result_type(type_id: int) -> int {
    if type_id == builtins.text_view {
        return builtins.string_id
    }
    if tc_kind(type_id) == TcTypeKind.Option {
        return ti_type(TcTypeKind.Option, tc_clone_result_type(kc_tc_type(type_id, 1)))
    }
    return ti_unview(type_id)
}

fun kc_typecheck_explicit_string_gets(expression: int) {
    if expression == 0 {
        return
    }
    kind := tc_expr_kind(expression)
    left := kc_tc_expr(expression, 3)
    if kind == ExprKind.Call && left != 0 && tc_expr_kind(left) == ExprKind.Field && tc_text(0, left) == "get" {
        _ = kc_mh_expression(expression, 3, 1, true)
    }
    if kind == ExprKind.Fallback || kind == ExprKind.Conditional || kind == ExprKind.Group {
        kc_typecheck_explicit_string_gets(left)
        kc_typecheck_explicit_string_gets(kc_tc_expr(expression, 4))
    }
}

fun tc_get_result(expression, element: int, how: &string) -> int {
    if kc_mh_expression(expression, 0, 0, false) != 0 || kc_tc_expr(expression, 38) != 0 {
        return ti_type(TcTypeKind.Option, element)
    }
    if element == builtins.string_id {
        _ = kc_mh_expression(expression, 3, 1, true)
        return ti_type(TcTypeKind.Option, builtins.text_view)
    }
    if tc_auto_copy(element) {
        return ti_type(TcTypeKind.Option, element)
    }
    if kc_tc_type(element, 12) != 0 {
        call_kind := tc_call_kind(expression)
        copy := call_kind == CallKind.MapGet ? (kc_english() ? "m[k].clone() (use m.remove(k) to take the value)" : "m[k].clone() (вынуть — m.remove(k))") : (call_kind == CallKind.PoolGet ? (kc_english() ? "p[h].clone() (use p.remove(h) to take the value)" : "p[h].clone() (вынуть — p.remove(h))") : "xs[i].clone()")
        tc_error(expression, (kc_english() ? "get borrows its result and {tc_name(element)} owns memory. Use if v := &{how} {{ ... }}, {how}?.field or copy it with {copy}" : "get смотрит на значение, а не копирует, а {tc_name(element)} владеет памятью: if v := &{how} {{ ... }} (смотрит), {how}?.поле, копия — {copy}"))
    }
    return ti_type(TcTypeKind.Option, element)
}

fun kc_typecheck_handle_argument(argument, pool_type: int) {
    expected := ti_type(TcTypeKind.Handle, kc_tc_type(pool_type, 1))
    actual := kc_typecheck_expr(argument, expected)
    tc_used(argument)
    if actual != expected && kc_tc_type(actual, 13) != expected {
        tc_error(argument, (kc_english() ? "expected a {tc_name(expected)} handle, got {tc_name(actual)}" : "нужна ручка {tc_name(expected)}, а здесь {tc_name(actual)}"))
    }
}

fun tc_moves_from_place(expression, place: int) -> bool {
    if expression == 0 || tc_expr_kind(expression) == ExprKind.Procedure {
        return false
    }
    if kc_ca_metadata(expression, 10, 0) != 0 {
        source := kc_bf_root_path(0)
        if kc_place_path(expression, source) && borrow_paths_overlap(place, source) {
            return true
        }
    }
    if tc_moves_from_place(kc_tc_expr(expression, 3), place) || tc_moves_from_place(kc_tc_expr(expression, 4), place) || tc_moves_from_place(kc_tc_expr(expression, 5), place) {
        return true
    }
    for index in 0..kc_tc_expr(expression, 12) {
        if tc_moves_from_place(kc_tc_item(0, expression, index), place) {
            return true
        }
    }
    return false
}

fun tc_holds_thread(type_id: int, seen: &list[int]) -> bool {
    if type_id == 0 {
        return false
    }
    for previous in &seen {
        if previous == type_id {
            return false
        }
    }
    path := seen.clone()
    path.push(type_id)
    switch tc_kind(type_id) {
    case TcTypeKind.Thread, TcTypeKind.Future:
        return true
    case TcTypeKind.Result:
        return tc_holds_thread(kc_tc_type(type_id, 1), &path) || tc_holds_thread(kc_tc_type(type_id, 2), &path)
    case TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Option, TcTypeKind.Pool, TcTypeKind.Map, TcTypeKind.Box, TcTypeKind.View:
        return tc_holds_thread(kc_tc_type(type_id, 1), &path)
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_tc_type(type_id, 23) {
            if tc_holds_thread(kc_tc_field(type_id, index, 0), &path) {
                return true
            }
        }
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            if tc_holds_thread(kc_tc_item(6, type_id, index), &path) {
                return true
            }
        }
    default:
    }
    return false
}

fun tc_holds_resource(type_id: int, seen: &list[int]) -> int {
    if type_id == 0 {
        return 0
    }
    for previous in &seen {
        if previous == type_id {
            return 0
        }
    }
    path := seen.clone()
    path.push(type_id)
    switch tc_kind(type_id) {
    case TcTypeKind.Result:
        resource := tc_holds_resource(kc_tc_type(type_id, 1), &path)
        return resource != 0 ? resource : tc_holds_resource(kc_tc_type(type_id, 2), &path)
    case TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Option, TcTypeKind.Pool, TcTypeKind.Box, TcTypeKind.View, TcTypeKind.Map:
        return tc_holds_resource(kc_tc_type(type_id, 1), &path)
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        if kc_tc_type(type_id, 27) != 0 || kc_tc_type(type_id, 26) != 0 {
            return type_id
        }
        for index in 0..kc_tc_type(type_id, 23) {
            resource := tc_holds_resource(kc_tc_field(type_id, index, 0), &path)
            if resource != 0 {
                return resource
            }
        }
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            resource := tc_holds_resource(kc_tc_item(6, type_id, index), &path)
            if resource != 0 {
                return resource
            }
        }
    default:
    }
    return 0
}

