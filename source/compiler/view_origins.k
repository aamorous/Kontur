fun vc_root(origin, symbol: int) {
    kc_vc_origin_add(origin, kc_bf_root_path(symbol))
}

fun vc_dies(origin, expression: int) {
    kc_vc_origin_flag(origin, true, ast_expression_at(expression))
}

fun vc_selector_path(original: int, suffix: &string) -> int {
    path := kc_bf_root_path(0)
    kc_ep_path_copy(path, original)
    first := 0
    for at in 0..suffix.len + 1 {
        if at == suffix.len || suffix[at] == '.' {
            if at > first {
                kc_ep_path_append(path, tc_native_text(suffix[first..at]))
            }
            first = at + 1
        }
    }
    return path
}

// Signature paths are produced internally as a nonnegative parameter index,
// colon, then dot-separated field selectors. Compare their bytes directly.
fun vc_suffix(path: &string, parameter: int) -> string? {
    at, number := 0, 0
    for at < path.len && path[at] >= '0' && path[at] <= '9' {
        number = number * 10 + int(path[at] - '0')
        at += 1
    }
    if number != parameter || at >= path.len || path[at] != ':' {
        return none
    }
    return path[at + 1..].clone()
}

fun vc_origin(expression: int, part: int = -1) -> int {
    origin := kc_vc_new_origin()
    type_id := kc_tc_expr(expression, 2)
    if expression == 0 || type_id == 0 {
        return origin
    }
    kind := tc_expr_kind(expression)
    left := kc_tc_expr(expression, 3)
    right := kc_tc_expr(expression, 4)
    left_type := kc_tc_expr(left, 2)
    if kind == ExprKind.Field && left != 0 && builtins.reflect_field != 0 && left_type == builtins.reflect_field {
        return origin
    }
    memory := kc_tc_expr(expression, 45)
    if memory != 0 {
        return vc_origin(memory)
    }
    arena_symbol := kc_tc_expr(expression, 44)
    if arena_symbol != 0 {
        vc_root(origin, arena_symbol)
        return origin
    }
    symbol := kc_tc_expr(expression, 8)
    if kind == ExprKind.Ident && symbol != 0 && kc_vc_read(0, symbol, 2) != 0 && type_id == builtins.text_view {
        vc_root(origin, kc_vc_read(0, symbol, 2))
        return origin
    }
    part switch kind {
    case ExprKind.Integer, ExprKind.Float, ExprKind.String, ExprKind.Boolean, ExprKind.None, ExprKind.Nil:
        return origin
    case ExprKind.Literal:
        borrowed := kc_tc_expr(expression, 32) != 0
        if !kc_contains_view(type_id) && !borrowed {
            kc_vc_origin_flag(origin, kc_tc_type(type_id, 12) != 0, ast_expression_at(expression))
            return origin
        }
        for index in 0..kc_tc_expr(expression, 12) {
            argument := kc_tc_item(0, expression, index)
            own_arena, address_field := false, false
            for field in 0..kc_tc_expr(expression, 37) {
                if kc_tc_item(1, expression, field) == argument {
                    own_arena = own_arena || kc_tc_field(type_id, field, 2) != 0
                    address_field = address_field || kc_contains_view(kc_tc_field(type_id, field, 0))
                }
            }
            argument_type := kc_tc_expr(argument, 2)
            if borrowed && !address_field && tc_auto_copy(argument_type) && !kc_contains_view(argument_type) {
                continue
            }
            if !own_arena {
                kc_merge_origin(origin, vc_origin(argument))
            }
        }
        if borrowed && tc_kind(type_id) == TcTypeKind.List && kc_tc_expr(expression, 12) != 0 {
            vc_dies(origin, expression)
        }
        return origin
    case ExprKind.Ident, ExprKind.Field, ExprKind.Index:
        if tc_place(expression) {
            path := vc_place(expression)
            if path == 0 {
                return kind == ExprKind.Field || kind == ExprKind.Index ? vc_origin(left) : origin
            }
            source_memory := kc_arena_string_memory(expression)
            if source_memory != 0 {
                mapped := vc_place(source_memory)
                if mapped != 0 {
                    path = mapped
                }
            }
            root := kc_ep_read(0, path, 0)
            existing := kc_vc_origin_of(root)
            if existing != 0 {
                kc_merge_origin(origin, existing)
                return origin
            }
            root_kind := TcSymbolKind(kc_tc_symbol(root, 0))
            if root_kind == TcSymbolKind.Constant || (root_kind == TcSymbolKind.Global && kc_contains_view(kc_tc_symbol(root, 1))) {
                return origin
            }
            kc_vc_origin_add(origin, path)
            return origin
        }
        if kind == ExprKind.Ident || (kind == ExprKind.Field && kc_tc_expr(expression, 15) >= 0) {
            return origin
        }
        kc_merge_origin(origin, vc_origin(left))
        if left_type != 0 && kc_tc_type(left_type, 12) != 0 && !tc_place(left) {
            vc_dies(origin, expression)
        }
        return origin
    case ExprKind.OptionalField:
        if tc_expr_kind(left) == ExprKind.Call {
            tag := tc_call_kind(left)
            if tc_get_call(tag) {
                return vc_origin(kc_tc_expr(kc_tc_expr(left, 3), 3))
            }
        }
        return vc_origin(left)
    case ExprKind.Switch:
        block := kc_tc_expr(expression, 16)
        for index in 0..kc_sc_statement(block, 19) {
            arm := kc_switch_arm(block, kc_sc_item(2, block, index))
            if arm != 0 {
                kc_merge_origin(origin, vc_origin(arm, part))
            }
        }
        return origin
    case ExprKind.Conditional:
        kc_merge_origin(origin, vc_origin(left))
        kc_merge_origin(origin, vc_origin(right))
        return origin
    case ExprKind.Catch:
        return vc_origin(left, part)
    case ExprKind.Unbox:
        if left != 0 && left_type != 0 && tc_kind(left_type) == TcTypeKind.View {
            return vc_origin(left)
        }
    case ExprKind.Unary:
        if ast_address_of(expression) {
            return vc_origin(left)
        }
    case ExprKind.Fallback:
        kc_merge_origin(origin, vc_origin(left, part))
        kc_merge_origin(origin, vc_origin(right, part))
        return origin
    case ExprKind.Call:
        tag := tc_call_kind(expression)
        if tag == CallKind.ResultOk || tag == CallKind.ResultFail {
            payload := kc_tc_type(type_id, tag == CallKind.ResultOk ? 1 : 2)
            if !kc_contains_view(payload) {
                return origin
            }
            tuple := tag == CallKind.ResultOk && tc_kind(payload) == TcTypeKind.Tuple && kc_tc_expr(expression, 12) > 1
            for index in 0..kc_tc_expr(expression, 12) {
                if !tuple || (index < kc_tc_type(payload, 23) && kc_contains_view(kc_tc_field(payload, index, 0))) {
                    kc_merge_origin(origin, vc_origin(kc_tc_item(0, expression, index)))
                }
            }
            return origin
        }
        if tag == CallKind.TempFormat {
            vc_root(origin, loan_temp)
            return origin
        }
        if tc_get_call(tag) {
            if kc_contains_view(type_id) {
                kc_merge_origin(origin, vc_origin(kc_tc_expr(left, 3)))
                return origin
            }
        } else if tag == CallKind.Convert {
            if kc_tc_expr(expression, 12) == 1 {
                kc_merge_origin(origin, vc_origin(kc_tc_item(0, expression, 0)))
            }
            return type_id == builtins.string_id ? kc_vc_new_origin() : origin
        } else if tc_procedure_call(tag) && kc_contains_view(type_id) {
            callee := kc_tc_expr(expression, 7)
            slot := callee != 0 && part >= 0 && part < kc_vc_read(7, callee, 0) ? kc_vc_item(7, callee, part) : 0
            from := slot != 0 ? kc_vc_view_from(slot, true) : kc_vc_view_from(callee, false)
            paths := slot != 0 ? kc_vc_read(8, slot, 0) : kc_vc_read(7, callee, 1)
            result_type := part >= 0 && tc_kind(type_id) == TcTypeKind.Tuple && part < kc_tc_type(type_id, 23) ? kc_tc_field(type_id, part, 0) : type_id
            address := tc_address_view_result(result_type)
            for index in 0..kc_tc_expr(expression, 37) {
                argument := kc_tc_item(1, expression, index)
                if argument != 0 && ast_address_of(argument) {
                    argument = kc_tc_expr(argument, 3)
                }
                if callee != 0 && kc_vc_read(7, callee, 2) != 0 && (index >= 64 || (from >> u64(index) & 1) == 0) {
                    continue
                }
                argument_type := kc_tc_expr(argument, 2)
                if address && argument != 0 && !tc_place(argument) && !kc_contains_view(argument_type) {
                    vc_dies(origin, argument)
                }
                if argument != 0 && callee != 0 && kc_vc_read(9, paths, 0) != 0 {
                    suffixes: list[string]
                    whole := false
                    for path_index in 0..kc_vc_read(9, paths, 0) {
                        text := tc_text(11, kc_vc_item(9, paths, path_index))
                        if suffix := vc_suffix(&text, index) {
                            if suffix.len == 0 {
                                whole = true
                            }
                            suffixes.push(suffix.take())
                        }
                    }
                    argument_path := !whole && suffixes.len != 0 ? vc_place(argument) : 0
                    if argument_path != 0 {
                        root := kc_ep_read(0, argument_path, 0)
                        if kc_vc_origin_of(root) == 0 && !(TcSymbolKind(kc_tc_symbol(root, 0)) == TcSymbolKind.Global && kc_contains_view(kc_tc_symbol(root, 1))) {
                            for suffix in &suffixes {
                                kc_vc_origin_add(origin, vc_selector_path(argument_path, suffix))
                            }
                            continue
                        }
                    }
                }
                if argument != 0 && (address || kc_shares_memory(argument_type)) {
                    kc_merge_origin(origin, vc_origin(argument))
                }
            }
            return origin
        }
    default:
    }
    if kc_tc_type(type_id, 12) != 0 {
        vc_dies(origin, expression)
    }
    return origin
}

fun kc_inferred_string_needs_owner(expression: int) -> bool = kc_vc_read(2, vc_origin(expression), 1) != 0

