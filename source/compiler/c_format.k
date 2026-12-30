@safe extern fun kc_cg_source_name(e: int) -> int

fun cg_bool(value: bool) -> string = value ? "true" : "false"

fun cg_plain_text(tx: &string, a: int, value: &string) -> string {
    t := cg_type(a)
    if tc_aggregate_format(t) {
        return "{cp_printer(t, kc_tc_source_package(a))}(&{tx}, {value})"
    }
    if t == builtins.f32_id || tc_half(t) {
        return "k_text_float32(&{tx}, {cp_float_value(t, value)})"
    }
    if t == builtins.rune_id {
        return "k_text_rune(&{tx}, {value})"
    }
    switch tc_kind(t) {
    case TcTypeKind.Str:
        return "k_text_str(&{tx}, {value})"
    case TcTypeKind.String:
        return "k_text_str(&{tx}, k_String_view({value}))"
    case TcTypeKind.Bool:
        return "k_text_bool(&{tx}, {value})"
    case TcTypeKind.Float:
        return "k_text_float(&{tx}, (f64){value})"
    case TcTypeKind.Int:
        if cg_signed(t) {
            return "k_text_int(&{tx}, (i64){value})"
        }
        return "k_text_uint(&{tx}, (u64){value})"
    case TcTypeKind.Error:
        return "k_text_error(&{tx}, {value})"
    case TcTypeKind.Enum:
        return "k_text_str(&{tx}, kE_{cp_type(t)}_name({value}))"
    case TcTypeKind.Handle:
        return "k_text_handle(&{tx}, {value})"
    case TcTypeKind.Set:
        return "k_text_set(&{tx}, {value}, kE_{cp_type(cg_elem(t))}_names, {kc_tc_type(cg_elem(t), 11)})"
    default:
        if kc_tc_type(t, 3) != 0 {
            name := cp_type(t)
            return "k_text_{name[2..]}(&{tx}, {value})"
        }
        if kc_tc_type(t, 4) != 0 {
            return "k_text_mat{kc_tc_type(t, 4)}(&{tx}, {value})"
        }
        if kc_tc_type(t, 6) != 0 {
            return "k_text_quat(&{tx}, {value})"
        }
        return "(void)0"
    }
}

fun cg_put_text(tx: &string, a: int, spec: &string) -> string {
    t := cg_type(a)
    value := tc_aggregate_format(t) ? cg_address_temp(a) : cg_expr(a)
    sp := tc_parse_spec(spec)
    if !sp.valid {
        return cg_plain_text(tx, a, &value)
    }
    put: string
    if sp.precision >= 0 && tc_kind(t) == TcTypeKind.Float {
        put = "k_text_float_prec(&{tx}, (f64){cp_float_value(t, &value)}, {sp.precision})"
    } else if sp.base != 0 && tc_integer(t) {
        base := sp.base == 'b' ? 2 : sp.base == 'o' ? 8 : 16
        upper := cg_bool(sp.base == 'X')
        v := cg_fresh("fv")
        cg_pre("{cp_type(t)} {v};")
        if cg_signed(t) {
            put = "({v} = {value}, k_text_int_base(&{tx}, {v} < 0 ? 0 - (u64){v} : (u64){v}, {v} < 0, {base}, {upper}))"
        } else {
            put = "({v} = {value}, k_text_int_base(&{tx}, (u64){v}, false, {base}, {upper}))"
        }
    } else {
        put = cg_plain_text(tx, a, &value)
    }
    if sp.width == 0 {
        return put
    }
    offset := cg_fresh("fm")
    cg_pre("size_t {offset};")
    return "({offset} = {tx}.len, {put}, k_text_pad(&{tx}, {offset}, {sp.width}, {cg_bool(sp.left)}, {cg_bool(sp.zero)}))"
}

fun cg_flush_literal(parts: *list[string], literal: *string, tx: &string) {
    if literal.len != 0 {
        parts.push("k_text_str(&{tx}, K_STR(\"{cp_escape(literal)}\"))")
        literal.clear()
    }
}

fun cg_format_spec(e, i: int) -> string {
    if i < kc_tc_expr(e, 35) {
        return tc_text(18, e, i)
    }
    return ""
}

