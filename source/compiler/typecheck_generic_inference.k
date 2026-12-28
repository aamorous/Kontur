@safe extern fun kc_gu_parameters(vector, index: int) -> int

@safe extern fun kc_gu_proc_parameters(procedure: int) -> int

@safe extern fun kc_gu_proc_pattern(procedure, index: int) -> int

@safe extern fun kc_gu_bindings(bindings, operation, key, value: int) -> int

@safe extern fun kc_gu_type(type_id, field, index: int) -> int

@safe extern fun kc_gu_node_copy(node: int, clear_arguments: bool) -> int

@safe extern fun kc_gu_constant_parameter(node: int) -> int

@safe extern fun kc_gu_scope_put(scope, name, symbol: int)

@safe extern fun kc_gu_parameter(signature, index: int) -> int

fun tc_generic_parameters(vector: int) -> list[int] {
    parameters: list[int]
    for index in 0..kc_gu_parameters(vector, -1) {
        parameters.push(kc_gu_parameters(vector, index))
    }
    return parameters
}

fun tc_constant_mentions(expression: int, parameters: &list[int]) -> bool {
    if expression == 0 {
        return false
    }
    if tc_expr_kind(expression) == ExprKind.Ident && tc_text(1, expression).len == 0 {
        name := tc_text(0, expression)
        for parameter in &parameters {
            if name == tr_text(kc_tr_constraint(parameter, 1)) {
                return true
            }
        }
    }
    if tc_constant_mentions(kc_tc_expr(expression, 3), parameters) || tc_constant_mentions(kc_tc_expr(expression, 4), parameters) || tc_constant_mentions(kc_tc_expr(expression, 5), parameters) {
        return true
    }
    for index in 0..kc_tc_expr(expression, 12) {
        if tc_constant_mentions(kc_tc_item(0, expression, index), parameters) {
            return true
        }
    }
    return false
}

fun tc_mentions(node: int, parameters: &list[int]) -> bool {
    if node == 0 {
        return false
    }
    if tc_constant_mentions(kc_tr_node(node, 4, 0), parameters) || tc_constant_mentions(kc_tr_node(node, 11, 0), parameters) {
        return true
    }
    if tr_qual(node).len == 0 {
        name := tr_name(node)
        for parameter in &parameters {
            if name == tr_text(kc_tr_constraint(parameter, 1)) {
                return true
            }
        }
    }
    for index in 0..kc_tr_node(node, 3, 0) {
        if tc_mentions(kc_tr_node(node, 5, index), parameters) {
            return true
        }
    }
    for index in 0..kc_tr_node(node, 9, 0) {
        if tc_mentions(kc_tr_node(node, 10, index), parameters) {
            return true
        }
    }
    return false
}

struct TcArrayPattern {
    element, extent: int
}

fun tc_array_pattern(node: int, parameters: &list[int]) -> TcArrayPattern {
    dimensions: list[int]
    base := node
    for tr_name(base) == "[]" && kc_tr_node(base, 3, 0) == 2 {
        dimensions.push(kc_tr_node(base, 5, 1))
        base = kc_tr_node(base, 5, 0)
    }
    clear := false
    if kc_tr_node(base, 3, 0) == 1 {
        head := kc_gu_node_copy(base, true)
        symbol := tc_type_named(head)
        argument := kc_tr_node(base, 5, 0)
        size := kc_tr_node(argument, 4, 0)
        named := size != 0 ? tc_type_of_expr(size) : argument
        variable := tc_mentions(argument, parameters)
        if named != 0 {
            for parameter in &parameters {
                variable = variable || (tr_qual(named).len == 0 && tr_text(kc_tr_constraint(parameter, 1)) == tr_name(named))
            }
        }
        if !(symbol != 0 && kc_tc_type(kc_tc_symbol(symbol, 1), 31) != 0) && (variable || tc_array_index_type(argument) != 0 || (tc_array_count(argument, false) or -1) > 0) {
            combined: list[int]
            combined.push(argument)
            for dimension in &dimensions {
                combined.push(dimension)
            }
            dimensions = combined.take()
            clear = true
        }
    }
    if dimensions.len == 0 {
        return TcArrayPattern{}
    }
    element := kc_gu_node_copy(base, clear)
    index := dimensions.len - 1
    for index >= 1 {
        wrapper := kc_call_node_wrap(node, tc_native_text("[]"))
        kc_call_node_set(wrapper, 2, element)
        kc_call_node_set(wrapper, 2, dimensions[index])
        element = wrapper
        index -= 1
    }
    return TcArrayPattern{element: element, extent: dimensions[0]}
}

