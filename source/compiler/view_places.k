@safe extern fun kc_vc_read(kind, node, field: int) -> int

@safe extern fun kc_vc_item(kind, node, index: int) -> int

@safe extern fun kc_vc_new_origin() -> int

@safe extern fun kc_vc_origin_add(origin, path: int)

@safe extern fun kc_vc_origin_flag(origin: int, dies: bool, position: int)

fun kc_vc_origin_of(symbol: int) -> int = loan_tables[loan_frame].origins.get(symbol) or 0

@safe extern fun kc_vc_view_from(node: int, slot: bool) -> u64

@safe extern fun kc_vc_part(kind: int) -> int

fun vc_arena_field(expression: int) -> int {
    field := kc_tc_expr(expression, 26)
    type_id := kc_tc_expr(kc_tc_expr(expression, 3), 2)
    if tc_expr_kind(expression) != ExprKind.Field || field < 0 || type_id == 0 || tc_kind(type_id) != TcTypeKind.Struct {
        return -1
    }
    return kc_tc_field(type_id, field, 2) != 0 ? field : -1
}

fun kc_arena_string_memory(expression: int) -> int {
    field := vc_arena_field(expression)
    if field < 0 {
        return 0
    }
    left := kc_tc_expr(expression, 3)
    type_id := kc_tc_expr(left, 2)
    if !tc_string(kc_tc_field(type_id, field, 0)) {
        return 0
    }
    memory := kc_tc_field(type_id, field, 2) - 1
    return ast_field(expression, left, memory, kc_vc_read(10, type_id, memory), builtins.arena_id)
}

fun kc_place_path(expression, output: int) -> bool {
    current := expression
    suffixes: list[int]
    for current != 0 {
        kind := tc_expr_kind(current)
        left := kc_tc_expr(current, 3)
        part switch kind {
        case ExprKind.Ident:
            symbol := kc_tc_expr(current, 8)
            if symbol == 0 {
                return false
            }
            if kc_vc_read(0, symbol, 0) != 0 {
                kc_ep_path_copy(output, kc_vc_read(0, symbol, 1))
            } else {
                symbol_kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
                if symbol_kind != TcSymbolKind.Variable && symbol_kind != TcSymbolKind.Parameter && symbol_kind != TcSymbolKind.Global {
                    return false
                }
                kc_ep_path_copy(output, kc_bf_root_path(symbol))
            }
            count := suffixes.len
            for count > 0 {
                count -= 1
                kc_ep_path_append(output, suffixes[count])
            }
            return true
        case ExprKind.Field:
            field := kc_tc_expr(current, 26)
            if field < 0 && field != -2 {
                return false
            }
            suffixes.push(field == -2 ? kc_vc_part(2) : kc_vc_read(3, current, 0))
            current = left
        case ExprKind.Index:
            type_id := kc_tc_expr(left, 2)
            type_kind := tc_kind(type_id)
            if type_id == 0 || (type_kind != TcTypeKind.List && type_kind != TcTypeKind.Array && type_kind != TcTypeKind.Map && type_kind != TcTypeKind.Pool) {
                return false
            }
            suffixes.push(kc_vc_part(0))
            current = left
        case ExprKind.Unbox:
            suffixes.push(kc_vc_part(1))
            current = left
        case ExprKind.Unary:
            if !ast_address_of(current) {
                return false
            }
            current = left
        default:
            return false
        }
    }
    return false
}

fun vc_place(expression: int) -> int {
    output := kc_bf_root_path(0)
    return kc_place_path(expression, output) ? output : 0
}

fun kc_pool_remove_current(receiver, handle: int) -> int {
    symbol := kc_tc_expr(handle, 8)
    if tc_expr_kind(handle) != ExprKind.Ident || symbol == 0 {
        return 0
    }
    path := vc_place(receiver)
    if path == 0 {
        return 0
    }
    count := kc_vc_read(4, 0, 0)
    for count > 0 {
        count -= 1
        statement := kc_vc_item(4, 0, count)
        if statement == 0 || ast_statement_kind(statement) != StmtKind.Range {
            continue
        }
        iterator := kc_sc_statement(statement, 47)
        type_id := kc_tc_expr(iterator, 2)
        if type_id == 0 || tc_kind(type_id) != TcTypeKind.Pool || kc_sc_statement(statement, 50) != symbol {
            continue
        }
        iter_path := vc_place(iterator)
        if iter_path != 0 && kc_ep_read(0, path, 1) == kc_ep_read(0, iter_path, 1) && kc_effect_path_prefix(path, iter_path) {
            return kc_sc_statement(statement, 48)
        }
    }
    return 0
}

fun kc_merge_origin(output, incoming: int) {
    for index in 0..kc_vc_read(2, incoming, 0) {
        path := kc_vc_item(2, incoming, index)
        found := false
        for previous in 0..kc_vc_read(2, output, 0) {
            candidate := kc_vc_item(2, output, previous)
            if kc_vc_read(1, path, 0) == kc_vc_read(1, candidate, 0) && kc_ep_read(0, path, 1) == kc_ep_read(0, candidate, 1) && kc_effect_path_prefix(path, candidate) {
                found = true
                break
            }
        }
        if !found {
            kc_vc_origin_add(output, path)
        }
    }
    if kc_vc_read(2, incoming, 1) != 0 && kc_vc_read(2, output, 1) == 0 {
        kc_vc_origin_flag(output, true, kc_vc_read(2, incoming, 2))
    }
}

