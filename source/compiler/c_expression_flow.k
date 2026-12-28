fun cg_choice_branch(e, t: int, result: &string) {
    cg_indent(1)
    scope := cg_scope(false)
    value := cg_single(e, t)
    cg_flush()
    if t == builtins.void_id {
        cg_line("{value};")
    } else {
        cg_line("{result} = {value};")
    }
    cg_end_scope(scope)
    cg_indent(-1)
}

fun cg_choice(e, t: int) -> string {
    cond := kc_tc_expr(e, 5)
    if cg.constant {
        test_value := cg_expr(cond)
        a := cg_value(cg_left(e), t)
        b := cg_value(cg_right(e), t)
        return "({test_value} ? {a} : {b})"
    }
    test_value := cp_flag(CpFlag.Readable) ? cg_single(cond, builtins.bool_id) : cg_expr(cond)
    result := cg_fresh("choice")
    cg_flush()
    if t != builtins.void_id {
        cg_line("{cp_type(t)} {result} = {{0}};")
    }
    cg_line("if ({cg_condition(&test_value)}) {{")
    cg_choice_branch(cg_left(e), t, &result)
    cg_line("}} else {{")
    cg_choice_branch(cg_right(e), t, &result)
    cg_line("}}")
    if t == builtins.void_id {
        return "((void)0)"
    }
    return cg_hoisted(&result, t)
}

fun cg_selection(e, t: int) -> string {
    statement := kc_tc_expr(e, 16)
    result := cp_name(CpName.Symbol, kc_sc_statement(statement, 20))
    cg_flush()
    if t != builtins.void_id {
        cg_line("{cp_type(t)} {result} = {{0}};")
    }
    cg_switch(statement)
    if t == builtins.void_id {
        return "((void)0)"
    }
    return cg_hoisted(&result, t)
}

fun cg_invocation(e: int) -> string {
    kind := tc_call_kind(e)
    method := cg_left(e)
    if kind == CallKind.Proc || kind == CallKind.ProcValue || kind == CallKind.StringReserve ||
    method == 0 || tc_expr_kind(method) != ExprKind.Field || cg.constant {
        return cg_call(e, false)
    }
    receiver := cg_left(method)
    t := cg_type(receiver)
    if receiver == 0 || t == 0 {
        return cg_call(e, false)
    }
    ordered := kc_expression_has_effect(receiver)
    for i in 0..cg_args(e) {
        if kc_expression_has_effect(cg_arg(e, i)) {
            ordered = true
            break
        }
    }
    if !ordered {
        return cg_call(e, false)
    }
    // Capture the receiver before all argument computations. The variant
    // name and the direct text formatting tree remain compile-time inputs.
    steps: list[string]
    pointer := cg_sequence("{cp_type(t)} *", cg_address_temp(receiver), *steps)
    held := cg_local(receiver, t, &pointer, true)
    selected := cg_clone_expr(method)
    invocation := kc_cg_copy_arguments(e, false)
    kc_tc_expr_set(selected, 3, held)
    kc_tc_expr_set(invocation, 3, selected)
    for i in 0..cg_args(e) {
        if i == 0 && (kind == CallKind.UnionGet || kind == CallKind.UnionTake) {
            continue
        }
        arg := cg_arg(e, i)
        if kind == CallKind.StringPush && tc_expr_kind(arg) == ExprKind.Call && tc_call_kind(arg) == CallKind.TempFormat {
            continue
        }
        kc_ds_argument(invocation, i, cg_sequence_expr(arg, *steps))
    }
    call := cg_call(invocation, false)
    if cg_readable() {
        return call
    }
    return "({cg_join(&steps)}, {call})"
}

fun cg_optional_field(e, t: int) -> string {
    // A chain has one optional result. Only fields actually declared T?
    // have a tag in the record. Keep direct member access for packed fields.
    fields: list[int]
    root := e
    for tc_expr_kind(root) == ExprKind.OptionalField {
        fields.push(kc_tc_expr(root, 26))
        root = cg_left(root)
    }
    pointer := cg_optional_root(root)
    guard := pointer.clone()
    value := "(*{pointer})"
    field := cg_elem(cg_type(root))
    for {
        index := fields.pop() or break
        if tc_kind(field) == TcTypeKind.View {
            value = "(*{value}.p)"
            field = cg_elem(field)
        }
        value = cp_field_at(&value, false, field, index)
        field = cg_field_type(field, index)
        if tc_kind(field) == TcTypeKind.Option {
            guard.push(" && {value}.ok")
            value.push(".value")
            field = cg_elem(field)
        }
    }
    if cg_elem(t) == builtins.text_view && field == builtins.string_id {
        value = "k_String_view({value})"
    } else {
        value = cp_clone(field, &value)
    }
    result := cg_fresh("q")
    cg_line("{cp_type(t)} {result} = {{0}};")
    cg_line("if ({guard}) {{ {result}.value = {value}; {result}.ok = true; }}")
    return result
}

fun cg_group(e, t: int) -> string {
    group_id := kc_tc_expr(e, 27)
    timeout := cg_left(e) != 0 ? cg_expr(cg_left(e)) : "0"
    cg_line("k_Chan *_g{group_id} = k_chan_new(sizeof(k_Error), 64, {cg_where(e)});")
    cg_line("k_Group *_gs{group_id} = k_group_new((f64)({timeout}));")
    cg_line("k_int _gn{group_id} = 0;")
    cg_block(kc_tc_expr(e, 16))
    // Drain every started task, keep the first error and drop the rest.
    first := cg_fresh("ge")
    error_type := builtins.error_id
    cg_line("k_Error {first} = {{0}};")
    cg_line("for (k_int _i = 0; _i < _gn{group_id}; _i++) {{")
    cg_line("\tk_Error _e = {{0}};")
    cg_line("\tk_chan_recv_firm(_g{group_id}, &_e, {cg_where(e)});")
    cg_line("\tif (_e.set) k_group_stop(_gs{group_id});")
    cg_line("\tif (!{first}.set) {first} = _e;")
    cg_line("\telse {cp_drop(error_type)}(&_e);")
    cg_line("}}")
    cg_line("if (k_chan_unref(_g{group_id})) k_chan_free(_g{group_id});")
    cg_line("k_group_unref(_gs{group_id});")
    if tc_kind(t) == TcTypeKind.Result {
        result := cg_fresh("group_result")
        cg_line("{cp_type(t)} {result} = {cp_type(t)}_from_native({first});")
        return cg_hoisted(&result, t)
    }
    if t == error_type {
        return cg_hoisted(&first, error_type)
    }
    cg_line("{cp_drop(error_type)}(&{first});")
    return "((void)0)"
}
