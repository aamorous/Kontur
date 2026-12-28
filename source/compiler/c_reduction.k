struct CgSum {
    dst, mask: int
    op: LexKind
}

fun cg_invariant_mask(mask, dst, each, loop: int) -> bool {
    base := mask
    for {
        inner := cg_integer_operand(base)
        if inner == 0 {
            break
        }
        base = inner
    }
    if tc_expr_kind(base) == ExprKind.Integer {
        return true
    }
    symbol := cg_symbol(base)
    return tc_expr_kind(base) == ExprKind.Ident && kb_list_symbol(symbol) && cg_unaliased(symbol) &&
    symbol != dst && !cg_bound_by(symbol, each) && !cg_bound_by(symbol, loop)
}

// Storage selection and reduction emission use exactly the same proof.
fun cg_match_sum(loop, each: int, lane: &string, bits: bool) -> CgSum {
    if !cg_plain_range(loop) || !cg_can_fold(cg.frame) || each == 0 || cg_labeled(each) || cg_count(cg_inner(each)) != 1 ||
    lane.len == 0 || !bits && lane != "u8" && lane != "u16" {
        return CgSum{}
    }
    item := cg_iterator_value(each)
    t := cg_symbol_type(item)
    flag := bits && t == builtins.bool_id
    if !tc_integer(t) && !flag {
        return CgSum{}
    }
    add := cg_child(cg_inner(each), 0)
    dst := cg_sum_target(add, each, loop)
    if dst == 0 || cg_bits(cg_symbol_type(dst)) != 64 {
        return CgSum{}
    }
    value := cg_rhs(add, 0)
    for {
        inner := cg_integer_operand(value)
        if inner == 0 || kc_tc_type(cg_type(inner), 7) != kc_tc_type(cg_type(value), 7) ||
        cg_bits(cg_type(inner)) > cg_bits(cg_type(value)) {
            break
        }
        value = inner
    }
    if flag && tc_integer(cg_type(value)) {
        input := cg_cast_input(value)
        if input != 0 && cg_type(input) == builtins.bool_id {
            value = input
        }
    }
    x := value
    plan := CgSum{dst: dst}
    if tc_expr_kind(value) == ExprKind.Binary {
        op := cg_op(value)
        if bits || op != LexKind.Amp && op != LexKind.Pipe && op != LexKind.Caret || !tc_integer(cg_type(value)) ||
        cg_type(cg_left(value)) != cg_type(value) || cg_type(cg_right(value)) != cg_type(value) {
            return CgSum{}
        }
        plan.op = op
        x = cg_left(value)
        plan.mask = cg_right(value)
        if tc_expr_kind(x) != ExprKind.Ident || cg_symbol(x) != item {
            x = cg_right(value)
            plan.mask = cg_left(value)
        }
        if !cg_invariant_mask(plan.mask, dst, each, loop) {
            return CgSum{}
        }
    }
    if tc_expr_kind(x) != ExprKind.Ident || cg_symbol(x) != item {
        return CgSum{}
    }
    return plan
}

// Retain row offsets whenever a single consumer observes a boundary.
fun cg_flat_rows(decl, symbol: int) -> bool {
    storage := cg_storage(symbol)
    fill := cg_storage_field(storage, CgStorage.Fill)
    lane := cg_storage_text(storage, CgStorage.RowType)
    seen := false
    for i in 0..kb_s(decl, 25) {
        use := kb_following(decl, i)
        if use == fill || kb_statement_free(use, symbol) {
            continue
        }
        each := kb_private_row(use, symbol)
        if each == 0 || cg_match_sum(use, each, &lane, false).dst == 0 {
            return false
        }
        seen = true
    }
    return seen
}

fun cg_commit_sum(dst: int, sum: &string) {
    name := cg_name(dst)
    cg_line("{name} = ({cp_type(cg_symbol_type(dst))})((u64){name} + {sum});")
}

