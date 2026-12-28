fun cg_statement_location(s: int) -> string = cg_location(kc_sc_statement_position(s))

fun cg_case(s, i: int) -> int = kc_sc_item(2, s, i)

fun cg_case_count(s: int) -> int = kc_sc_statement(s, 19)

fun cg_case_statements(clause, scope: int) {
    last := 0
    for i in 0..kc_sc_count(2, clause) {
        last = kc_sc_item(4, clause, i)
        cg_statement(last)
    }
    cg_finish(scope, kc_codegen_last_exits(last))
}

fun cg_case_body(clause: int) {
    cg_indent(1)
    cg_case_statements(clause, cg_scope(false))
    cg_indent(-1)
}

fun cg_case_start(first: bool, condition: &string) {
    if first {
        cg_line("if ({condition}) {{")
    } else {
        cg_line("}} else if ({condition}) {{")
    }
}

fun cg_case_end(first: bool, otherwise: int) {
    if otherwise != 0 {
        cg_line(first ? "{{" : "}} else {{")
        cg_case_body(otherwise)
        cg_line("}}")
    } else if !first {
        cg_line("}}")
    }
    cg_close()
}

fun cg_union_switch(s, e, t: int) {
    address := cg_address(e)
    cg_flush()
    name := cg_fresh("u")
    cg_open()
    cg_line("{cp_type(t)} *{name} = {address};")
    first := true
    otherwise := 0
    for i in 0..cg_case_count(s) {
        clause := cg_case(s, i)
        n := kc_sc_case(clause, 8)
        empty := kc_sc_case(clause, 7) != 0
        if n == 0 && !empty {
            otherwise = clause
            continue
        }
        conditions: list[string]
        if empty {
            conditions.push("{name}->tag == 0")
        }
        for j in 0..n {
            conditions.push("{name}->tag == {kc_sc_item(5, clause, j) + 1}")
        }
        cg_case_start(first, cg_join(&conditions, " || "))
        first = false
        binding := kc_sc_case(clause, 2)
        if binding != 0 {
            cg_indent(1)
            cg_line("{cp_type(cg_symbol_type(binding))} *{cg_name(binding)} = &{name}->u.v{kc_sc_case(clause, 6)};")
            cg_indent(-1)
        }
        cg_case_body(clause)
    }
    if otherwise == 0 && !first && kc_sc_statement(s, 35) != 0 {
        cg_line("}} else {{")
        cg_line("\tk_panic({cg_statement_location(s)}, \"switch по {cp_escape(tc_name(t))}: здесь nil, а case nil нет\");")
    }
    cg_case_end(first, otherwise)
}

// Keep the result in the outer scope so an early exit releases it too.
fun cg_result_switch(s, e, t: int) {
    value := cg_single(e, t)
    cg_flush()
    name := cg_fresh("result")
    cg_open()
    cg_line("{cp_type(t)} {name} = {value};")
    owner := cg_scope(false)
    if kc_tc_type(t, 12) != 0 {
        cg_own_value(&name, t)
    }
    first := true
    otherwise := 0
    for i in 0..cg_case_count(s) {
        clause := cg_case(s, i)
        state := kc_sc_case(clause, 0)
        if state == 0 {
            otherwise = clause
            continue
        }
        neg := state == 1 ? "" : "!"
        cg_case_start(first, "{neg}{name}.ok")
        first = false
        cg_indent(1)
        branch := cg_scope(false)
        binding := kc_sc_case(clause, 2)
        if binding != 0 {
            field := state == 1 ? "value" : "error"
            payload := "{name}.data.{field}"
            bt := cg_symbol_type(binding)
            local := cg_name(binding)
            if cg_reference(binding) {
                cg_line("{cp_type(bt)} *{local} = &{payload};")
            } else if kc_tc_type(bt, 12) != 0 {
                cg_line("{cp_type(bt)} {local} = {cg_move(bt)}(&{payload});")
                cg_own(branch, binding)
            } else {
                cg_line("{cp_type(bt)} {local} = {payload};")
            }
        }
        cg_case_statements(clause, branch)
        cg_indent(-1)
    }
    if otherwise != 0 {
        cg_line(first ? "{{" : "}} else {{")
        cg_case_body(otherwise)
        cg_line("}}")
    } else if !first {
        cg_line("}}")
    }
    cg_end_scope(owner)
    cg_close()
}

