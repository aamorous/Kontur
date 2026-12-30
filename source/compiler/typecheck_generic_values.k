tr_constants: map[int, int]

@safe extern fun kc_tr_generic_value(type_id: int) -> int

@safe extern fun kc_tr_generic_const(type_id: int) -> bool

@safe extern fun kc_tr_set_constant(type_id, value: int)

@safe extern fun kc_tr_constraint(parameter, field: int) -> int

fun tr_identifier(node: int) -> int {
    identifier := tr_origin(node)
    kc_tc_expr_set(identifier, 60, kc_tr_node(node, 1, 0))
    kc_tc_expr_set(identifier, 62, kc_tr_node(node, 2, 0))
    return identifier
}

@safe extern fun kc_tr_generic_symbol_value(symbol, literal: int)

@safe extern fun kc_tr_struct_parameter(type_id, index: int) -> int

fun tr_generic_constant(value: int) -> int {
    cached := tr_constants.get(value) or 0
    if cached != 0 {
        return cached
    }
    t := ti_create(TcTypeKind.Int, "{value}", "")
    kc_tr_set_constant(t, value)
    tr_constants[value] = t
    return t
}

fun tr_generic_argument(parameter, node: int) -> int {
    if kc_tr_constraint(parameter, 0) == 0 {
        return kc_typecheck_resolve_type(node)
    }
    expression := kc_tr_node(node, 4, 0)
    name := tr_name(node)
    parameter_name := tc_text(11, kc_tr_constraint(parameter, 1))
    if expression == 0 && name.len != 0 && name[0] == '#' {
        number := tc_unsigned_literal(name[1..])
        if !number.valid || number.value > u64(9223372036854775807) {
            tr_error(node, (kc_english() ? "const parameter {parameter_name}: value does not fit in int" : "const-параметр {parameter_name}: значение не помещается в int"))
            return tr_generic_constant(0)
        }
        return tr_generic_constant(int(number.value))
    }
    if expression == 0 && kc_tr_node(node, 3, 0) == 0 {
        expression = tr_identifier(node)
    }
    if expression == 0 {
        tr_error(node, (kc_english() ? "const parameter {parameter_name} requires a constant int" : "const-параметр {parameter_name}: нужно постоянное значение типа int"))
        return tr_generic_constant(0)
    }
    if kc_tc_expr(expression, 2) == 0 {
        _ = kc_typecheck_expr(expression, builtins.int_id)
    }
    if value := ce_evaluate_integer(expression) {
        return tr_generic_constant(value)
    }
    tr_error(node, (kc_english() ? "const parameter {parameter_name} requires a constant int without overflow" : "const-параметр {parameter_name}: нужно постоянное значение типа int без переполнения"))
    return tr_generic_constant(0)
}

fun kc_typecheck_generic_symbol(name, position, argument: int) -> int {
    constant := kc_tr_generic_const(argument)
    symbol := ast_symbol(constant ? TcSymbolKind.Constant : TcSymbolKind.Type, name, position, constant ? builtins.int_id : argument)
    if constant {
        value := kc_tr_generic_value(argument)
        kc_tr_generic_symbol_value(symbol, ast_integer(position, value))
        code := value == -9223372036854775808 ? "(-9223372036854775807LL - 1)" : "({value}LL)"
        kc_tc_symbol_set(symbol, 33, tc_native_text(&code))
    }
    return symbol
}
