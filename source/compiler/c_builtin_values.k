@safe extern fun kc_cg_arena_item(e, i: int) -> int

@safe extern fun kc_cg_embedded(e, i: int) -> int

fun cg_spawn(e: int, task_call: bool) -> string {
    call := cg_right(e)
    procedure := kc_tc_expr(e, 7)
    count := kc_tc_proc(procedure, 6)
    arguments: list[string]
    ordered := false
    for i in 0..count {
        arguments.push("")
        if count > 1 && kc_expression_has_effect(cg_full(call, i)) {
            ordered = true
        }
    }
    order := tc_call_argument_order(call, procedure)
    for i in &order {
        arg_type := kc_tc_parameter(procedure, i, 0)
        value := cg_value(cg_full(call, i), arg_type)
        if kc_tc_parameter(procedure, i, 1) == int(ParameterMode.Read) && tc_shared_handle(arg_type) {
            value = "{cp_type(arg_type)}_clone({value})"
        }
        if ordered {
            // The caller owns these values until all arguments have succeeded.
            held := cg_save(cp_type(arg_type), &value)
            value = cg_hoisted(&held, arg_type)
        }
        arguments[i] = value
    }
    name := cp_name(CpName.Procedure, procedure)
    group_id := kc_tc_expr(e, 27)
    if group_id != 0 {
        separator := count > 0 ? ", " : ""
        return "(_gn{group_id}++, k__gstart_{name}(_g{group_id}, _gs{group_id}{separator}{cg_join(&arguments)}))"
    }
    if tc_kind(cg_type(e)) == TcTypeKind.Future {
        return "k__rstart_{name}({cg_join(&arguments)})"
    }
    action := task_call ? "start" : "run"
    return "k__{action}_{name}({cg_join(&arguments)})"
}

fun cg_embed_value(index: int) -> string {
    length := 0
    if index >= 0 && index < cp_count(CpTable.Embeds) {
        unsafe {
            _ = kc_cp_embed(index, addr(length))
        }
    }
    return "((k_str){{k_embed_{index}, {length}}})"
}

fun cg_embedded_program(e: int) -> string {
    fields: list[string]
    for i in 0..3 {
        id := kc_cg_embedded(e, i)
        if id >= 0 && id < cp_count(CpTable.Embeds) {
            fields.push(cg_embed_value(id))
        } else {
            fields.push("((k_str){{0}})")
        }
    }
    return "(({cp_type(cg_type(e))}){{{cg_join(&fields)}}})"
}

fun cg_binary_blob(e: int) -> string {
    active := kc_tc_expr(e, 17) != 0
    if cg_args(e) == 1 {
        return cg_bool(active)
    }
    if !active {
        return "(void)0"
    }
    a := cg_left(cg_arg(e, 0))
    slot := cg_address(a)
    if cg_type(a) != builtins.string_id {
        slot = "&({slot})->{cg_field_name(cg_type(a), 0)}"
    }
    source := cg_address(cg_left(cg_arg(e, 1)))
    return "(k_String_drop({slot}), *({slot}) = k_String_take({source}), (void)0)"
}

fun cg_send(e: int) -> string {
    a := cg_arg(e, 0)
    append := kc_tc_expr(e, 17) != 0
    integer := builtins.int_id
    value := cg_address_temp(a)
    dest := append ? cg_address(cg_left(cg_arg(e, 1))) : cg_value(cg_arg(e, 1), integer)
    tag := cg_value(cg_arg(e, 2), integer)
    version := cg_value(cg_arg(e, 3), integer)
    limit := cg_value(cg_arg(e, 4), integer)
    action := append ? "append" : "send"
    return "kbc_{action}_{cp_name(CpName.TypePart, cg_type(a))}({value}, {dest}, {tag}, {version}, {limit})"
}

fun cg_decode(e: int) -> string {
    a := cg_left(cg_arg(e, 1))
    bytes := cg_fresh("binary_bytes")
    dest := cg_fresh("binary_dest")
    source := cg_view(cg_arg(e, 0))
    destination := cg_address(a)
    cg_pre("k_str {bytes};")
    cg_pre("{cp_type(cg_type(a))} *{dest};")
    limit := cg_args(e) > 2 ? cg_value(cg_arg(e, 2), builtins.int_id) : "536870912"
    prefix := kc_tc_expr(e, 17) != 0 ? "kbc" : "kb"
    part_name := cp_name(CpName.TypePart, cg_type(a))
    return "({bytes} = {source}, {dest} = {destination}, {cp_type(cg_type(e))}_from_native({prefix}decode_{part_name}({bytes}, {dest}, {limit})))"
}