fun cg_case_value(pattern, t: int, text, sequenced: bool) -> string {
    if text {
        return cg_view(pattern)
    }
    variant := kc_tc_expr(pattern, 15)
    if variant >= 0 && tc_expr_kind(pattern) == ExprKind.Ident {
        return "{cp_type(t)}_{cp_name(CpName.Variant, t, variant)}"
    }
    return sequenced ? cg_single(pattern, t) : cg_expr(pattern)
}

fun cg_range_test(pattern: int) -> string = kc_tc_expr(pattern, 40) != 0 ? "<=" : "<"

// A later pattern may have side effects. Its prologue must be inside the
// unmatched branch, and a high endpoint is evaluated only after the low one.
fun cg_pattern(pattern, t: int, text: bool, subject, hit: &string) {
    cg_line("if (!{hit}) {{")
    cg_indent(1)
    if tc_expr_kind(pattern) == ExprKind.Range {
        low := cg_single(cg_left(pattern), t)
        cg_flush()
        cg_line("if ({subject} >= {low}) {{")
        cg_indent(1)
        high := cg_single(cg_right(pattern), t)
        cg_flush()
        cg_line("{hit} = {subject} {cg_range_test(pattern)} {high};")
        cg_close()
    } else {
        value := cg_case_value(pattern, t, text, true)
        cg_flush()
        if text {
            cg_line("{hit} = k_str_eq({subject}, {value});")
        } else {
            cg_line("{hit} = {subject} == {value};")
        }
    }
    cg_close()
}

fun cg_switch(s: int) {
    e := cg_transfer(s)
    t := cg_type(e)
    if kc_sc_statement(s, 27) != 0 || tc_kind(t) == TcTypeKind.Result {
        cg_result_switch(s, e, t)
        return
    }
    if tc_kind(t) == TcTypeKind.Union {
        cg_union_switch(s, e, t)
        return
    }
    expression := kc_sc_statement(s, 24) != 0
    sequenced := expression || kc_switch_dynamic_patterns(s)
    text := tc_string(t)
    source := text ? cg_view(e) : sequenced ? cg_single(e, t) : cg_expr(e)
    cg_flush()
    subject := cg_fresh(sequenced ? "subject" : "s")
    cg_open()
    type_name := text ? "k_str" : cp_type(t)
    cg_line("{type_name} {subject} = {source};")
    otherwise := 0
    depth := 0
    for i in 0..cg_case_count(s) {
        clause := cg_case(s, i)
        n := kc_sc_case(clause, 5)
        if n == 0 {
            otherwise = clause
            continue
        }
        if sequenced {
            hit := cg_fresh("matched")
            cg_line("bool {hit} = false;")
            for j in 0..n {
                cg_pattern(kc_sc_item(3, clause, j), t, text, &subject, &hit)
            }
            cg_case_start(true, &hit)
            cg_case_body(clause)
            cg_line("}} else {{")
            cg_indent(1)
        } else {
            conditions: list[string]
            for j in 0..n {
                p := kc_sc_item(3, clause, j)
                if tc_expr_kind(p) == ExprKind.Range {
                    lo := cg_expr(cg_left(p))
                    hi := cg_expr(cg_right(p))
                    conditions.push("({subject} >= {lo} && {subject} {cg_range_test(p)} {hi})")
                } else if text {
                    conditions.push("k_str_eq({subject}, {cg_view(p)})")
                } else {
                    conditions.push("{subject} == {cg_case_value(p, t, false, false)}")
                }
            }
            cg_flush()
            cg_case_start(depth == 0, cg_join(&conditions, " || "))
            cg_case_body(clause)
        }
        depth += 1
    }
    if !sequenced {
        cg_case_end(depth == 0, otherwise)
        return
    }
    scope := cg_scope(false)
    if otherwise != 0 {
        cg_case_statements(otherwise, scope)
    } else {
        if expression {
            cg_line("k_panic({cg_statement_location(s)}, \"switch: no matching case\");")
        }
        cg_pop()
    }
    for _ in 0..depth {
        cg_close()
    }
    cg_close()
}

