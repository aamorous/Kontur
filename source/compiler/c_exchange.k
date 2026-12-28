fun cg_scalar_range(s: int, start, limit, index: &string) {
    t := cp_type(cg_type(cg_iterator(s)))
    cg_line("for ({t} {index} = {start}; {index} < {limit}; {index}++) {{")
    cg_indent(1)
    cg_block(cg_inner(s))
    cg_close()
}

fun cg_range_slot(e, list, index: int) -> bool = tc_expr_kind(e) == ExprKind.Index && cg_unchecked(e) &&
tc_expr_kind(cg_left(e)) == ExprKind.Ident && cg_symbol(cg_left(e)) == list &&
tc_expr_kind(cg_right(e)) == ExprKind.Ident && cg_symbol(cg_right(e)) == index

fun cg_match_exchange(then, elem, list, cursor, lane: int) -> bool {
    save := cg_child(then, 0)
    put := cg_child(then, 1)
    restore := cg_child(then, 2)
    step := cg_child(then, 3)
    return kb_kind(save) == StmtKind.Variable && kb_s(save, 2) == 1 && cg_symbol_type(cg_declaration(save, 0)) == elem &&
    cg_range_slot(cg_rhs(save, 0), list, cursor) &&
    kb_kind(put) == StmtKind.Assign && LexKind(kb_s(put, 16)) == LexKind.Assign &&
    cg_range_slot(cg_lhs(put, 0), list, cursor) && cg_range_slot(cg_rhs(put, 0), list, lane) &&
    kb_kind(restore) == StmtKind.Assign && LexKind(kb_s(restore, 16)) == LexKind.Assign &&
    cg_range_slot(cg_lhs(restore, 0), list, lane) && tc_expr_kind(cg_rhs(restore, 0)) == ExprKind.Ident &&
    cg_symbol(cg_rhs(restore, 0)) == cg_declaration(save, 0) &&
    kb_kind(step) == StmtKind.Assign && LexKind(kb_s(step, 16)) == LexKind.PlusAssign &&
    tc_expr_kind(cg_lhs(step, 0)) == ExprKind.Ident && cg_symbol(cg_lhs(step, 0)) == cursor &&
    tc_expr_kind(cg_rhs(step, 0)) == ExprKind.Integer && kc_tc_expr(cg_rhs(step, 0), 17) == 1
}

// This runs only inside the guarded range. Load both elements before either
// store, including when the cursor and the loop index name the same element.
fun cg_exchange(s, list, cursor: int, start, limit, index: &string) -> bool {
    elem := cg_elem(cg_symbol_type(list))
    if cursor == 0 || !tc_integer(elem) || kc_tc_type(elem, 12) != 0 || cg_count(cg_inner(s)) != 1 {
        return false
    }
    branch := cg_child(cg_inner(s), 0)
    then := kc_sc_statement(branch, 3)
    if kb_kind(branch) != StmtKind.If || kc_sc_statement(branch, 4) != 0 || cg_count(then) != 4 {
        return false
    }
    test := cg_transfer(branch)
    if tc_expr_kind(test) != ExprKind.Binary {
        return false
    }
    op := cg_op(test)
    if !cg_numeric_comparison(op) {
        return false
    }
    lane := cg_iterator_value(s)
    other := cg_range_slot(cg_left(test), list, lane) ? cg_right(test) : cg_range_slot(cg_right(test), list, lane) ? cg_left(test) : 0
    if other == 0 || tc_expr_kind(other) != ExprKind.Ident && tc_expr_kind(other) != ExprKind.Integer ||
    !cg_match_exchange(then, elem, list, cursor, lane) {
        return false
    }
    // Sample the original loop, without speculative loads, to keep the
    // branch for predictable runs and avoid two stores per element.
    sample := cg_fresh("sample")
    name := cg_name(cursor)
    cg_line("k_int {sample} = {start};")
    cg_line("if ({limit} > {start} && {limit} - {start} > 32) {sample} += 8;")
    cg_scalar_range(s, start, &sample, index)
    cg_line("if ({sample} != {start} && ({name} == {start} || {name} == {sample})) {{")
    cg_indent(1)
    cg_scalar_range(s, &sample, limit, index)
    cg_indent(-1)
    cg_line("}} else {{")
    cg_indent(1)
    at := cg_place(cg_lhs(cg_child(then, 2), 0))
    dst := cg_place(cg_lhs(cg_child(then, 1), 0))
    take := cg_fresh("exchange")
    a := cg_fresh("current")
    b := cg_fresh("previous")
    condition := cg_expr(test)
    cg_flush()
    t := cp_type(elem)
    unsigned := kc_tc_type(elem, 7) == 0
    cg_line("for (k_int {index} = {sample}; {index} < {limit}; {index}++) {{")
    cg_indent(1)
    cg_line("bool {take} = {condition};")
    cg_line("{t} {a} = {at}, {b} = {dst};")
    if unsigned {
        delta := cg_fresh("delta")
        cg_line("#if defined(__GNUC__) && !defined(__clang__)")
        cg_line("{t} {delta} = ({t})(({a} ^ {b}) & (0ULL - (u64){take}));")
        cg_line("{dst} = ({t})({b} ^ {delta});")
        cg_line("{at} = ({t})({a} ^ {delta});")
        cg_line("#else")
    }
    cg_line("{dst} = {take} ? {a} : {b};")
    cg_line("{at} = {take} ? {b} : {a};")
    if unsigned {
        cg_line("#endif")
    }
    cg_line("{name} += {take};")
    cg_close()
    cg_close()
    return true
}
