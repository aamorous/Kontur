fun cg_fast_range(s: int) -> bool = !kc_bnd_debug() && !cg.frame && !kc_task_give_on() &&
kc_tc_expr(cg_iterator(s), 40) == 0

fun cg_guarded_indices(s: int, access: &CgRangeAccess, guarded: *list[int]) -> int {
    if cg_type(cg_iterator(s)) != builtins.int_id {
        return 0
    }
    lane := cg_iterator_value(s)
    for write in &access.writes {
        if cg_symbol(cg_lhs(write, 0)) == lane {
            return 0
        }
    }
    cursor := access.lists.len == 1 ? cg_unit_cursor(access, s) : 0
    for e in &access.checked {
        symbol := cg_symbol(cg_right(e))
        if symbol == cg_iterator_value(s) || cursor != 0 && symbol == cursor {
            guarded.push(e)
        }
    }
    return cursor
}

fun cg_snapshot_range(s: int, start, limit, index: &string) -> bool {
    if !cg_fast_range(s) {
        return false
    }
    access: CgRangeAccess
    if !cg_keeps_headers(cg_inner(s), *access) || access.lists.len == 0 {
        return false
    }
    guarded: list[int]
    cursor := cg_guarded_indices(s, &access, *guarded)
    saved: list[string]
    limits: list[string]
    for list in &access.lists {
        symbol := cg_symbol(list)
        saved.push(cg_name(symbol))
        header := cg_fresh("header")
        value := cg_expr(list)
        cg_flush()
        cg_line("{cp_type(cg_type(list))} {header} = {value};")
        if cg_reference(symbol) {
            cg_rename(symbol, "(&{header})")
        } else {
            cg_rename(symbol, &header)
        }
        // Check each referenced list once before the loop. An empty
        // range, a short list or a negative start falls through to the
        // original loop with all source-order traps intact.
        for e in &guarded {
            if cg_symbol(cg_left(e)) == symbol {
                comparison := cursor != 0 ? "<" : "<="
                limits.push("{limit} {comparison} {header}.len")
                break
            }
        }
    }
    if guarded.len != 0 {
        initial: string
        if cursor != 0 {
            initial = " && {cg_name(cursor)} == {start}"
        }
        condition := cg_join(&limits, " && ")
        cg_line("if ({start} >= 0 && {condition}{initial}) {{")
        cg_indent(1)
        for e in &guarded {
            kc_tc_expr_set(e, 59, 1)
        }
        if !cg_exchange(s, cg_symbol(access.lists[0]), cursor, start, limit, index) {
            cg_scalar_range(s, start, limit, index)
        }
        for e in &guarded {
            kc_tc_expr_set(e, 59, 0)
        }
        cg_indent(-1)
        cg_line("}} else {{")
        cg_indent(1)
    }
    // Preserve the first failing access and its original position.
    cg_scalar_range(s, start, limit, index)
    if guarded.len != 0 {
        cg_close()
    }
    for i in 0..access.lists.len {
        cg_rename(cg_symbol(access.lists[i]), saved[i])
    }
    return true
}

fun cg_span(text: &string) -> string = "({text}).data, (size_t)({text}).len * sizeof(*({text}).data)"

fun cg_disjoint_range(s: int, start, limit, index: &string) -> bool {
    body := cg_inner(s)
    if !cg_fast_range(s) || cg_count(body) != 1 {
        return false
    }
    assign := cg_child(body, 0)
    access: CgRangeAccess
    lane := cg_iterator_value(s)
    if !cg_single_update(assign) || kb_s(assign, 17) != 0 || tc_expr_kind(cg_lhs(assign, 0)) != ExprKind.Index ||
    !cg_range_scalar(cg_lhs(assign, 0), lane, *access) || !cg_range_scalar(cg_rhs(assign, 0), lane, *access) ||
    access.lists.len < 2 {
        return false
    }
    dst := cg_span(cg_expr(access.lists[0]))
    checks: list[string]
    for i in 1..access.lists.len {
        src := cg_span(cg_expr(access.lists[i]))
        checks.push("k_mem_apart({dst}, {src})")
    }
    cg_flush()
    cg_line("#if (defined(__clang__) || (defined(__GNUC__) && __GNUC__ >= 5)) && !defined(__TINYC__) && !defined(__XCC)")
    guard := cg_join(&checks, " && ")
    cg_line("if ({guard}) {{")
    cg_line("#ifdef __clang__")
    cg_line("#pragma clang loop vectorize(assume_safety)")
    cg_line("#else")
    cg_line("#pragma GCC ivdep")
    cg_line("#endif")
    cg_scalar_range(s, start, limit, index)
    cg_line("}} else")
    cg_line("#endif")
    cg_line("{{")
    cg_scalar_range(s, start, limit, index)
    cg_line("}}")
    return true
}
