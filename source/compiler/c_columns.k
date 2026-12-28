// Calls on shorter descriptors preserve semantics when guards can only test
// for unequal lengths and every access uses the current lane.
fun cg_column_mismatch(e: int) -> bool {
    if e == 0 || tc_expr_kind(e) != ExprKind.Binary {
        return false
    }
    if cg_op(e) == LexKind.OrOr {
        return cg_column_mismatch(cg_left(e)) && cg_column_mismatch(cg_right(e))
    }
    x := kb_length_symbol(cg_left(e))
    y := kb_length_symbol(cg_right(e))
    return cg_op(e) == LexKind.Ne && x != 0 && y != 0 &&
    cg_symbol_kind(x) == TcSymbolKind.Parameter && cg_symbol_kind(y) == TcSymbolKind.Parameter
}

fun cg_column_float(t: int) -> bool = t == builtins.f32_id || t == builtins.f64_id

fun cg_column_value(e, lane: int) -> bool {
    if e == 0 || !cg_column_float(cg_type(e)) {
        return false
    }
    switch tc_expr_kind(e) {
    case ExprKind.Index:
        base := cg_left(e)
        return tc_expr_kind(base) == ExprKind.Ident && cg_symbol(base) != 0 &&
        cg_symbol_kind(cg_symbol(base)) == TcSymbolKind.Parameter &&
        tc_expr_kind(cg_right(e)) == ExprKind.Ident && cg_symbol(cg_right(e)) == lane
    case ExprKind.Binary:
        op := cg_op(e)
        return (op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Star) &&
        cg_column_value(cg_left(e), lane) && cg_column_value(cg_right(e), lane)
    case ExprKind.Integer, ExprKind.Float:
        return true
    case ExprKind.Ident:
        return cg_symbol(e) != 0 && cg_symbol_kind(cg_symbol(e)) == TcSymbolKind.Constant
    default:
        return false
    }
}

fun cg_column_step(body: int) -> bool {
    count := cg_count(body)
    if count == 2 {
        guard := cg_child(body, 0)
        if kb_kind(guard) != StmtKind.If || kc_sc_statement(guard, 4) != 0 ||
        kb_s(guard, 23) != 0 || !cg_column_mismatch(cg_transfer(guard)) {
            return false
        }
    } else if count != 1 {
        return false
    }
    step := cg_child(body, count - 1)
    if kb_kind(step) != StmtKind.Range || kb_s(step, 9) != 0 || cg_iterator_key(step) != 0 {
        return false
    }
    it := cg_iterator(step)
    block := cg_inner(step)
    if tc_expr_kind(it) != ExprKind.Range || kc_tc_expr(it, 40) != 0 ||
    tc_expr_kind(cg_left(it)) != ExprKind.Integer || kc_tc_expr(cg_left(it), 17) != 0 ||
    cg_count(block) == 0 || kb_s(block, 17) != 0 {
        return false
    }
    src := kb_length_symbol(cg_right(it))
    if src == 0 || cg_symbol_kind(src) != TcSymbolKind.Parameter {
        return false
    }
    lane := cg_iterator_value(step)
    for i in 0..cg_count(block) {
        a := cg_child(block, i)
        if !cg_single_update(a) || tc_expr_kind(cg_lhs(a, 0)) != ExprKind.Index {
            return false
        }
        op := LexKind(kb_s(a, 16))
        if op != LexKind.Assign && op != LexKind.PlusAssign && op != LexKind.MinusAssign && op != LexKind.StarAssign ||
        !cg_column_value(cg_lhs(a, 0), lane) || !cg_column_value(cg_rhs(a, 0), lane) {
            return false
        }
    }
    return true
}

