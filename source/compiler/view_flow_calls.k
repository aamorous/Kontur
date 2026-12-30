fun vf_reflect_static(context: *VrBody, expression: int) -> bool {
    left := kc_tc_expr(expression, 3)
    function := left != 0 && tc_expr_kind(left) == ExprKind.Index ? kc_tc_expr(left, 3) : 0
    if function == 0 || tc_expr_kind(function) != ExprKind.Field {
        return false
    }
    receiver := kc_tc_expr(function, 3)
    if receiver == 0 || tc_expr_kind(receiver) != ExprKind.Ident {
        return false
    }
    name := kc_vn_expr_text(receiver, 0)
    file := kc_vs_read(4, kc_sc_position(0, function), 0)
    if vf_local(context, name) >= 0 || file < 0 || file >= tc_context(21) {
        return false
    }
    module := kc_tc_name(6, name, 0, file)
    shadowed := false
    procedure := context.procedure
    for index in 0..kc_tc_proc(procedure, 6) {
        shadowed = shadowed || kc_bf_text_equal(kc_vf_param(procedure, index, 1), name)
    }
    method := tc_text(0, function)
    return !shadowed && module != 0 && TcSymbolKind(kc_tc_symbol(module, 0)) == TcSymbolKind.Module && tc_text(11, kc_vf_symbol_module(module)) == "reflect" && (method == "fields" || method == "name" || method == "size" || method == "align")
}

fun vf_call_part(context: *VrBody, expression, part: int) -> VrOrigin {
    if vf_reflect_static(*context, expression) {
        return vf_static()
    }
    left := kc_tc_expr(expression, 3)
    position := kc_sc_position(0, expression)
    if vf_builtin_get(*context, expression) != 0 {
        return vf_step(vf_expression(*context, kc_tc_expr(left, 3)), "[]")
    }
    callees := vf_callees(*context, expression)
    if callees.len == 0 {
        function_type := vf_parameter_type(*context, left, true)
        borrowed_result := false
        if function_type != 0 {
            for index in 0..kc_vf_node(function_type, 0) {
                if (part < 0 || part == index) && kc_vn_node(kc_vf_node_result(function_type, index), 5) != 0 {
                    borrowed_result = true
                }
            }
        }
        if !borrowed_result {
            return vf_own((kc_english() ? "a new string" : "новая строка"), position)
        }
        result := vf_static()
        for index in 0..kc_tc_expr(expression, 12) {
            argument := index < kc_vn_node(function_type, 3) ? kc_vn_child(function_type, index) : 0
            scalar := 0
            if argument != 0 && tc_text(11, kc_vn_node(argument, 2)).len == 0 && kc_vn_node(argument, 3) == 0 {
                scalar = kc_ti_lookup(kc_vn_node(argument, 1))
            }
            if scalar != 0 && (tc_numeric(scalar) || scalar == builtins.bool_id) {
                continue
            }
            if argument == 0 || kc_vf_node(argument, 3) != 2 {
                value := kc_tc_item(0, expression, index)
                if argument != 0 && kc_vf_node(argument, 3) == 0 {
                    vf_join(*result, vf_read_argument(*context, value))
                } else {
                    vf_join(*result, vf_expression(*context, value))
                }
            }
        }
        return result
    }
    bits: u64
    for procedure in &callees {
        if kc_ob_read(2, procedure, 7) == 0 || (part >= 0 && !kc_view_result_slot(procedure, part)) {
            return vf_own((kc_english() ? "{tc_text(6, procedure)}(...) returns an owned value" : "{tc_text(6, procedure)}(...) даёт своё значение"), position)
        }
        bits |= vf_slot_bits(procedure, part)
    }
    result := vf_static()
    method := tc_expr_kind(left) == ExprKind.Field
    procedure := callees[0]
    count := kc_tc_proc(procedure, 6)
    if count > 64 {
        count = 64
    }
    for index in 0..count {
        if ((bits >> u64(index)) & u64(1)) == u64(0) {
            continue
        }
        argument := 0
        if method && index == 0 {
            argument = kc_tc_expr(left, 3)
        } else {
            positional := method ? index - 1 : index
            for actual in 0..kc_tc_expr(expression, 12) {
                name := actual < kc_vf_expr(expression, 1) ? tc_text(18, expression, actual) : ""
                matches := name.len != 0 ? name == tc_text(11, kc_vf_param(procedure, index, 1)) : actual == positional
                if matches {
                    argument = kc_tc_item(0, expression, actual)
                }
            }
        }
        if argument == 0 {
            continue
        }
        if kc_tc_parameter(procedure, index, 1) == 0 && tc_expr_kind(argument) == ExprKind.Literal {
            vf_join(*result, vf_read_argument(*context, argument))
            continue
        }
        origin := vf_expression(*context, argument)
        suffixes: list[string]
        whole := false
        for callee in &callees {
            paths := vf_slot_paths(callee, part)
            if paths.len == 0 {
                whole = true
            }
            for path in &paths {
                text := tc_text(11, path)
                if vf_path_parameter(&text) != index {
                    continue
                }
                suffix := text[vf_colon(&text) + 1..].clone()
                if suffix.len == 0 {
                    whole = true
                }
                suffixes.push(suffix)
            }
        }
        if !whole && suffixes.len != 0 {
            projected: list[int]
            for path in &origin.paths {
                base := tc_text(11, path)
                separator := base[base.len - 1] == u8(58) ? "" : "."
                for suffix in &suffixes {
                    projected.push(tc_native_text("{base}{separator}{suffix}"))
                }
            }
            origin.paths = projected
        }
        vf_join(*result, &origin)
    }
    return result
}

