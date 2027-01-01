@safe extern fun kc_cg_copy_arguments(e: int, full: bool) -> int

fun cg_full(e, i: int) -> int = kc_tc_item(1, e, i)

fun cg_full_count(e: int) -> int = kc_tc_expr(e, 37)

fun cg_default(t: int) -> string = cp_default(t, cg.constant)

fun cg_constant(e, type_id: int) -> string {
    saved := cg.constant
    cg.constant = true
    result := tc_expr_kind(e) == ExprKind.Literal ? cg_literal_body(e) : cg_value(e, type_id)
    cg.constant = saved
    return result
}

fun cg_c_array_value(arg, t, field: int, value: &string) -> string {
    // A C array field uses a single pair of braces. Kontur arrays have a wrapper.
    head := "(({cp_type(cg_field_type(t, field))}){{{{"
    from := 0
    end := value.len
    if end >= head.len + 3 && value[0..head.len] == head && value[end - 3..] == "}}}})" {
        from = head.len - 2
        end -= 1
    }
    if end - from >= 4 && value[from..from + 2] == "{{{{" && value[end - 2..end] == "}}}}" {
        return value[from + 1..end - 1].clone()
    }
    if value[from..end] != "{{0}}" {
        tc_error(arg, (kc_english() ? "initialize the C array field with {{1, 2, 3}} or set it later with x.{tc_text(15, t, field)} = ..." : "массив в поле структуры C — списком значений {{1, 2, 3}} (или задайте его потом: x.{tc_text(15, t, field)} = ...)"))
    }
    return value[from..end].clone()
}

fun cg_literal_body(e: int) -> string {
    t := cg_type(e)
    count := cg_args(e)
    custom_drop := kc_tc_type(t, 26) != 0
    parts: list[string]
    if count == 0 && custom_drop {
        for i in 0..kc_tc_type(t, 23) {
            field := cg_field_type(t, i)
            if kc_cp_nonzero(field) {
                parts.push(".{cg_field_name(t, i)} = {cg_default(field)}")
            }
        }
        parts.push(".__kontur_live = true")
        return "{{{cg_join(&parts)}}}"
    }
    if count == 0 && kc_cp_nonzero(t) {
        return cp_default_body(t, cg.constant)
    }
    if tc_kind(t) == TcTypeKind.Set {
        for i in 0..count {
            parts.push("((u64)1 << {cg_expr(cg_arg(e, i))})")
        }
        if parts.len == 0 {
            return "{{0}}"
        }
        return "{{{cg_join(&parts, \" | \")}}}"
    }
    if tc_kind(t) == TcTypeKind.Array {
        for i in 0..count {
            parts.push(cg_value(cg_arg(e, i), cg_elem(t)))
        }
        if kc_cp_nonzero(t) {
            for i in count..kc_tc_type(t, 8) {
                parts.push(cg_default(cg_elem(t)))
            }
        }
        if parts.len == 0 {
            return "{{0}}"
        }
        return "{{{{{cg_join(&parts)}}}}}"
    }
    for i in 0..cg_full_count(e) {
        arg := cg_full(e, i)
        field := cg_field_type(t, i)
        if arg == 0 {
            if kc_cp_nonzero(field) {
                parts.push(".{cg_field_name(t, i)} = {cg_default(field)}")
            }
            continue
        }
        value := cg_value(arg, field)
        if cg_field_recast(t, i) {
            if tc_kind(field) == TcTypeKind.Procedure {
                value = "(__typeof__((({cp_type(t)} *)0)->{cg_field_name(t, i)}))({value})"
            } else {
                value = cg_c_array_value(arg, t, i, &value)
            }
        }
        parts.push(".{cg_field_name(t, i)} = {value}")
    }
    if custom_drop {
        parts.push(".__kontur_live = true")
    }
    if parts.len == 0 {
        return "{{0}}"
    }
    return "{{{cg_join(&parts)}}}"
}

fun cg_arena_record(e, t: int) -> string {
    name := cg_fresh("av")
    cg_pre("{cp_type(t)} {name} = {{0}};")
    // Register partial values before an initializer can exit. Only run the
    // outer destructor once all the fields have been constructed.
    result := cg_hoisted(&name, t)
    custom_drop := kc_tc_type(t, 26) != 0
    if custom_drop {
        for i in 0..kc_tc_type(t, 23) {
            field := cg_field_type(t, i)
            if kc_tc_type(field, 12) != 0 {
                member := "{name}.{cg_field_name(t, i)}"
                if kc_tc_type(t, 20) != 0 {
                    cg_cleanup("{{ {cp_type(field)} v = {member}; {cp_drop(field)}(&v); {member} = v; }}")
                } else {
                    cg_own_value(&member, field)
                }
            }
        }
    }
    base := cg_local(e, t, &name)
    steps: list[string]
    for i in 0..kc_tc_type(t, 23) {
        ft := cg_field_type(t, i)
        if cg_full(e, i) == 0 && kc_cp_nonzero(ft) {
            steps.push("{name}.{cg_field_name(t, i)} = {cg_default(ft)}")
        }
    }
    for i in 0..cg_args(e) {
        arg := cg_arg(e, i)
        for j in 0..cg_full_count(e) {
            if cg_full(e, j) != arg {
                continue
            }
            if cg_hoists(arg) || kc_expression_has_effect(arg) {
                cg_flush()
                for k in 0..steps.len {
                    cg_line("{steps[k]};")
                }
                steps.clear()
            }
            ft := cg_field_type(t, j)
            value: string
            if kc_tc_field(t, j, 2) != 0 && ft == builtins.text_view {
                member := ast_field(e, base, j, 0, ft)
                value = cg_arena_string(arg, kc_arena_string_memory(member))
            } else {
                value = cg_value(arg, ft)
            }
            steps.push("{name}.{cg_field_name(t, j)} = {value}")
        }
    }
    if custom_drop {
        steps.push("{name}.__kontur_live = true")
    }
    steps.push(result)
    return "({cg_join(&steps)})"
}

