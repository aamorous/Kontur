fun vf_named_type(context: *VrBody, node: int) -> int {
    if node == 0 || kc_vn_node(node, 0) != 0 {
        return 0
    }
    name := kc_vn_node(node, 1)
    qualifier := kc_vn_node(node, 2)
    qualified := tc_text(11, qualifier).len != 0
    if !qualified && kc_vn_node(node, 3) == 0 {
        builtin := kc_ti_lookup(name)
        if builtin != 0 {
            return builtin
        }
    }
    procedure := context.procedure
    pkg := kc_tc_proc(procedure, 4)
    symbol := 0
    if qualified {
        pkg = kc_sp_import(pkg, qualifier, kc_vs_read(4, kc_vf_node(node, 2), 0))
    } else {
        scope := kc_tc_proc(procedure, 18)
        for scope != 0 && symbol == 0 {
            symbol = kc_sp_scope_get(scope, name)
            scope = kc_tc_scope_info(scope, 0)
        }
    }
    if symbol == 0 && pkg != 0 && kc_sp_package(pkg, 4) != 0 {
        symbol = kc_sp_scope_get(kc_sp_package(pkg, 4), name)
    }
    return symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type ? kc_tc_symbol(symbol, 1) : 0
}

// Follow aliases in source order. Assignments form a graph, including
// self-edges. Visiting each local once also handles long acyclic chains.
fun vf_parameter_type(context: *VrBody, expression: int, callback: bool) -> int {
    pending: list[int]
    procedure := context.procedure
    context.search += 1
    current := expression
    for {
        if current != 0 && tc_expr_kind(current) == ExprKind.Ident && tc_text(1, current).len == 0 {
            name := kc_vn_expr_text(current, 0)
            for index in 0..kc_tc_proc(procedure, 6) {
                if kc_bf_text_equal(kc_vf_param(procedure, index, 1), name) {
                    node := kc_vf_param(procedure, index, 0)
                    if node != 0 && (!callback || kc_vn_node(node, 0) != 0) {
                        return node
                    }
                }
            }
            local := vf_local(context, name)
            if local >= 0 && context.locals[local].visit != context.search {
                context.locals[local].visit = context.search
                index := context.locals[local].values.len
                for index > 0 {
                    index -= 1
                    value := context.locals[local].values[index].expression
                    if value != 0 {
                        pending.push(value)
                    }
                }
            }
        }
        current = pending.pop() or break
    }
    return 0
}

// Zero: no container getter, one: getter of another type, two: string getter.
fun vf_builtin_get(context: *VrBody, expression: int) -> int {
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Call {
        return 0
    }
    left := kc_tc_expr(expression, 3)
    if left == 0 || tc_expr_kind(left) != ExprKind.Field || tc_text(0, left) != "get" {
        return 0
    }
    receiver := kc_tc_expr(left, 3)
    node := vf_parameter_type(*context, receiver, false)
    if node != 0 && tc_text(11, kc_vn_node(node, 2)).len == 0 {
        name := vn_name(node)
        if name == "list" || name == "map" || name == "pool" {
            slot := name == "map" ? 1 : 0
            string_value := slot < kc_vn_node(node, 3) && kc_view_is_string_node(kc_vn_child(node, slot))
            return string_value ? 2 : 1
        }
    }
    type_id := receiver != 0 && kc_tc_expr(receiver, 2) != 0 ? kc_tc_expr(receiver, 2) : vf_named_type(*context, node)
    kind := tc_kind(type_id)
    if type_id == 0 || (kind != TcTypeKind.List && kind != TcTypeKind.Map && kind != TcTypeKind.Pool && kind != TcTypeKind.Union) {
        return 0
    }
    element := kc_tc_type(type_id, 1)
    string_value := element != 0 && tc_string(element)
    if kind == TcTypeKind.Union && kc_tc_expr(expression, 12) == 1 {
        argument := kc_tc_item(0, expression, 0)
        if tc_expr_kind(argument) == ExprKind.Ident && tc_text(1, argument).len == 0 && tc_text(0, argument) == "string" {
            string_value = true
        }
    }
    return string_value ? 2 : 1
}

fun vf_borrowed_part(context: *VrBody, expression, slot: int) -> bool {
    if expression != 0 && tc_expr_kind(expression) == ExprKind.Catch {
        return vf_borrowed_part(*context, kc_tc_expr(expression, 3), slot)
    }
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Call {
        return false
    }
    callees := vf_callees(*context, expression)
    if callees.len == 0 {
        function_type := vf_parameter_type(*context, kc_tc_expr(expression, 3), true)
        return function_type != 0 && slot < kc_vf_node(function_type, 0) && kc_view_declared(kc_vf_node_result(function_type, slot))
    }
    for procedure in &callees {
        if !kc_view_result_slot(procedure, slot) {
            return false
        }
    }
    return true
}

fun vf_borrowed_value(context: *VrBody, expression: int) -> bool {
    getter := vf_builtin_get(*context, expression)
    return getter != 0 ? getter == 2 : vf_borrowed_part(*context, expression, 0)
}

