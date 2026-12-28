fun cg_helper_name(prefix: &string) -> string {
    mode := cg.frame ? "step" : "body"
    name := cp_name(CpName.Procedure, cg.procedure)
    number := cg.helper_count
    cg.helper_count += 1
    return "k_{prefix}_{mode}_{name}_{number}"
}

fun cg_lane_map(s: int) {
    st := cg_helper_name("map")
    ptr_name := cg_address_temp(cg_iterator(s))
    cg_flush()
    body := tr_text(kc_lane_statement(s, 4))
    steps := kc_lane_statement(s, 5)
    cost := kc_lane_statement(s, 6)
    cp_put(kc_cp_helpers(), "\nK_U32_MAP({st}, {steps}, {body})\n")
    data := cg_fresh("lanes")
    n := cg_fresh("length")
    cg_line("u32 *{data} = ({ptr_name})->data;")
    cg_line("k_int {n} = ({ptr_name})->len;")
    if kc_lane_statement(s, 7) != 0 {
        cg_line("static k_int {st}_cpu_limit;")
        cg_line("k_compute_map({st}, {data}, {n}, {cost}, \"for(uint step=0u;step<{steps}u;++step){{{body}}}\", &{st}_cpu_limit);")
    } else {
        threshold := (16000000 + cost - 1) / cost
        minimum := steps == 1 ? 1048576 : 4096
        if threshold < minimum {
            threshold = minimum
        }
        multicore := steps == 1 ? " && k_cpus() > 1" : ""
        cg_line("if ({n} >= {threshold}{multicore}) k_par_for({st}, {data}, {n});")
        cg_line("else if ({n}) {st}({data}, 0, 0, {n});")
    }
}

// The only varying memory in a vectorizable loop belongs to this row.
fun cg_soa_expression(e, element: int) -> bool {
    if e == 0 || cg_type(e) == 0 || !kb_numeric_bool(cg_type(e)) {
        return false
    }
    switch tc_expr_kind(e) {
    case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean:
        return true
    case ExprKind.Ident:
        symbol := cg_symbol(e)
        return symbol != 0 && symbol != element && !cg_reference(symbol)
    case ExprKind.Field:
        return kc_tc_expr(e, 15) >= 0 || (kc_tc_expr(e, 26) >= 0 && tc_expr_kind(cg_left(e)) == ExprKind.Ident && cg_symbol(cg_left(e)) == element)
    case ExprKind.Unary:
        op := cg_op(e)
        return (op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Tilde || op == LexKind.Bang) && cg_soa_expression(cg_left(e), element)
    case ExprKind.Binary:
        return cg_soa_expression(cg_left(e), element) && cg_soa_expression(cg_right(e), element)
    case ExprKind.Call:
        return tc_call_kind(e) == CallKind.SizeOf || (tc_call_kind(e) == CallKind.Convert && cg_args(e) == 1 && cg_soa_expression(cg_arg(e, 0), element))
    default:
        return false
    }
}

fun cg_soa_independent(s, element: int) -> bool {
    if s == 0 {
        return false
    }
    if cg_statement_kind(s) == StmtKind.Block {
        for i in 0..cg_count(s) {
            if !cg_soa_independent(cg_child(s, i), element) {
                return false
            }
        }
        return true
    }
    if cg_statement_kind(s) != StmtKind.Assign || kc_sc_statement(s, 36) != 1 || kc_sc_statement(s, 37) != 1 {
        return false
    }
    dst := cg_lhs(s, 0)
    return tc_expr_kind(dst) == ExprKind.Field && kc_tc_expr(dst, 26) >= 0 &&
    tc_expr_kind(cg_left(dst)) == ExprKind.Ident && cg_symbol(cg_left(dst)) == element &&
    cg_soa_expression(dst, element) && cg_soa_expression(cg_rhs(s, 0), element)
}

fun cg_bind_columns(symbol, t: int, columns, index: &string) {
    kc_tc_symbol_set(symbol, 24, tc_native_text(columns))
    kc_tc_symbol_set(symbol, 25, t)
    kc_tc_symbol_set(symbol, 26, tc_native_text(index))
}

fun cg_column_body(s: int, counter: &string) {
    _ = cg_scope(true)
    cg_give_point(s, counter)
    cg_loop_start(s)
    cg_block(cg_inner(s))
    cg_loop_end(s)
    cg_pop()
    cg_close()
}

fun cg_aosoa_blocks(s: int, columns, index, counter, start, limit: &string) {
    t := cg_type(cg_iterator(s))
    width := kc_ce_type(t, 1)
    val := cg_iterator_value(s)
    base := cg_fresh("block_base")
    block := cg_fresh("field_block")
    lane := cg_fresh("lane")
    count := cg_fresh("lanes")
    label := cg_fresh("aosoa_end")
    kc_sc_statement_set(s, 45, tc_native_text(&label))
    kc_sc_statement_set(s, 46, 0)
    cg_line("for (k_int {base} = {start}; {base} < {limit}; {base} += {width}) {{")
    cg_indent(1)
    cg_line("{cp_type(t)}_Block *{block} = &{columns}->blocks[(u64){base} / {width}];")
    cg_line("k_int {count} = {limit} - {base} < {width} ? {limit} - {base} : {width};")
    cg_bind_columns(val, t, columns, index)
    kc_tc_symbol_set(val, 27, tc_native_text(&block))
    kc_tc_symbol_set(val, 28, tc_native_text(&lane))
    // Constant full blocks enable unrolling. The tail retains its exact size.
    split := !kc_task_give_on() && width >= 4 && width <= 16 && cg_soa_independent(cg_inner(s), val)
    passes := split ? 2 : 1
    for pass in 0..passes {
        full := split && pass == 0
        bound := count.clone()
        if full {
            cg_line("#if defined(__clang__) && (defined(__aarch64__) || defined(__x86_64__))")
            cg_line("if ({count} == {width})")
            bound = "{width}"
        }
        cg_line("for (k_int {lane} = 0; {lane} < {bound}; {lane}++) {{")
        cg_indent(1)
        cg_line("k_int {index} = {base} + {lane};")
        key := cg_iterator_key(s)
        if key != 0 {
            cg_line("k_int {cg_name(key)} = {index};")
        }
        cg_column_body(s, counter)
        if full {
            cg_line("else")
            cg_line("#endif")
        }
    }
    cg_close()
    if kc_sc_statement(s, 46) != 0 {
        cg_line("{label}: ;")
    }
}