fun cg_reset_arena(e, recv: int) -> string {
    parts: list[string]
    arena_value: string
    if tc_expr_kind(recv) == ExprKind.Field {
        st := cg_type(cg_left(recv))
        p := cg_fresh("ar")
        cg_pre("{cp_type(st)} *{p};")
        parts.push("{p} = {cg_address(cg_left(recv))}")
        field := kc_tc_expr(recv, 26)
        for i in 0..kc_tc_type(st, 23) {
            if kc_tc_field(st, i, 2) != field + 1 {
                continue
            }
            member := "{p}->{cg_field_name(st, i)}"
            t := cg_field_type(st, i)
            if tc_kind(t) == TcTypeKind.Map {
                parts.push("{cp_type(t)}_drop(&{member})")
            } else if t == builtins.text_view {
                parts.push("{member} = (k_str){{0}}")
            } else {
                parts.push("{cp_type(t)}_clear(&{member}), {member}.data = 0, {member}.cap = 0")
            }
        }
        arena_value = "{p}->{cg_field_name(st, field)}"
    } else {
        for i in 0..kc_bnd_expression(e, 3) {
            symbol := kc_cg_arena_item(e, i)
            t := kc_tc_symbol(symbol, 1)
            name := cp_name(CpName.Symbol, symbol)
            if tc_kind(t) == TcTypeKind.Map {
                owner := cp_name(CpName.Symbol, kc_bnd_symbol(symbol, 3))
                parts.push("{cp_type(t)}_drop(&{name}), {name}.in = k_arena_get(&{owner})")
            } else {
                parts.push("{cp_type(t)}_clear(&{name}), {name}.data = 0, {name}.cap = 0")
            }
        }
        arena_value = cg_expr(recv)
    }
    parts.push("k_arena_reset({arena_value})")
    return "({cg_join(&parts)})"
}

fun cg_take(e, recv: int) -> string {
    t := cg_type(recv)
    name := cp_type(t)
    if cg_args(e) == 0 {
        if kc_tc_type(t, 12) == 0 {
            return cg_expr(recv)
        }
        return "{name}_take({cg_address(recv)})"
    }
    target := cg_target(recv, false)
    value := cg_value(cg_arg(e, 0), t)
    cg_flush()
    replacement := cg_fresh("replacement")
    previous := cg_fresh("previous")
    pointer := cg_fresh("replace_at")
    cg_line("{name} {replacement} = {value};")
    is_map := tc_kind(t) == TcTypeKind.Map
    address := is_map ? cg_list_address(target) : cg_address(target)
    cg_flush()
    if tc_unaligned(target) {
        cg_line("void *{pointer} = {address};")
        cg_line("{name} {previous}; memcpy(&{previous}, {pointer}, sizeof {previous});")
        if is_map {
            detached := cg_fresh("detached")
            cg_line("{name} {detached} = {name}_take(&{previous});")
            cg_line("{name}_install(&{previous}, {replacement});")
            cg_line("memcpy({pointer}, &{previous}, sizeof {previous});")
            cg_line("{previous} = {detached};")
        } else {
            cg_line("memcpy({pointer}, &{replacement}, sizeof {replacement});")
        }
    } else {
        cg_line("{name} *{pointer} = {address};")
        if is_map {
            cg_line("{name} {previous} = {name}_take({pointer});")
            cg_line("{name}_install({pointer}, {replacement});")
        } else {
            cg_line("{name} {previous} = *{pointer};")
            cg_line("*{pointer} = {replacement};")
        }
    }
    return cg_hoisted(&previous, t)
}

fun cg_string_push(e, recv: int) -> string {
    a := cg_arg(e, 0)
    t := cg_type(a)
    address := cg_address(recv)
    if t == builtins.u8_id {
        return "k_String_push_byte({address}, {cg_expr(a)})"
    }
    if tc_integer(t) {
        return "k_String_push_rune({address}, (i64){cg_expr(a)}, {cg_where(e)})"
    }
    if tc_expr_kind(a) == ExprKind.Call && tc_call_kind(a) == CallKind.TempFormat {
        saved := cg.text_into
        cg.text_into = tc_native_text(&address)
        result := cg_expr(a)
        cg.text_into = saved
        return result
    }
    return "k_String_push({address}, {cg_view(a)})"
}
