@safe extern fun kc_da_read(kind, node, field: int) -> int

@safe extern fun kc_da_write(kind, node, field, value: int)

@safe extern fun kc_da_append(kind, node, value: int)

@safe extern fun kc_da_alias(symbol, path: int)

@safe extern fun kc_da_value(statement, index, expression: int)

@safe extern fun kc_da_warning(position, message: int)

// Named dependencies in other compiler components. These are not storage APIs:
// type layout is still native, the remaining entries dispatch to the owning
// Kontur type, expression, ownership and parallel passes when composed.
@safe extern fun kc_da_type_bytes(type_id: int) -> int

struct DaParts {
    valid: bool
    types: list[int]
}

fun da_parts(type_id, count: int) -> DaParts {
    result: DaParts
    if tc_kind(type_id) == TcTypeKind.Tuple {
        if kc_tc_type(type_id, 23) != count {
            return result
        }
        for index in 0..count {
            result.types.push(kc_tc_field(type_id, index, 0))
        }
        result.valid = true
    } else if tc_kind(type_id) == TcTypeKind.Option && count == 2 {
        statement := sc_context(0)
        at := statement != 0 ? kc_sc_position(1, statement) : kc_sp_make_position(0, 0, 0)
        kc_vm_require_empty(kc_tc_type(type_id, 1), at, tc_native_text((kc_english() ? "splitting T? into a value and bool would create an empty T for none. Use an if binding or or" : "разбор T? на значение и bool создаёт пустой T при none; используйте if binding или or")))
        result.types.push(kc_tc_type(type_id, 1))
        result.types.push(builtins.bool_id)
        result.valid = true
    }
    return result
}

fun kc_result_error_type(type_id: int) -> int = type_id != 0 && tc_kind(type_id) == TcTypeKind.Result ? kc_tc_type(type_id, 2) : 0

fun kc_has_error(type_id: int) -> bool = type_id != 0 && tc_kind(type_id) == TcTypeKind.Result

fun kc_warn_discard(type_id, position: int) {
    if kc_da_read(3, 0, 0) == 0 || kc_da_read(3, 0, 1) == 0 || !kc_has_error(type_id) {
        return
    }
    for index in 0..kc_da_read(3, 0, 2) {
        if kc_da_read(4, index, 0) != 0 && vs_same_position(kc_da_read(4, index, 1), position) {
            return
        }
    }
    kc_da_warning(position, tc_native_text((kc_english() ? "discarded T or E result. Handle fail or propagate the error with ?" : "результат T or E отброшен. Обработайте fail или передайте ошибку через ?")))
}

fun da_string_type(statement, value: int) -> int {
    if kc_sc_statement(statement, 7) != 0 {
        return builtins.text_view
    }
    type_id := kc_tc_expr(value, 2)
    if kc_vf_statement_type(statement) == 0 && type_id == builtins.string_id && tc_place(value) &&
    (tc_expr_kind(value) != ExprKind.Ident || (kc_tc_expr(value, 8) != 0 && kc_tc_symbol(kc_tc_expr(value, 8), 3) != 0)) {
        return builtins.text_view
    }
    if kc_vf_statement_type(statement) == 0 && type_id == builtins.text_view && !(tc_expr_kind(value) == ExprKind.Call && tc_temporary_string(value)) {
        return kc_inferred_string_needs_owner(value) ? builtins.string_id : builtins.text_view
    }
    return builtins.string_id
}

fun da_moved_into(value, destination, reason, line: int, operation: &string) {
    if kc_vm_read(2, value, 1) == 0 {
        return
    }
    kc_da_write(1, value, 0, 1)
    target := tc_text(11, destination)
    name := tc_text(0, value)
    suffix := reason != 0 ? (kc_english() ? " because {tc_text(11, reason)}" : ", потому что {tc_text(11, reason)}") : ""
    symbol := kc_tc_expr(value, 8)
    kc_da_write(2, symbol, 3, tc_native_text((kc_english() ? "{target} {operation} {name}.clone()|in {target} (line {line}){suffix}" : "{target} {operation} {name}.clone()|в {target} (строка {line}){suffix}")))
    kc_da_write(2, symbol, 4, kc_vs_read(4, kc_sc_position(0, value), 1))
}

