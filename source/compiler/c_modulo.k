// A symbol at depth zero may be a temporary introduced by argument
// sequencing. It is not an invariant, even if it has only one definition.
fun cg_divisor(s, e: int) -> int {
    if kc_bnd_debug() || cg.frame || s == 0 || kb_kind(s) != StmtKind.Range || kb_s(s, 9) != 0 ||
    cg_iterator_value(s) == 0 || cg_iterator(s) == 0 || tc_expr_kind(cg_iterator(s)) != ExprKind.Range ||
    tc_expr_kind(e) != ExprKind.Binary || cg_op(e) != LexKind.Percent && cg_op(e) != LexKind.Slash {
        return 0
    }
    t := cg_type(e)
    if !cg_plain_integer(t) || kc_tc_type(t, 7) != 0 || cg_type(cg_left(e)) != t || cg_type(cg_right(e)) != t {
        return 0
    }
    operand := cg_integer_operand(cg_right(e))
    d := operand != 0 ? operand : cg_right(e)
    symbol := cg_symbol(d)
    if tc_expr_kind(d) != ExprKind.Ident || symbol == 0 || cg_reference(symbol) || kc_tc_symbol(symbol, 3) != 0 ||
    cg_symbol_kind(symbol) != TcSymbolKind.Parameter && !cg_plain_local(symbol) ||
    kc_sf_symbol(symbol, 0) == 0 || kc_sf_symbol(symbol, 0) >= kc_sf_symbol(cg_iterator_value(s), 0) {
        return 0
    }
    return kb_region_keeps(KbRegion{statement: cg_inner(s)}, KbFact{index: symbol}) ? symbol : 0
}

fun cg_loop_div32(e: int) -> bool {
    if cg.constant || cg_divisor(cg_current_loop(), e) == 0 {
        return false
    }
    a := cg_left(e)
    for cg_bits(cg_type(a)) > 32 && kc_tc_type(cg_type(a), 7) == 0 {
        a = cg_integer_operand(a)
        if a == 0 {
            return false
        }
    }
    return kc_tc_type(cg_type(a), 7) == 0 && cg_bits(cg_type(a)) <= 32
}

fun cg_index_operand(key: int) -> int {
    x := cg_type(key) == builtins.int_id ? cg_integer_operand(key) : 0
    return x != 0 ? x : key
}

// Only a positive divisor bounded by the current length makes every
// unsigned remainder safe. Capacity is not a bound on initialized values.
fun cg_modulo_range(s: int, start, limit, index: &string) -> bool {
    root := kc_tc_proc(cg.procedure, 17)
    body := cg_inner(s)
    count := cg_count(body)
    if !cg_fast_range(s) || kb_s(s, 26) != 0 || cg_labeled(s) || root == 0 || count < 1 || count > 2 {
        return false
    }
    update := cg_child(body, count - 1)
    if !cg_single_update(update) || !kb_fill_scalar(cg_rhs(update, 0)) {
        return false
    }
    at := cg_lhs(update, 0)
    if tc_expr_kind(at) != ExprKind.Index || cg_unchecked(at) || tc_expr_kind(cg_left(at)) != ExprKind.Ident ||
    tc_kind(cg_type(cg_left(at))) != TcTypeKind.List || kc_tc_type(cg_type(cg_left(at)), 18) != 0 || !tc_numeric(cg_type(at)) {
        return false
    }
    list := cg_symbol(cg_left(at))
    if !cg_plain_local(list) || kc_tc_symbol(list, 4) == 0 || kc_tc_type(cg_symbol_type(list), 17) != 0 ||
    cg_storage_field(cg_storage(list), CgStorage.PackedType) != 0 {
        return false
    }
    key := cg_index_operand(cg_right(at))
    if count == 2 {
        decl := cg_child(body, 0)
        if kb_kind(decl) != StmtKind.Variable || kb_s(decl, 3) != 1 || kb_s(decl, 2) != 1 ||
        tc_expr_kind(key) != ExprKind.Ident || cg_symbol(key) != cg_declaration(decl, 0) ||
        !cg_plain_local(cg_symbol(key)) || cg_type(key) != cg_type(cg_rhs(decl, 0)) {
            return false
        }
        key = cg_index_operand(cg_rhs(decl, 0))
    }
    d := cg_divisor(s, key)
    if d == 0 || cg_op(key) != LexKind.Percent || cg_hoists(cg_left(key)) ||
    !kb_region_keeps(KbRegion{statement: root}, KbFact{index: d}) ||
    cg_owner_definitions(root, list) != 1 || !kb_region_keeps(KbRegion{statement: body}, KbFact{list: list}) {
        return false
    }
    bound := cg_fresh("mod_limit")
    cg_line("const u64 {bound} = (u64)({cg_expr(cg_right(key))});")
    cg_line("if ({bound} && {bound} <= (u64){cg_name(list)}.len) {{")
    cg_loop_stack(s)
    cg_indent(1)
    kc_tc_expr_set(at, 59, 1)
    cg_scalar_range(s, start, limit, index)
    kc_tc_expr_set(at, 59, 0)
    cg_indent(-1)
    cg_line("}} else {{")
    cg_indent(1)
    cg_scalar_range(s, start, limit, index)
    cg_indent(-1)
    cg_loop_stack(0)
    cg_line("}}")
    return true
}
