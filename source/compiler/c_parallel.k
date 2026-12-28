struct CgParallel {
    fields, inits, parts: list[string]
    slots: map[int, int]
}

struct CgCapture {
    symbol: int
    name: string
    reference: bool
}

fun cg_reduction(s, i: int) -> int = kc_sc_item(7, s, i)

fun cg_partial(s, i: int) -> int = kc_sc_item(8, s, i)

fun cg_reduction_target(symbol: int) -> string {
    if cg_reference(symbol) {
        return "*{cg_name(symbol)}"
    }
    return cg_name(symbol)
}

// Both bounds are evaluated once, in source order, before creating workers.
fun cg_parallel_input(it: int, plan: *CgParallel) -> string {
    t := cg_type(it)
    name := cp_type(t)
    if tc_expr_kind(it) == ExprKind.Range {
        a := cg_save(&name, cg_expr(cg_left(it)))
        b := cg_save(&name, cg_expr(cg_right(it)))
        plan.fields.push("{name} from;")
        plan.inits.push(a.clone())
        sign := kc_tc_type(t, 7) != 0 ? "s" : "u"
        closed := kc_tc_expr(it, 40) != 0 ? "true" : "false"
        return "k_range_count_{sign}({a}, {b}, {closed}, {cg_where(it)})"
    }
    lp := cg_address_temp(it)
    cg_flush()
    plan.fields.push("{name} *lp;")
    plan.inits.push(lp.clone())
    if tc_kind(t) == TcTypeKind.List {
        return "({lp})->len"
    }
    return "{kc_tc_type(t, 8)}"
}

fun cg_parallel_fields(s: int, plan: *CgParallel) {
    for i in 0..kc_sc_count(4, s) {
        plan.slots[cg_reduction(s, i)] = i + 1
    }
    for i in 0..kc_sc_count(3, s) {
        symbol := kc_sc_item(6, s, i)
        if plan.slots.has(symbol) {
            continue
        }
        plan.fields.push("{cp_type(cg_symbol_type(symbol))} *v{i};")
        prefix := cg_reference(symbol) ? "" : "&"
        plan.inits.push("{prefix}{cg_name(symbol)}")
    }
    for i in 0..kc_sc_count(4, s) {
        symbol := cg_reduction(s, i)
        t := cp_type(cg_symbol_type(symbol))
        parts := cg_fresh("parts")
        cg_line("{t} {parts}[K_PAR_PARTS] = {{0}};")
        if cg_partial(s, i) > 1 {
            k := cg_fresh("seed")
            cg_line("for (int {k} = 0; {k} < K_PAR_PARTS; {k}++) {parts}[{k}] = {cg_reduction_target(symbol)};")
        }
        plan.fields.push("{t} *r{i};")
        plan.inits.push(parts.clone())
        plan.parts.push(parts)
    }
}

fun cg_parallel_merge(s: int, plan: &CgParallel) {
    for i in 0..plan.parts.len {
        symbol := cg_reduction(s, i)
        k := cg_fresh("k")
        a := cg_reduction_target(symbol)
        b := "{plan.parts[i]}[{k}]"
        kind := cg_partial(s, i)
        value: string
        if kind == 1 {
            value = cg_int_operation(LexKind.Plus, cg_symbol_type(symbol), &a, &b, kc_sc_statement_position(s))
            if value.len == 0 {
                value = "({a} + {b})"
            }
        } else {
            op := kind == 2 ? "<" : ">"
            value = "({a} {op} {b}) ? {a} : {b}"
        }
        cg_line("for (int {k} = 0; {k} < K_PAR_PARTS; {k}++) {a} = {value};")
    }
}

fun cg_parallel_bind(s: int, plan: &CgParallel) -> list[CgCapture] {
    saved: list[CgCapture]
    for i in 0..kc_sc_count(3, s) {
        symbol := kc_sc_item(6, s, i)
        saved.push(CgCapture{symbol: symbol, name: cg_name(symbol), reference: cg_reference(symbol)})
        if plan.slots.has(symbol) {
            slot := plan.slots[symbol] - 1
            cg_rename(symbol, "_red{slot}")
            kc_tc_symbol_set(symbol, 34, 0)
        } else {
            cg_rename(symbol, "ctx->v{i}")
            kc_tc_symbol_set(symbol, 34, 1)
        }
    }
    return saved
}

fun cg_parallel_element(s, it: int, k: &string) {
    val := cg_iterator_value(s)
    t := cg_type(it)
    if tc_expr_kind(it) == ExprKind.Range {
        if !cg_ignored(val) {
            cg_line("\t{cp_type(t)} {cg_name(val)} = ({cp_type(t)})(ctx->from + {k});")
        }
        return
    }
    key := cg_iterator_key(s)
    if key != 0 {
        cg_line("\tk_int {cg_name(key)} = {k};")
    }
    if !cg_ignored(val) {
        field := tc_kind(t) == TcTypeKind.List ? "data" : "a"
        star := cg_reference(val) ? "*" : ""
        amp := cg_reference(val) ? "&" : ""
        cg_line("\t{cp_type(cg_elem(t))} {star}{cg_name(val)} = {amp}ctx->lp->{field}[{k}];")
    }
}

fun cg_parallel(s: int) {
    st := cg_helper_name("par")
    it := cg_iterator(s)
    plan: CgParallel
    count := cg_parallel_input(it, *plan)
    cg_parallel_fields(s, *plan)
    context := cg_fresh("par")
    cg_line("struct {st} {context} = {{{cg_join(plan.inits)}}};")
    cg_line("k_par_for({st}_run, &{context}, {count});")
    cg_parallel_merge(s, &plan)

    saved_scopes, saved_pre := cg_scope_base, cg_pre_base
    cg_scope_base = cg_depth
    cg_pre_base = cg_pending.len
    output, indent := cg.output, cg.indent
    cg.output = kc_cp_buffer()
    cg.indent = 0
    saved := cg_parallel_bind(s, &plan)
    fields := cg_join(plan.fields, " ")
    cg_line("struct {st} {{ {fields} }};")
    cg_line("static void {st}_run(void *ctx_, int part, k_int from, k_int to) {{")
    cg_indent(1)
    cg_line("struct {st} *ctx = (struct {st} *)ctx_;")
    cg_line("(void)ctx;")
    for i in 0..plan.parts.len {
        t := cp_type(cg_symbol_type(cg_reduction(s, i)))
        cg_line("{t} _red{i} = ctx->r{i}[part];")
    }
    k := cg_fresh("i")
    cg_line("for (k_int {k} = from; {k} < to; {k}++) {{")
    cg_parallel_element(s, it, &k)
    cg_indent(1)
    _ = cg_scope(true)
    cg_block(cg_inner(s))
    cg_pop()
    cg_close()
    for i in 0..plan.parts.len {
        cg_line("ctx->r{i}[part] = _red{i};")
    }
    cg_close()
    for v in &saved {
        cg_rename(v.symbol, v.name)
        kc_tc_symbol_set(v.symbol, 34, v.reference ? 1 : 0)
    }
    assert(cg_depth == cg_scope_base && cg_pending.len == cg_pre_base)
    cg_scope_base = saved_scopes
    cg_pre_base = saved_pre
    assert(cg.indent == 0)
    kc_cp_copy(kc_cp_helpers(), cg.output)
    kc_cp_release(cg.output)
    cg.output = output
    cg.indent = indent
}