fun da_looks(statement, value, type_id: int) -> bool = kc_sc_statement(statement, 7) != 0 && kc_tc_expr(value, 2) != 0 && kc_tc_expr(value, 2) == type_id && tc_place(value)

fun da_tok_text(token: LexKind) -> string {
    switch token {
    case LexKind.PlusAssign:
        return "+="
    case LexKind.MinusAssign:
        return "-="
    case LexKind.StarAssign:
        return "*="
    case LexKind.SlashAssign:
        return "/="
    case LexKind.PercentAssign:
        return "%="
    case LexKind.AmpAssign:
        return "&="
    case LexKind.PipeAssign:
        return "|="
    case LexKind.CaretAssign:
        return "^="
    case LexKind.ShlAssign:
        return "<<="
    case LexKind.ShrAssign:
        return ">>="
    case LexKind.PlusWrapAssign:
        return "+%="
    case LexKind.MinusWrapAssign:
        return "-%="
    case LexKind.StarWrapAssign:
        return "*%="
    case LexKind.PlusWrap:
        return "+%"
    case LexKind.MinusWrap:
        return "-%"
    case LexKind.StarWrap:
        return "*%"
    default:
        return "="
    }
}

fun kc_stored_into(destination, value: int) {
    path := vc_place(destination)
    if path != 0 && kc_contains_view(kc_tc_expr(destination, 2)) {
        kc_view_stored_part(kc_ep_read(0, path, 0), value, -1)
    }
}

fun kc_stored_into_part(destination, value, part: int) {
    path := vc_place(destination)
    if path != 0 && kc_contains_view(kc_tc_expr(destination, 2)) {
        kc_view_stored_part(kc_ep_read(0, path, 0), value, part)
    }
}

fun kc_given_back(destination: int) {
    symbol := kc_tc_expr(destination, 8)
    if tc_expr_kind(destination) == ExprKind.Ident && symbol != 0 && kc_tc_symbol(symbol, 4) != 0 {
        kc_mv_moved_set(kc_tc_symbol(symbol, 8), false)
    }
}

fun kc_arena_assign(destination, type_id: int) {
    if type_id == builtins.arena_id {
        tc_error(destination, (kc_english() ? "cannot assign an arena because its contents would lose their storage. Use {tc_expr_name(destination)}.reset() to release everything" : "арену не присвоить: то, что в ней, осталось бы без памяти; освободить всё — {tc_expr_name(destination)}.reset()"))
    } else if ((tc_expr_kind(destination) == ExprKind.Ident && kc_tc_expr(destination, 8) != 0 && kc_da_read(2, kc_tc_expr(destination, 8), 0) != 0) || vc_arena_field(destination) >= 0) && !tc_string(type_id) {
        name := tc_expr_name(destination)
        tc_error(destination, (kc_english() ? "{name} belongs to an arena. Use {name}.clear() and push to refill it" : "{name} живёт в арене: другой список ему не присвоить; заново — {name}.clear() и push"))
    }
}

fun kc_check_assign_places(statement: int) {
    for index in 0..kc_ob_read(4, statement, 2) {
        destination := kc_ob_item(3, statement, index)
        if da_discard(destination) {
            continue
        }
        tc_set_context(0, tc_expr_kind(destination) == ExprKind.Ident ? 1 : 0)
        type_id := tc_check_place(destination, true)
        tc_set_context(0, 0)
        kc_arena_assign(destination, type_id)
    }
}

fun da_discard(expression: int) -> bool = tc_expr_kind(expression) == ExprKind.Ident && tc_text(0, expression) == "_"

fun da_after(value: int) -> int {
    ending := kc_vs_read(3, value, 0)
    if kc_vs_read(4, ending, 1) > 0 {
        return ending
    }
    at := kc_sc_position(0, value)
    return kc_sp_make_position(kc_vs_read(4, at, 1), 1 << 20, kc_vs_read(4, at, 0))
}

fun da_integer_divisor(value, position: int) {
    if divisor := ce_integer(value) {
        if divisor == 0 {
            vm_error(position, (kc_english() ? "division by zero" : "деление на ноль"))
        }
    }
}

