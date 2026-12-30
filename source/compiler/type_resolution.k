@safe extern fun kc_tr_node(node, field, index: int) -> int

@safe extern fun kc_tr_type(type_id, field: int) -> int

@safe extern fun kc_tr_value_state(symbol: int) -> int

@safe extern fun kc_tr_parameter(parameter, field: int) -> int

struct TcUnsignedLiteral {
    value: u64
    valid: bool
}

fun tc_unsigned_literal(text: &string) -> TcUnsignedLiteral {
    hexadecimal := text.len >= 2 && text[0] == '0' && (text[1] == 'x' || text[1] == 'X')
    base := hexadecimal ? u64(16) : u64(10)
    value: u64
    any := false
    for index in (hexadecimal ? 2 : 0)..text.len {
        byte := text[index]
        if byte == '_' {
            continue
        }
        digit := hex_digit(byte)
        if digit < 0 || u64(digit) >= base || value > (~u64(0) - u64(digit)) / base {
            return TcUnsignedLiteral{}
        }
        value = value * base + u64(digit)
        any = true
    }
    return TcUnsignedLiteral{value: value, valid: any}
}

fun tc_int_text(text: &string) -> int {
    parsed := tc_unsigned_literal(text)
    return parsed.valid && parsed.value <= u64(2147483647) ? int(parsed.value) : -1
}

fun tc_type_named(node: int) -> int {
    name := tr_text(kc_tr_node(node, 1, 0))
    qualifier := tr_text(kc_tr_node(node, 2, 0))
    file := kc_tr_node(node, 0, 0)
    if qualifier.len == 0 {
        symbol := tc_lookup_name(tc_native_text(&name), file, false)
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
            tc_resolve_alias(symbol)
            return symbol
        }
        return 0
    }
    imported := tc_lookup_name(tc_native_text(&qualifier), file, false)
    if imported == 0 || TcSymbolKind(kc_tc_symbol(imported, 0)) != TcSymbolKind.Package {
        return 0
    }
    symbol := kc_tc_name(0, tc_native_text(&name), kc_tc_package_scope(kc_tc_symbol(imported, 16)), 0)
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
        tc_public(tr_origin(node), kc_tc_symbol(symbol, 14), kc_tc_symbol(symbol, 15) != 0, &name, tc_pub_how(symbol))
        tc_resolve_alias(symbol)
        return symbol
    }
    return 0
}

fun tc_array_constant(node: int) -> int {
    name := tr_text(kc_tr_node(node, 1, 0))
    qualifier := tr_text(kc_tr_node(node, 2, 0))
    file := kc_tr_node(node, 0, 0)
    if qualifier.len == 0 {
        return tc_lookup_name(tc_native_text(&name), file, false)
    }
    imported := tc_lookup_name(tc_native_text(&qualifier), file, false)
    if imported == 0 || TcSymbolKind(kc_tc_symbol(imported, 0)) != TcSymbolKind.Package {
        return 0
    }
    symbol := kc_tc_name(0, tc_native_text(&name), kc_tc_package_scope(kc_tc_symbol(imported, 16)), 0)
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant {
        tc_public(tr_origin(node), kc_tc_symbol(symbol, 14), kc_tc_symbol(symbol, 15) != 0, &name, tc_pub_how(symbol))
        return symbol
    }
    return 0
}

fun tc_array_index_type(node: int) -> int {
    if node == 0 {
        return 0
    }
    size := kc_tr_node(node, 4, 0)
    if size != 0 {
        named := tc_type_of_expr(size)
        return named != 0 && kc_tr_node(named, 4, 0) == 0 ? tc_array_index_type(named) : 0
    }
    name := tr_text(kc_tr_node(node, 1, 0))
    if (name.len != 0 && name[0] == '#') || kc_tr_node(node, 3, 0) != 0 {
        return 0
    }
    symbol := tc_type_named(node)
    return symbol != 0 && tc_kind(kc_tc_symbol(symbol, 1)) == TcTypeKind.Enum ? kc_tc_symbol(symbol, 1) : 0
}

fun tc_enum_array_dense(type_id, origin: int) -> bool {
    count := kc_tc_type(type_id, 11)
    if count == 0 {
        tc_error(origin, (kc_english() ? "array index type {tc_name(type_id)} needs at least one variant" : "индексу массива {tc_name(type_id)} нужен хотя бы один вариант"))
        return false
    }
    for index in 0..kc_tc_type(type_id, 34) {
        if kc_tc_item(7, type_id, index) != index {
            tc_error(origin, (kc_english() ? "array index type {tc_name(type_id)} must have consecutive values 0..{count - 1} without gaps or duplicates" : "индекс массива {tc_name(type_id)}: нужны варианты 0..{count - 1} по порядку, без пропусков и повторов"))
            return false
        }
    }
    return true
}