fun tc_array_count_bound(extent: int, parameters: &list[int], bindings: int) -> int {
    for parameter in &parameters {
        single: list[int] = {parameter}
        if tc_mentions(extent, &single) && kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0) == 0 {
            return -1
        }
    }
    saved_scope := tc_context(19)
    kc_tc_scope(true)
    for index in 0..kc_gu_bindings(bindings, 3, 0, 0) {
        name := kc_gu_bindings(bindings, 4, index, 0)
        value := kc_gu_bindings(bindings, 5, index, 0)
        symbol := kc_typecheck_generic_symbol(name, tr_position(extent), value)
        kc_gu_scope_put(tc_context(19), name, symbol)
    }
    copy := syntax_type(extent)
    count := tc_array_count(copy, false) or -1
    tc_set_context(19, saved_scope)
    return count
}

fun tc_generic_result_mode(mode, type_id, result: int) -> int {
    if tc_address_result(result) {
        return mode
    }
    kind := tc_kind(type_id)
    if mode == 0 && type_id != 0 && (kind == TcTypeKind.Bool || kind == TcTypeKind.Int || kind == TcTypeKind.Float || kind == TcTypeKind.Enum || kind == TcTypeKind.Pointer || kind == TcTypeKind.Procedure || kind == TcTypeKind.Handle || kind == TcTypeKind.Set) {
        return 2
    }
    return mode
}