fun cg_format(e: int, owned: bool) -> string {
    kind := tc_call_kind(e)
    into: string
    if kind == CallKind.TempFormat {
        into = tr_text(cg.text_into)
    }
    cg.text_into = 0
    tx := cg_fresh("tx")
    // An interpolation that calls arbitrary code can reset temporary storage.
    // Only plain reads may borrow a destination's spare capacity.
    arena_text := kind == CallKind.TempFormat && into.len == 0 && !owned
    memory := kc_tc_expr(e, 45)
    arena_symbol := kc_tc_expr(e, 44)
    tail := into.len > 0 && kc_tc_expr(e, 46) != 0 && !cg.frame
    for i in 1..cg_args(e) {
        arg := cg_arg(e, i)
        if memory == 0 && arena_symbol == 0 && kc_expression_has_effect(arg) {
            arena_text = false
        }
        if tail {
            t := cg_type(arg)
            tail = tc_expr_kind(arg) == ExprKind.Ident && cg_symbol(arg) != 0 &&
            (tc_string(t) || tc_integer(t) || t == builtins.bool_id) && cg_format_spec(e, i).len == 0
        }
    }
    explicit_arena: string
    if memory != 0 {
        explicit_arena = "k_arena_get({cg_address(memory)})"
    } else if arena_symbol != 0 {
        prefix := cg_reference(arena_symbol) ? "" : "&"
        explicit_arena = "k_arena_get({prefix}{cp_name(CpName.Symbol, arena_symbol)})"
    }
    if tail {
        dest := cg_fresh("append")
        cg_pre("k_String *{dest} = {into};")
        cg_pre("k_Text {tx} = k_text_tail({dest});")
        into = dest
    } else {
        init := !arena_text ? "0" : explicit_arena.len > 0 ? ".arena = {explicit_arena}" : ".temporary = true"
        cg_pre("k_Text {tx} = (k_Text){{{init}}};")
    }
    if !cg.constant && cg_scope_count() > 0 {
        cg_cleanup("k_text_free(&{tx});")
    }
    parts: list[string]
    text := tc_text(2, cg_arg(e, 0))
    literal: string
    arg := 1
    i, start := 0, 0
    for i + 1 < text.len {
        c := text[i]
        next := text[i + 1]
        if (c == 123 || c == 125) && c == next {
            literal.push(text[start..i + 1])
        } else if c == 123 && next == 125 {
            literal.push(text[start..i])
            cg_flush_literal(*parts, *literal, &tx)
            if arg < cg_args(e) {
                // Flush before evaluating a piece that can propagate an error.
                cg_flush()
                for j in 0..parts.len {
                    cg_line("{parts[j]};")
                }
                parts.clear()
                piece := cg_put_text(&tx, cg_arg(e, arg), cg_format_spec(e, arg))
                cg_flush()
                cg_line("{piece};")
                arg += 1
            }
        } else {
            i += 1
            continue
        }
        i += 2
        start = i
    }
    literal.push(text[start..])
    if kind == CallKind.Print && tc_text(0, cg_left(e)) == "println" {
        literal.push("\n")
    }
    cg_flush_literal(*parts, *literal, &tx)
    if kind == CallKind.Print {
        parts.push("k_text_print(&{tx})")
    } else if kind == CallKind.ErrorNew {
        parts.push("k_error_text(&{tx})")
    } else if owned {
        parts.push("k_text_owned(&{tx})")
    } else if into.len != 0 {
        parts.push("k_text_into({into}, &{tx})")
    } else if explicit_arena.len != 0 {
        parts.push("k_text_arena({explicit_arena}, &{tx})")
    } else {
        parts.push("k_text_temp(&{tx})")
    }
    if cg_readable() && !cg.constant {
        cg_flush()
        for j in 0..parts.len - 1 {
            cg_line("{parts[j]};")
        }
        return parts[parts.len - 1].clone()
    }
    return "({cg_join(&parts)})"
}

fun cg_argument_source(a: int) -> string {
    start := diagnostic_site(kc_tc_expr(a, 58))
    end := diagnostic_site(kc_vs_read(3, a, 0))
    raw := kc_source_line(start.file, start.line - 1)
    if raw == 0 {
        return "?"
    }
    line := tr_text(raw)
    if start.line == end.line && start.file == end.file {
        span := source_columns(&line, start.column, end.column)
        if span.end < span.first {
            return ""
        }
        return sh_trim(line[span.first..span.end])
    }
    span := source_columns(&line, start.column, start.column)
    return "{sh_trim(line[span.first..])} …"
}

fun cg_debug(e: int) -> string {
    tx := cg_fresh("tx")
    cg_pre("k_Text {tx} = {{0}};")
    parts: list[string]
    file := tr_text(kc_cg_source_name(e))
    literal := "{file}:{kc_vs_read(4, cg_position(e), 1)}: "
    for i in 0..cg_args(e) {
        a := cg_arg(e, i)
        if i > 0 {
            literal.push(", ")
        }
        if tc_expr_kind(a) == ExprKind.String && kc_tc_expr(a, 9) == 0 {
            literal.push(tc_text(2, a))
            continue
        }
        if !tc_literal(a) && tc_expr_kind(a) != ExprKind.Boolean {
            literal.push("{cg_argument_source(a)} = ")
        }
        cg_flush_literal(*parts, *literal, &tx)
        parts.push("{cp_printer(cg_type(a), 0)}(&{tx}, {cg_address_temp(a)})")
    }
    cg_flush_literal(*parts, *literal, &tx)
    parts.push("k_text_debug(&{tx})")
    return "({cg_join(&parts)})"
}