fun cg_column_chunk(procedure: int, columns: &list[string], start, limit, round, lo, size: &string) {
    items, args: list[string]
    for i in 0..columns.len {
        t := kc_tc_parameter(procedure, i, 0)
        part := cg_fresh("column_part")
        data := cg_fresh("column_data")
        cg_line("{cp_type(cg_elem(t))} {data}[8];")
        cg_line("memcpy({data}, {columns[i]}.data + {lo}, (size_t){size} * sizeof(*{data}));")
        cg_line("{cp_type(t)} {part} = {{ {data}, {size}, {size}, NULL }};")
        items.push(data)
        args.push("&{part}")
    }
    name := cp_name(CpName.Procedure, procedure)
    cg_line("for (k_int {round} = {start}; {round} < {limit}; {round}++) {name}({cg_join(&args)});")
    for i in 0..columns.len {
        cg_line("memcpy({columns[i]}.data + {lo}, {items[i]}, (size_t){size} * sizeof(*{items[i]}));")
    }
}

fun cg_column_tiles(s, call: int, start, limit, round: &string) -> bool {
    if call == 0 || tc_expr_kind(call) != ExprKind.Call || tc_call_kind(call) != CallKind.Proc ||
    kc_bnd_expression(call, 1) != 0 || cg_type(call) != builtins.void_id {
        return false
    }
    p := kc_tc_expr(call, 7)
    count := kc_tc_proc(p, 6)
    body := kc_tc_proc(p, 17)
    if p == 0 || kc_tc_proc(p, 5) != 0 || kc_tc_proc(p, 7) != 0 || count < 2 || count > 5 ||
    kc_tc_expr(call, 37) != count || body == 0 || kb_s(body, 17) != 0 {
        return false
    }
    columns: list[string]
    for i in 0..count {
        t := kc_tc_parameter(p, i, 0)
        arg := cg_full(call, i)
        if ParameterMode(kc_tc_parameter(p, i, 1)) != ParameterMode.Mutate || kc_tc_parameter(p, i, 2) != 0 ||
        tc_kind(t) != TcTypeKind.List || kc_tc_type(t, 17) != 0 || !cg_column_float(cg_elem(t)) ||
        arg == 0 || tc_expr_kind(arg) != ExprKind.Unary || cg_op(arg) != LexKind.Amp ||
        tc_expr_kind(cg_left(arg)) != ExprKind.Ident || cg_type(cg_left(arg)) != t {
            return false
        }
        local := cg_symbol(cg_left(arg))
        if !cg_plain_local(local) || kc_tc_symbol(local, 4) == 0 {
            return false
        }
        columns.push(cg_name(local))
    }
    if !cg_column_step(body) {
        return false
    }
    // Run the original loop on overlap, unequal lengths, very short runs
    // or a backend that may leave a function call per tile and round.
    length := "{columns[0]}.len"
    lo := cg_fresh("column_start")
    cg_line("#if defined(__clang__) && (defined(__aarch64__) || defined(__x86_64__)) && !defined(K_SIMD_PORTABLE)")
    cg_line("if ({start} < {limit} && (u64){limit} - (u64){start} >= 4 && {length} >= 8")
    for i in 1..count {
        x := columns[i]
        cg_line("    && {x}.len == {length}")
        for j in 0..i {
            y := columns[j]
            cg_line("    && k_mem_apart({x}.data, (size_t){length} * sizeof(*{x}.data), {y}.data, (size_t){length} * sizeof(*{y}.data))")
        }
    }
    cg_line(") {{")
    cg_indent(1)
    cg_line("k_int {lo} = 0;")
    cg_line("for (; {length} - {lo} >= 8; {lo} += 8) {{")
    cg_indent(1)
    cg_column_chunk(p, &columns, start, limit, round, &lo, "8")
    cg_close()
    cg_line("if ({lo} < {length}) {{")
    cg_indent(1)
    cg_column_chunk(p, &columns, start, limit, round, &lo, "({length} - {lo})")
    cg_close()
    cg_indent(-1)
    cg_line("}} else")
    cg_line("#endif")
    cg_open()
    cg_scalar_range(s, start, limit, round)
    cg_close()
    return true
}