fun tc_array_length(value: int) -> int = value > 0 && value <= 2147483647 ? value : -1

// none means that the source of the bound has already been diagnosed.
// A nonpositive count still needs the caller's array or block diagnostic.
fun tc_array_count(node: int, report: bool) -> int? {
    before := kc_error_count()
    size := kc_tr_node(node, 4, 0)
    if size != 0 {
        if kc_tc_expr(size, 2) == 0 {
            _ = kc_typecheck_expr(size, 0)
        }
        if kc_error_count() != before {
            return none
        }
        if value := ce_evaluate_integer(size) {
            return tc_array_length(value)
        }
        if report && kc_error_count() == before {
            sp_error(tr_position(node), (kc_english() ? "array length must be a constant integer" : "размер массива — постоянное целое: числа и константы"))
        }
        return none
    }
    name := tr_text(kc_tr_node(node, 1, 0))
    if name.len != 0 && name[0] == '#' {
        return tc_int_text(name[1..])
    }
    symbol := tc_array_constant(node)
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant && kc_tc_symbol(symbol, 2) != 0 {
        if kc_tr_value_state(symbol) != 2 {
            gv_check(kc_tc_symbol(symbol, 2))
        }
        if kc_error_count() != before || (kc_error_count() != 0 && ce_initializer(symbol) == 0) {
            return none
        }
        // A failed dependency may have been diagnosed before this bound.
        // Keep non-integer and out-of-range values distinct from that case.
        value := ce_evaluate_integer(ce_initializer(symbol, true), invalid: -1) or return none
        return tc_array_length(value)
    }
    return -1
}

fun tc_borrowed_result(type_id, origin: int) -> int {
    if tc_string(type_id) {
        return builtins.text_view
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.List && kc_tc_type(type_id, 18) == 0 {
        return ti_type(TcTypeKind.List, kc_tc_type(type_id, 1), 0, TiShape.Slice)
    }
    if kind == TcTypeKind.Option {
        return ti_type(TcTypeKind.Option, tc_borrowed_result(kc_tc_type(type_id, 1), origin))
    }
    if kind == TcTypeKind.Result {
        return ti_type(TcTypeKind.Result, tc_borrowed_result(kc_tc_type(type_id, 1), origin), kc_tc_type(type_id, 2))
    }
    if kind == TcTypeKind.View {
        return type_id
    }
    if type_id == builtins.void_id || kc_tc_type(type_id, 18) != 0 || kc_tr_type(type_id, 0) != 0 {
        tc_error(origin, (kc_english() ? "borrowing requires an existing value with a known representation, got {tc_name(type_id)}" : "заимствование требует существующее значение с известным представлением, а здесь {tc_name(type_id)}"))
        return type_id
    }
    return ti_type(TcTypeKind.View, type_id)
}

fun tc_unborrowed_result(type_id: int) -> int {
    if type_id == builtins.text_view {
        return builtins.string_id
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.View {
        return kc_tc_type(type_id, 1)
    }
    if kind == TcTypeKind.List && kc_tc_type(type_id, 17) != 0 {
        return ti_unview(type_id)
    }
    if kind == TcTypeKind.Option {
        inner := tc_unborrowed_result(kc_tc_type(type_id, 1))
        return inner != 0 ? ti_type(TcTypeKind.Option, inner) : 0
    }
    if kind == TcTypeKind.Result {
        inner := tc_unborrowed_result(kc_tc_type(type_id, 1))
        return inner != 0 ? ti_type(TcTypeKind.Result, inner, kc_tc_type(type_id, 2)) : 0
    }
    return 0
}

fun tc_address_result(type_id: int) -> bool {
    if type_id == 0 {
        return false
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.View {
        return true
    }
    if kind == TcTypeKind.Option {
        return tc_address_result(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Result {
        return tc_address_result(kc_tc_type(type_id, 1)) || tc_address_result(kc_tc_type(type_id, 2))
    }
    if kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if tc_address_result(kc_tc_field(type_id, index, 0)) {
                return true
            }
        }
    }
    return false
}

fun tc_signature_mode(parameter: int) -> int {
    mode := kc_tr_parameter(parameter, 0)
    type_id := kc_tr_parameter(parameter, 1)
    kind := tc_kind(type_id)
    if mode == 0 && type_id != 0 && (kind == TcTypeKind.Bool || kind == TcTypeKind.Int || kind == TcTypeKind.Float || kind == TcTypeKind.Enum || kind == TcTypeKind.Pointer || kind == TcTypeKind.Procedure || kind == TcTypeKind.Handle || kind == TcTypeKind.Set) {
        return 2
    }
    return mode
}

fun kc_typecheck_result_signature_mode(parameter, result: int) -> int = tc_address_result(result) ? kc_tr_parameter(parameter, 0) : tc_signature_mode(parameter)