fun tc_unify(node, type_id: int, parameters: &list[int], bindings: int) -> bool {
    if node == 0 || type_id == 0 {
        return false
    }
    if kc_tr_node(node, 8, 0) != 0 {
        base := tc_unborrowed_result(type_id)
        if base == 0 {
            return false
        }
        plain := kc_gu_node_copy(node, false)
        kc_tr_node_set(plain, 0, 0)
        return tc_unify(plain, base, parameters, bindings)
    }
    name := tr_name(node)
    unqualified := tr_qual(node).len == 0
    count := kc_tr_node(node, 3, 0)
    if unqualified && count == 0 && kc_tr_node(node, 4, 0) == 0 {
        for parameter in &parameters {
            if tr_text(kc_tr_constraint(parameter, 1)) == name {
                if (kc_tr_constraint(parameter, 0) != 0) != kc_tr_generic_const(type_id) {
                    return false
                }
                own := type_id == builtins.text_view ? builtins.string_id : type_id
                old := kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0)
                if old != 0 {
                    return old == own
                }
                _ = kc_gu_bindings(bindings, 2, kc_tr_constraint(parameter, 1), own)
                return true
            }
        }
    }
    if kc_tr_generic_const(type_id) {
        return tr_generic_argument(kc_gu_constant_parameter(node), node) == type_id
    }
    if !tc_mentions(node, parameters) {
        resolved := kc_typecheck_resolve_type(node)
        return resolved == type_id || (resolved == builtins.string_id && type_id == builtins.text_view)
    }
    kind := tc_kind(type_id)
    if kc_tr_node(node, 6, 0) != 0 {
        signature := kc_tc_type(type_id, 15)
        if kind != TcTypeKind.Procedure || kc_tc_proc(signature, 6) != count {
            return false
        }
        result := kc_tc_proc(signature, 1)
        for index in 0..count {
            actual := kc_gu_parameter(signature, index)
            expected := kc_tr_node(node, 5, index)
            actual_type := kc_tr_parameter(actual, 1)
            if kc_typecheck_result_signature_mode(actual, result) != tc_generic_result_mode(kc_tr_node(expected, 12, 0), actual_type, result) {
                return false
            }
            if !tc_unify(expected, actual_type, parameters, bindings) {
                return false
            }
        }
        outputs := kc_tr_node(node, 9, 0)
        if outputs == 0 {
            return result == builtins.void_id
        }
        return outputs == 1 && tc_unify(kc_tr_node(node, 10, 0), result, parameters, bindings)
    }
    if unqualified {
        if name == "or" {
            return kind == TcTypeKind.Result && count == 2 && tc_unify(kc_tr_node(node, 5, 0), kc_tc_type(type_id, 1), parameters, bindings) && tc_unify(kc_tr_node(node, 5, 1), kc_tc_type(type_id, 2), parameters, bindings)
        }
        if name == "," {
            if kind != TcTypeKind.Tuple || count != kc_tc_type(type_id, 23) {
                return false
            }
            for index in 0..count {
                if !tc_unify(kc_tr_node(node, 5, index), kc_tc_field(type_id, index, 0), parameters, bindings) {
                    return false
                }
            }
            return true
        }
        if name == "?" {
            return kind == TcTypeKind.Option && count == 1 && tc_unify(kc_tr_node(node, 5, 0), kc_tc_type(type_id, 1), parameters, bindings)
        }
        if name == "simd" {
            return kc_tc_type(type_id, 5) != 0 && count == 1 && tc_unify(kc_tr_node(node, 5, 0), ti_type(TcTypeKind.Array, kc_tc_type(type_id, 1), kc_tc_type(type_id, 8)), parameters, bindings)
        }
        if name == "soa" {
            return kc_tc_type(type_id, 18) != 0 && kc_gu_type(type_id, 2, 0) == 0 && count == 1 && tc_unify(kc_tr_node(node, 5, 0), ti_type(TcTypeKind.List, kc_tc_type(type_id, 1)), parameters, bindings)
        }
        if name == "aosoa" {
            width := kc_gu_type(type_id, 2, 0)
            if width == 0 || count != 1 {
                return false
            }
            extent := kc_call_node_wrap(node, tc_native_text(""))
            size := kc_tr_node(node, 11, 0)
            kc_call_node_set(extent, 0, size)
            named := size != 0 ? tc_type_of_expr(size) : 0
            generic_width := false
            if named != 0 && tr_qual(named).len == 0 && kc_tr_node(named, 3, 0) == 0 && kc_tr_node(named, 4, 0) == 0 {
                for parameter in &parameters {
                    if kc_tr_constraint(parameter, 0) != 0 && tr_text(kc_tr_constraint(parameter, 1)) == tr_name(named) {
                        generic_width = true
                        if !tc_unify(named, tr_generic_constant(width), parameters, bindings) {
                            return false
                        }
                    }
                }
            }
            if !generic_width && tc_array_count_bound(extent, parameters, bindings) != width {
                return false
            }
            return tc_unify(kc_tr_node(node, 5, 0), ti_type(TcTypeKind.List, kc_tc_type(type_id, 1)), parameters, bindings)
        }
        if name == "map" {
            return kind == TcTypeKind.Map && count == 2 && tc_unify(kc_tr_node(node, 5, 0), kc_tc_type(type_id, 2), parameters, bindings) && tc_unify(kc_tr_node(node, 5, 1), kc_tc_type(type_id, 1), parameters, bindings)
        }
        single := false
        switch name {
        case "list":
            single = kind == TcTypeKind.List && kc_tc_type(type_id, 18) == 0
        case "chan":
            single = kind == TcTypeKind.Channel
        case "mutex":
            single = kind == TcTypeKind.Mutex
        case "atomic":
            single = kind == TcTypeKind.Atomic
        case "task":
            single = kind == TcTypeKind.Future
        case "thread":
            single = kind == TcTypeKind.Thread
        case "shared":
            single = kind == TcTypeKind.Shared
        case "box":
            single = kind == TcTypeKind.Box
        case "pool":
            single = kind == TcTypeKind.Pool
        case "handle":
            single = kind == TcTypeKind.Handle
        case "ptr":
            single = kind == TcTypeKind.Pointer
        default:
        }
        if single {
            return count == 1 && tc_unify(kc_tr_node(node, 5, 0), kc_tc_type(type_id, 1), parameters, bindings)
        }
        if name == "list" || name == "chan" || name == "mutex" || name == "atomic" || name == "task" || name == "thread" || name == "shared" || name == "box" || name == "pool" || name == "handle" || name == "ptr" {
            return false
        }
    }
    if kind == TcTypeKind.Array && kc_tc_type(type_id, 5) == 0 {
        pattern := tc_array_pattern(node, parameters)
        if pattern.element != 0 {
            extent := pattern.extent
            index_type := tc_array_index_type(extent)
            size := kc_tr_node(extent, 4, 0)
            named := size != 0 ? tc_type_of_expr(size) : extent
            generic_index := false
            generic_length := false
            if named != 0 && tr_qual(named).len == 0 && kc_tr_node(named, 3, 0) == 0 && kc_tr_node(named, 4, 0) == 0 {
                for parameter in &parameters {
                    if tr_text(kc_tr_constraint(parameter, 1)) != tr_name(named) {
                        continue
                    }
                    if kc_tr_constraint(parameter, 0) != 0 {
                        generic_length = true
                        if kc_tc_type(type_id, 9) != 0 || !tc_unify(named, tr_generic_constant(kc_tc_type(type_id, 8)), parameters, bindings) {
                            return false
                        }
                    } else {
                        generic_index = true
                    }
                }
            }
            actual_index := kc_tc_type(type_id, 9)
            if actual_index != 0 {
                if generic_index {
                    if !tc_unify(named, actual_index, parameters, bindings) {
                        return false
                    }
                } else if index_type != actual_index {
                    return false
                }
            } else if index_type != 0 || generic_index || (!generic_length && tc_array_count_bound(extent, parameters, bindings) != kc_tc_type(type_id, 8)) {
                return false
            }
            return tc_unify(pattern.element, kc_tc_type(type_id, 1), parameters, bindings)
        }
    }
    template := kc_gu_type(type_id, 0, 0)
    if template != 0 && count == kc_gu_type(type_id, 1, -1) {
        head := kc_call_node_wrap(node, tc_native_text(&name))
        kc_call_node_set(head, 1, kc_tr_node(node, 2, 0))
        symbol := tc_type_named(head)
        if symbol == 0 || kc_tc_symbol(symbol, 1) != template {
            return false
        }
        for index in 0..count {
            if !tc_unify(kc_tr_node(node, 5, index), kc_gu_type(type_id, 1, index), parameters, bindings) {
                return false
            }
        }
        return true
    }
    return false
}

struct TcSavedNames {
    owner, global_scope, scope, source_index: int
}

fun tc_generic_enter(owner: int) -> TcSavedNames {
    saved := TcSavedNames{owner: tc_context(12), global_scope: tc_context(20), scope: tc_context(19), source_index: tc_context(18)}
    tc_set_context(12, owner)
    tc_set_context(18, -1)
    tc_set_context(20, kc_tc_package_scope(owner))
    tc_set_context(19, kc_tc_package_scope(owner))
    return saved
}

fun tc_generic_restore(saved: TcSavedNames) {
    tc_set_context(12, saved.owner)
    tc_set_context(20, saved.global_scope)
    tc_set_context(19, saved.scope)
    tc_set_context(18, saved.source_index)
}

fun kc_typecheck_param_fits(procedure, index, type_id: int) -> bool {
    if index >= kc_tc_proc(procedure, 6) {
        return false
    }
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    bindings := kc_gu_bindings(0, 0, 0, 0)
    matched := tc_unify(kc_gu_proc_pattern(procedure, index), type_id, &parameters, bindings)
    tc_generic_restore(saved)
    return matched
}