fun cg_ordered_c_array(e, t: int, steps: *list[string], later_exit: bool) -> int {
    ordered := kc_cg_copy_arguments(e, true)
    count := cg_args(e)
    last_hoisted := -1
    for i in 0..count {
        if cg_hoists(cg_arg(e, i)) {
            last_hoisted = i
        }
    }
    element := cg_elem(t)
    for i in 0..count {
        value := cg_sequence_typed(cg_arg(e, i), element, *steps,
            (later_exit || i < last_hoisted) && kc_tc_type(element, 12) != 0)
        kc_ds_argument(ordered, i, value)
    }
    return ordered
}

fun cg_ordered_literal(e, t: int) -> string {
    ordered := kc_cg_copy_arguments(e, true)
    steps: list[string]
    last_hoisted := -1
    count := cg_args(e)
    if kc_tc_expr(e, 32) == 0 {
        i := count
        for i > 0 {
            i -= 1
            if cg_hoists(cg_arg(e, i)) {
                last_hoisted = i
                break
            }
        }
    }
    for i in 0..count {
        arg := cg_arg(e, i)
        want := tc_kind(t) == TcTypeKind.List || tc_kind(t) == TcTypeKind.Array ? cg_elem(t) : cg_type(arg)
        c_array := false
        for j in 0..cg_full_count(e) {
            if cg_full(e, j) == arg {
                want = cg_field_type(t, j)
                c_array = cg_field_recast(t, j) && tc_kind(want) == TcTypeKind.Array && tc_expr_kind(arg) == ExprKind.Literal
            }
        }
        // A later field can leave the function before assembly. Retain ownership
        // of earlier values until the last such field has succeeded.
        value := c_array ? cg_ordered_c_array(arg, want, *steps, i < last_hoisted) :
        cg_sequence_typed(arg, want, *steps, i < last_hoisted && kc_tc_type(want, 12) != 0)
        kc_ds_argument(ordered, i, value)
        for j in 0..cg_full_count(e) {
            if cg_full(e, j) == arg {
                kc_ca_full_set(ordered, j, value)
            }
        }
    }
    return "({cg_join(&steps)}, {cg_raw(ordered)})"
}

fun cg_literal(e, t: int) -> string {
    constant := cg.constant
    count := cg_args(e)
    if !constant && count == 0 && kc_cp_nonzero(t) {
        return cg_default(t)
    }
    kind := tc_kind(t)
    if !constant && kind == TcTypeKind.Array && kc_cp_nonzero(t) && count < kc_tc_type(t, 8) {
        name := cg_fresh("array_default")
        cg_line("{cp_type(t)} {name} = {{0}};")
        result := cg_hoisted(&name, t)
        for i in 0..count {
            value := cg_value(cg_arg(e, i), cg_elem(t))
            cg_flush()
            cg_line("{name}.a[{i}] = {value};")
        }
        cg_line("for (k_int i = {count}; i < {kc_tc_type(t, 8)}; i++) {name}.a[i] = {cg_default(cg_elem(t))};")
        return result
    }
    if kind == TcTypeKind.Struct {
        for i in 0..cg_full_count(e) {
            if cg_full(e, i) != 0 && kc_tc_field(t, i, 2) != 0 && cg_field_type(t, i) == builtins.text_view {
                return cg_arena_record(e, t)
            }
        }
    }
    if !constant && kc_expression_has_effect(e) {
        return cg_ordered_literal(e, t)
    }
    if kind == TcTypeKind.List && count > 0 {
        values: list[string]
        for i in 0..count {
            values.push(cg_value(cg_arg(e, i), cg_elem(t)))
        }
        storage := kc_tc_expr(e, 36)
        if storage != 0 && !constant {
            slots := cg_temp(storage)
            for i in 0..values.len {
                values[i] = "{slots}[{i}] = {values[i]}"
            }
            return "({cg_join(&values)}, (({cp_type(t)}){{.data = {slots}, .len = {count}}}))"
        }
        data := "({cp_type(cg_elem(t))}[{count}]){{{cg_join(&values)}}}"
        if kc_tc_expr(e, 32) != 0 {
            return "(({cp_type(t)}){{.data = {data}, .len = {count}}})"
        }
        return "{cp_type(t)}_of({data}, {count})"
    }
    return "(({cp_type(t)}){cg_literal_body(e)})"
}

fun cg_variadic(e, t: int) -> string {
    count := cg_args(e)
    if count == 0 {
        if cg.constant {
            return "(({cp_type(t)}){{0}})"
        }
        return cg_default(t)
    }
    element := cg_elem(t)
    values: list[string]
    steps: list[string]
    ordered := kc_expression_has_effect(e)
    for i in 0..count {
        value := cg_value(cg_arg(e, i), element)
        if ordered {
            value = cg_sequence(cp_type(element), &value, *steps)
        }
        values.push(value)
    }
    result := "(({cp_type(t)}){{({cp_type(element)}[{count}]){{{cg_join(&values)}}}, {count}, 0}})"
    if steps.len > 0 {
        return "({cg_join(&steps)}, {result})"
    }
    return result
}

