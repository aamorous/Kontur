fun tc_pattern_variable(procedure, node: int) -> bool {
    if node == 0 || tr_qual(node).len != 0 || kc_tr_node(node, 6, 0) != 0 || kc_tr_node(node, 3, 0) != 0 || kc_tr_node(node, 4, 0) != 0 {
        return false
    }
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    for parameter in &parameters {
        if tr_text(kc_tr_constraint(parameter, 1)) == tr_name(node) {
            return true
        }
    }
    return false
}

struct TcPatternExtent {
    length: int
    index_type, element: int
}

fun tc_pattern_array(procedure, node: int) -> TcPatternExtent {
    missing := TcPatternExtent{length: -1}
    if node == 0 {
        return missing
    }
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    pattern := tc_array_pattern(node, &parameters)
    if pattern.element == 0 {
        tc_generic_restore(saved)
        return missing
    }
    index_type := tc_array_index_type(pattern.extent)
    length := index_type != 0 ? kc_tc_type(index_type, 11) : (tc_array_count(pattern.extent, false) or -1)
    tc_generic_restore(saved)
    return TcPatternExtent{length: length > 0 ? length : -1, index_type: index_type, element: pattern.element}
}

fun tc_pattern_head(procedure, node: int) -> int {
    if node == 0 || kc_tr_node(node, 6, 0) != 0 {
        return 0
    }
    name := kc_tr_node(node, 1, 0)
    qualifier := kc_tr_node(node, 2, 0)
    if tr_qual(node).len == 0 {
        builtin := kc_ti_lookup(name)
        if builtin != 0 {
            return builtin
        }
    }
    owner := kc_tc_proc(procedure, 4)
    if tr_qual(node).len != 0 {
        imports := tc_file_imports(owner, kc_tr_node(node, 0, 0))
        owner = imports != 0 ? kc_gu_bindings(imports, 1, qualifier, 0) : 0
    }
    symbol := owner != 0 && kc_tc_package_scope(owner) != 0 ? kc_tc_name(0, name, kc_tc_package_scope(owner), 0) : 0
    return symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type ? kc_tc_symbol(symbol, 1) : 0
}

fun tc_patterns_overlap(a, left, b, right: int) -> bool {
    if left == 0 || right == 0 {
        return true
    }
    if tc_pattern_variable(a, left) || tc_pattern_variable(b, right) {
        return true
    }
    left_array := tc_pattern_array(a, left)
    right_array := tc_pattern_array(b, right)
    if left_array.length > 0 || right_array.length > 0 {
        return left_array.length == right_array.length && left_array.index_type == right_array.index_type && tc_patterns_overlap(a, left_array.element, b, right_array.element)
    }
    left_proc := kc_tr_node(left, 6, 0) != 0
    right_proc := kc_tr_node(right, 6, 0) != 0
    if left_proc != right_proc {
        return false
    }
    if left_proc {
        inputs := kc_tr_node(left, 3, 0)
        outputs := kc_tr_node(left, 9, 0)
        if inputs != kc_tr_node(right, 3, 0) || outputs != kc_tr_node(right, 9, 0) {
            return false
        }
        for index in 0..inputs {
            if !tc_patterns_overlap(a, kc_tr_node(left, 5, index), b, kc_tr_node(right, 5, index)) {
                return false
            }
        }
        for index in 0..outputs {
            if !tc_patterns_overlap(a, kc_tr_node(left, 10, index), b, kc_tr_node(right, 10, index)) {
                return false
            }
        }
        return true
    }
    left_type := tc_pattern_head(a, left)
    right_type := tc_pattern_head(b, right)
    if left_type != 0 && right_type != 0 {
        if left_type != right_type {
            return false
        }
    } else if tr_name(left) != tr_name(right) {
        return false
    }
    left_size := kc_tr_node(left, 4, 0)
    right_size := kc_tr_node(right, 4, 0)
    if left_size != 0 && right_size != 0 {
        if first := ce_integer(left_size) {
            if second := ce_integer(right_size) {
                if first != second {
                    return false
                }
            }
        }
    }
    count := kc_tr_node(left, 3, 0)
    if count != kc_tr_node(right, 3, 0) {
        return false
    }
    for index in 0..count {
        if !tc_patterns_overlap(a, kc_tr_node(left, 5, index), b, kc_tr_node(right, 5, index)) {
            return false
        }
    }
    return true
}

export fun kc_typecheck_generic_overlaps(a, b: int) -> bool {
    if kc_tc_proc(a, 6) == 0 || kc_tc_proc(b, 6) == 0 {
        return kc_tc_proc(a, 6) == 0 && kc_tc_proc(b, 6) == 0
    }
    return tc_patterns_overlap(a, kc_gu_proc_pattern(a, 0), b, kc_gu_proc_pattern(b, 0))
}

fun kc_typecheck_bound_now(procedure, node, bindings: int) -> int {
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    for parameter in &parameters {
        single: list[int] = {parameter}
        if tc_mentions(node, &single) && kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0) == 0 {
            return 0
        }
    }
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    kc_tc_scope(true)
    for index in 0..kc_gu_bindings(bindings, 3, 0, 0) {
        name := kc_gu_bindings(bindings, 4, index, 0)
        value := kc_gu_bindings(bindings, 5, index, 0)
        symbol := kc_typecheck_generic_symbol(name, kc_sp_make_position(0, 0, 0), value)
        kc_gu_scope_put(tc_context(19), name, symbol)
    }
    resolved := kc_typecheck_resolve_type(node)
    tc_generic_restore(saved)
    return resolved
}

fun kc_typecheck_check_later(expression, node, vector: int) -> bool {
    parameters := tc_generic_parameters(vector)
    kind := tc_expr_kind(expression)
    return tc_is_arrow(expression) || tc_literal(expression) || kind == ExprKind.Literal || kind == ExprKind.None || kind == ExprKind.Nil || !tc_mentions(node, &parameters)
}
