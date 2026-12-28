fun tc_constant_layout(type_id: int) -> bool {
    if type_id == 0 || kc_tc_type(type_id, 31) != 0 || kc_tc_type(type_id, 30) != 0 || kc_tr_type(type_id, 1) != 0 {
        return false
    }
    if kc_tc_type(type_id, 13) != 0 {
        return tc_constant_layout(kc_tc_type(type_id, 13))
    }
    kind := tc_kind(type_id)
    if tc_numeric(type_id) || tc_algebra(type_id) || type_id == builtins.bool_id || kind == TcTypeKind.Enum || kind == TcTypeKind.Pointer || kind == TcTypeKind.Procedure || kind == TcTypeKind.Box || kind == TcTypeKind.Handle || kind == TcTypeKind.Str || kind == TcTypeKind.String || kind == TcTypeKind.List || kind == TcTypeKind.Map || kind == TcTypeKind.Pool || kind == TcTypeKind.Set {
        return true
    }
    if kind == TcTypeKind.Array || kind == TcTypeKind.Option {
        return tc_constant_layout(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Result {
        payload := kc_tc_type(type_id, 1)
        return (payload == builtins.void_id || tc_constant_layout(payload)) && tc_constant_layout(kc_tc_type(type_id, 2))
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple || kind == TcTypeKind.Union {
        for index in 0..kc_tc_type(type_id, 23) {
            if !tc_constant_layout(kc_tc_field(type_id, index, 0)) {
                return false
            }
        }
        for index in 0..kc_tc_type(type_id, 19) {
            if !tc_constant_layout(kc_tc_item(6, type_id, index)) {
                return false
            }
        }
        return true
    }
    return false
}

fun tc_stack_size_known(type_id: int) -> bool {
    if type_id == 0 {
        return false
    }
    if kc_tc_type(type_id, 13) != 0 {
        return tc_stack_size_known(kc_tc_type(type_id, 13))
    }
    if kc_tc_type(type_id, 30) != 0 {
        return false
    }
    kind := tc_kind(type_id)
    if tc_numeric(type_id) || tc_algebra(type_id) || type_id == builtins.bool_id || kind == TcTypeKind.Enum || kind == TcTypeKind.Pointer || kind == TcTypeKind.Procedure || kind == TcTypeKind.Box || kind == TcTypeKind.Handle || kind == TcTypeKind.Str || kind == TcTypeKind.String {
        return true
    }
    if kind == TcTypeKind.Array || kind == TcTypeKind.Option {
        return tc_stack_size_known(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Result {
        payload := kc_tc_type(type_id, 1)
        return (payload == builtins.void_id || tc_stack_size_known(payload)) && tc_stack_size_known(kc_tc_type(type_id, 2))
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if !tc_stack_size_known(kc_tc_field(type_id, index, 0)) {
                return false
            }
        }
        return true
    }
    if kind == TcTypeKind.Union {
        for index in 0..kc_tc_type(type_id, 19) {
            if !tc_stack_size_known(kc_tc_item(6, type_id, index)) {
                return false
            }
        }
        return true
    }
    return false
}

fun tc_is_constant(expression: int) -> bool {
    kind := tc_expr_kind(expression)
    type_id := kc_tc_expr(expression, 2)
    if type_id != 0 && kc_tc_type(type_id, 5) != 0 && (kind == ExprKind.Binary || kind == ExprKind.Unary) && kc_tc_expr(expression, 13) == 0 {
        return false
    }
    switch kind {
    case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean, ExprKind.None, ExprKind.Nil:
        return true
    case ExprKind.String:
        return kc_tc_expr(expression, 9) == 0
    case ExprKind.Ident:
        symbol := tc_lookup_ident(expression)
        return symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant
    case ExprKind.Binary:
        return tc_is_constant(kc_tc_expr(expression, 3)) && tc_is_constant(kc_tc_expr(expression, 4))
    case ExprKind.Unary:
        return LexKind(kc_tc_expr(expression, 1)) != LexKind.Amp && tc_is_constant(kc_tc_expr(expression, 3))
    case ExprKind.Literal:
        for index in 0..kc_tc_expr(expression, 12) {
            if !tc_is_constant(kc_tc_item(0, expression, index)) {
                return false
            }
        }
        return true
    case ExprKind.Conditional:
        return false
    case ExprKind.Field:
        left := kc_tc_expr(expression, 3)
        return tc_expr_kind(left) == ExprKind.Ident && tc_lookup_ident(left) != 0 && TcSymbolKind(kc_tc_symbol(tc_lookup_ident(left), 0)) == TcSymbolKind.Type
    case ExprKind.Call:
        callee := kc_tc_expr(expression, 3)
        if callee != 0 && tc_expr_kind(callee) == ExprKind.Ident {
            name := tc_text(0, callee)
            if name == "#is" {
                _ = kc_typecheck_expr(expression, 0)
                argument := kc_tc_item(0, expression, 0)
                return kc_tc_expr(expression, 26) < 0 && kc_tc_type(kc_tc_expr(argument, 2), 12) == 0 && tc_is_constant(argument)
            }
            if (name == "size_of" || name == "align_of" || name == "offset_of") && tc_lookup_name(tc_native_text(&name), tc_context(18), false) == 0 {
                _ = kc_typecheck_expr(expression, 0)
                target := kc_tc_expr(expression, 24)
                return target != 0 && tc_constant_layout(target)
            }
        }
        return false
    default:
        return false
    }
}