// A block of 65536 unsigned 16-bit lanes fits in u32. Add higher mask
// bits separately so a negative OR/XOR mask keeps its sign extension.
fun cg_sum_lanes(plan: CgSum, owner, items, lane: &string) {
    length := cg_fresh("packed_len")
    at := cg_fresh("at")
    count := cg_fresh("count")
    sum := cg_fresh("partial_sum")
    j := cg_fresh("j")
    wide := cg_fresh("wide_sum")
    target := cg_name(plan.dst)
    cg_line("k_int {length} = {owner}.len;")
    cg_line("if ({length} > 0) {{")
    cg_indent(1)
    cg_line("u64 {wide} = (u64){target};")
    elem := "{items}[{at} + {j}]"
    if plan.mask != 0 {
        m := cg_fresh("packed_mask")
        v := cg_expr(plan.mask)
        cg_flush()
        cg_line("{cp_type(cg_type(plan.mask))} {m} = {v};")
        if plan.op != LexKind.Amp {
            maximum := lane == "u8" ? "UINT8_MAX" : "UINT16_MAX"
            cg_line("{wide} += ((u64){m} & ~(u64){maximum}) * (u64){length};")
        }
        op := plan.op == LexKind.Amp ? "&" : plan.op == LexKind.Caret ? "^" : "|"
        elem = "({lane})({elem} {op} ({lane}){m})"
    }
    cg_line("for (k_int {at} = 0; {at} < {length};) {{")
    cg_indent(1)
    cg_line("k_int {count} = {length} - {at} < 65536 ? {length} - {at} : 65536;")
    cg_line("u32 {sum} = 0;")
    cg_line("for (k_int {j} = 0; {j} < {count}; {j}++) {sum} += {elem};")
    cg_line("{wide} += {sum}; {at} += {count};")
    cg_close()
    cg_line("{target} = ({cp_type(cg_symbol_type(plan.dst))}){wide};")
    cg_close()
}

fun cg_packed_sum(loop: int) -> bool {
    it := cg_iterator(loop)
    direct := tc_expr_kind(it) == ExprKind.Ident
    src := direct ? cg_symbol(it) : tc_expr_kind(it) == ExprKind.Range ? kb_length_symbol(cg_right(it)) : 0
    storage := cg_storage(src)
    if storage == 0 {
        return false
    }
    id := cg_storage_field(storage, CgStorage.Fold)
    if id != 0 && cg_folds[id - 1].reader == loop {
        step := cg_folds[id - 1]
        if step.next == 0 {
            cg_commit_sum(step.dst, tr_text(step.sum))
        }
        return true
    }
    if !direct && cg_storage_field(storage, CgStorage.Rows) == 0 {
        return false
    }
    lane := cg_storage_text(storage, direct ? CgStorage.ReadType : CgStorage.RowType)
    bits := direct && cg_storage_field(storage, CgStorage.Bits) != 0
    each := direct ? loop : kb_private_row(loop, src)
    plan := cg_match_sum(loop, each, &lane, bits)
    if plan.dst == 0 {
        return false
    }
    if !direct {
        rows := cg_storage_text(storage, CgStorage.Rows)
        cg_sum_lanes(plan, &rows, "{rows}.data", &lane)
        return true
    }
    owner := cg_name(src)
    items := cg_storage_text(storage, CgStorage.Data)
    if bits {
        n := cg_fresh("word_count")
        j := cg_fresh("word_index")
        total := cg_fresh("ones")
        cg_line("k_int {n} = {owner}.len / 64 + ({owner}.len % 64 != 0);")
        cg_line("u64 {total} = 0;")
        cg_line("for (k_int {j} = 0; {j} < {n}; {j}++) {total} += k_popcount64({items}[{j}]);")
        cg_commit_sum(plan.dst, &total)
    } else {
        cg_sum_lanes(plan, &owner, &items, &lane)
    }
    return true
}
