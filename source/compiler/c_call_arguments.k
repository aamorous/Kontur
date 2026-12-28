fun cg_hoisted(name: &string, type_id: int) -> string {
    if type_id == builtins.void_id {
        return "((void)0)"
    }
    if kc_tc_type(type_id, 12) == 0 {
        return name.clone()
    }
    cg_own_value(name, type_id)
    return "{cg_move(type_id)}(&{name})"
}

fun cg_snapshot(e, a: int) -> bool {
    if tc_unaligned(a) {
        return true
    }
    path := vc_place(a)
    if path == 0 {
        return false
    }
    if cg_symbol_kind(kc_ep_read(0, path, 0)) == TcSymbolKind.Global {
        return true
    }
    // A subsequent argument can modify the storage before the call starts.
    for i in 0..cg_full_count(e) {
        other := cg_full(e, i)
        if other != a && kc_expression_has_effect(other) {
            return true
        }
    }
    procedure := kc_tc_expr(e, 7)
    for i in 0..kc_tc_proc(procedure, 6) {
        if kc_tc_parameter(procedure, i, 1) == int(ParameterMode.Mutate) && cg_full(e, i) != 0 {
            other := vc_place(tc_generic_place(cg_full(e, i)))
            if other != 0 && borrow_paths_overlap(path, other) {
                return true
            }
        }
    }
    return false
}

fun cg_invoked_argument(e, procedure, i: int, ordered, later_exit: bool, steps: *list[string]) -> string {
    a := cg_full(e, i)
    type_id := kc_tc_parameter(procedure, i, 0)
    mode := ParameterMode(kc_tc_parameter(procedure, i, 1))
    if mode == ParameterMode.Mutate {
        place := tc_generic_place(a)
        value: string
        if tc_expr_kind(place) == ExprKind.Index && cg_right(place) != 0 && tc_expr_kind(cg_right(place)) == ExprKind.Range {
            value = cg_address_temp(place)
        } else if i == 0 && tc_context(25) != 0 && kc_tc_proc(procedure, 4) == tc_context(25) {
            value = cg_address(place)
        } else {
            value = cg_list_address(place)
        }
        if ordered {
            return cg_sequence("{cp_type(type_id)} *", &value, *steps)
        }
        return value
    }
    if kc_cp_indirect(procedure, i) && cg_type(a) == type_id {
        if !tc_address_view_result(kc_tc_proc(procedure, 1)) && cg_snapshot(e, a) {
            temp_name := cg_sequence(cp_type(type_id), cg_expr(a), *steps)
            return "&{temp_name}"
        }
        address := cg_address_temp(a)
        if ordered {
            return cg_sequence("{cp_type(type_id)} *", &address, *steps)
        }
        return address
    }
    foreign := kc_tc_proc(procedure, 5) != 0
    literal := cg_readable() && !foreign && type_id == builtins.int_id && tc_expr_kind(a) == ExprKind.Integer &&
    cg_type(a) == type_id && kc_tc_expr(a, 48) == 0
    value := ordered || literal ? cg_single(a, type_id) : cg_value(a, type_id)
    if ordered && !literal {
        value = cg_sequence(cp_type(type_id), &value, *steps)
        if later_exit && mode == ParameterMode.Own && kc_tc_type(type_id, 12) != 0 {
            value = cg_hoisted(&value, type_id)
        }
    }
    if foreign && (tc_kind(type_id) == TcTypeKind.Pointer || tc_kind(type_id) == TcTypeKind.Procedure) {
        return "(void *)({value})"
    }
    return value
}

fun cg_proc_call(e: int, error_out: &string = "") -> string {
    procedure := kc_tc_expr(e, 7)
    count := kc_tc_proc(procedure, 6)
    indirect := tc_call_kind(e) == CallKind.ProcValue
    if !indirect && error_out.len == 0 && count == 2 && tc_context(25) != 0 && kc_tc_proc(procedure, 4) == tc_context(25) {
        fused := cg_list_chain(e)
        if fused.len != 0 {
            return fused
        }
    }
    ordered := indirect
    if !ordered && count > 1 {
        for i in 0..cg_full_count(e) {
            if kc_expression_has_effect(cg_full(e, i)) {
                ordered = true
                break
            }
        }
    }
    order := tc_call_argument_order(e, procedure)
    arguments: list[string]
    for i in 0..count {
        arguments.push("")
    }
    snapshots: list[string]
    name := cp_name(CpName.Procedure, procedure)
    callee: string
    if indirect {
        left := cg_left(e)
        t := cp_type(cg_type(left))
        callee = cg_sequence(&t, "(({t})k_fn_ok((k_fn)({cg_expr(left)}), {cg_where(e)}))", *snapshots)
    } else if error_out.len != 0 {
        callee = "k_scalar_{name}"
    } else {
        callee = cg_entry(procedure)
    }
    last := -1
    for k in 0..order.len {
        if cg_hoists(cg_full(e, order[k])) {
            last = k
        }
    }
    // Evaluate in source order, then pass in formal parameter order.
    for k in 0..order.len {
        i := order[k]
        arguments[i] = cg_invoked_argument(e, procedure, i, ordered, k < last, *snapshots)
    }
    call: string
    if kc_tc_expr(e, 57) != 0 {
        first := cp_name(CpName.Symbol, cg_symbol(cg_full(e, 0)))
        call = "k_compact_{name}(&{first}, {cg_join(&arguments)})"
    } else {
        separator := error_out.len != 0 && count != 0 ? ", " : ""
        call = "{callee}({error_out}{separator}{cg_join(&arguments)})"
    }
    if snapshots.len > 0 && !cg_readable() {
        call = "({cg_join(&snapshots)}, {call})"
    }
    result := kc_tc_proc(procedure, 1)
    if kc_tc_proc(procedure, 5) != 0 && tc_kind(result) == TcTypeKind.Pointer {
        return "(({cp_type(result)}){call})"
    }
    return call
}
