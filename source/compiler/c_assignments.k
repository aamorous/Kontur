fun cg_lhs(s, i: int) -> int = kc_ob_item(3, s, i)

fun cg_rhs(s, i: int) -> int = kc_ob_item(2, s, i)

// Save the slice bounds before evaluating the packet. Resolve storage
// afterwards because the packet expression can grow the backing list.
fun cg_store_packet(place, v: int) {
    destination := cg_clone_expr(place)
    span := cg_clone_expr(cg_right(place))
    base := cg_target(cg_left(place), false)
    kc_tc_expr_set(destination, 3, base)
    steps: list[string]
    if cg_left(span) != 0 {
        kc_tc_expr_set(span, 3, cg_sequence_expr(cg_left(span), *steps))
    }
    if cg_right(span) != 0 {
        kc_tc_expr_set(span, 4, cg_sequence_expr(cg_right(span), *steps))
    }
    kc_tc_expr_set(destination, 4, span)
    vt := cg_type(v)
    packet := cg_sequence(cp_type(vt), cg_value(v, vt), *steps)
    t := cg_type(base)
    if tc_kind(t) == TcTypeKind.Array && tc_unaligned(base) {
        // Check logical bounds first. A packed field has no aligned view.
        len := kc_tc_type(t, 8)
        lo := cg_left(span) != 0 ? cg_slice_bound(cg_left(span), *steps) : "0"
        hi := cg_right(span) != 0 ? cg_slice_bound(cg_right(span), *steps) : "{len}"
        if kc_tc_expr(span, 40) != 0 {
            hi = cg_sequence("k_int", "k_slice_end({hi}, {cg_where(span)})", *steps)
        }
        cg_line("k_part_check({lo}, {hi}, {len}, {cg_where(place)});")
        cg_line("if ({hi} - {lo} != {kc_tc_type(vt, 8)}) k_panic({cg_where(place)}, \"simd store: slice length must equal lane count\");")
        address := cg_address(base)
        cg_flush()
        cg_line("memcpy((u8 *)(void *){address} + (size_t){lo} * sizeof({cp_type(cg_elem(vt))}), {packet}.a, sizeof {packet}.a);")
        return
    }
    part := cg_expr(destination)
    cg_flush()
    target := cg_fresh("simd_store")
    cg_line("{cp_type(cg_type(place))} {target} = {part};")
    cg_line("{cp_type(vt)}_store({target}.data, {target}.len, {packet}, {cg_where(place)});")
}

fun cg_update(s: int, op: LexKind) {
    v := cg_rhs(s, 0)
    literal := tc_expr_kind(v) == ExprKind.Integer || tc_expr_kind(v) == ExprKind.Float
    target := cg_target(cg_lhs(s, 0), literal)
    t := cg_type(target)
    position := kc_sc_statement_position(s)
    place := cg_place(target)
    cg_flush()
    // Reading an ordinary scalar cannot relocate a map slot. Recompute
    // the place after the RHS in every other case.
    local := cg_symbol(v)
    scalar := tc_expr_kind(v) == ExprKind.Ident && local != 0 && cg_symbol_kind(local) == TcSymbolKind.Variable &&
    tc_numeric(cg_type(v)) && !cg_reference(local) && kc_tc_symbol(local, 3) == 0 &&
    kc_tc_symbol(local, 30) == 0 && kc_tc_symbol(local, 13) == 0
    fixed := (literal || scalar) && tc_expr_kind(target) == ExprKind.Index &&
    tc_kind(cg_type(cg_left(target))) == TcTypeKind.Map && !tc_unaligned(target)
    if fixed {
        slot := cg_fresh("slot")
        cg_line("{cp_type(t)} *{slot} = &({place});")
        place = "(*{slot})"
    }
    symbol := cg_symbol(target)
    simple := cg_readable() && t == builtins.int_id && tc_expr_kind(target) == ExprKind.Ident &&
    symbol != 0 && !cg_reference(symbol) && kc_tc_symbol(symbol, 3) == 0 && kc_tc_symbol(symbol, 24) == 0 && (literal || scalar)
    old := simple ? place.clone() : cg_fresh("old")
    rhs: string
    if !simple {
        rhs = cg_fresh("rhs")
        kc_cp_mark(cg.output, position)
        cg_line("{cp_type(t)} {old} = {place};")
    }
    special := tc_algebra(t) || tc_kind(t) == TcTypeKind.Set || kc_tc_type(t, 5) != 0
    rhs_type := special || op == LexKind.ShlAssign || op == LexKind.ShrAssign ? cg_type(v) : t
    value := cg_value(v, rhs_type)
    cg_flush()
    if simple {
        value = cg_int_argument(v, &value)
    } else {
        cg_mark(v)
        cg_line("{cp_type(rhs_type)} {rhs} = {value};")
        value = rhs
    }
    kc_cp_mark(cg.output, position)
    if !fixed {
        place = cg_place(target)
    }
    cg_flush()
    bin := ce_assignment_operator(op)
    if special {
        a := cg_local(target, t, &old)
        b := cg_local(v, rhs_type, &value)
        binary := ast_expression(ExprKind.Binary, position, t)
        cg_line("{place} = {cg_arithmetic(binary, bin, a, b)};")
        return
    }
    result := cg_int_operation(bin, t, &old, &value, position)
    if result.len > 0 {
        cg_line("{place} = {result};")
    } else {
        cg_line("{place} = ({old} {cg_operator(bin)} {value});")
    }
}

fun cg_unpack(targets: &list[int], v: int) {
    vt := cg_type(v)
    value := cg_value(v, vt)
    cg_flush()
    name := cg_fresh("u")
    cg_line("{cp_type(vt)} {name} = {value};")
    for i in 0..targets.len {
        dest := targets[i]
        t := tc_kind(vt) == TcTypeKind.Tuple ? cg_field_type(vt, i) : i == 0 ? cg_elem(vt) : builtins.bool_id
        part := "{name}.{cg_part(vt, i)}"
        if da_discard(dest) {
            if kc_tc_type(t, 12) != 0 {
                cg_line("{cp_drop(t)}(&{part});")
            }
        } else if kc_arena_string_memory(dest) != 0 && t == builtins.string_id {
            cg_store(dest, "k_String_view({part})")
            cg_line("k_String_drop(&{part});")
        } else {
            cg_store(dest, &part)
        }
    }
}

fun cg_arena_target(dest: int) -> int {
    parent := cg_left(dest)
    address := cg_address(parent)
    cg_flush()
    name := cg_fresh("as")
    t := cg_type(parent)
    cg_line("{cp_type(t)} *{name} = {address};")
    target := cg_clone_expr(dest)
    kc_tc_expr_set(target, 3, cg_local(dest, t, &name, true))
    return target
}

fun cg_assigned_value(dest, v: int) -> string {
    t := cg_type(dest)
    if tc_expr_kind(dest) == ExprKind.Ident && cg_symbol(dest) != 0 && t == builtins.text_view {
        memory := kc_da_read(2, cg_symbol(dest), 0)
        if memory != 0 {
            return cg_arena_value(v, memory)
        }
    }
    return cg_value(v, t)
}

fun cg_multi_assign(s: int, targets: *list[int]) {
    values: list[string]
    for i in 0..targets.len {
        dest := targets[i]
        v := cg_rhs(s, i)
        x: string
        if da_discard(dest) {
            x = cg_expr(v)
        } else if kc_arena_string_memory(dest) != 0 {
            dest = cg_arena_target(dest)
            targets[i] = dest
            x = cg_arena_string(v, kc_arena_string_memory(dest))
        } else {
            x = cg_assigned_value(dest, v)
        }
        cg_flush()
        if cg_type(dest) == builtins.void_id {
            cg_line("(void)({x});")
            values.push("")
        } else {
            held := cg_fresh("assign")
            cg_line("{cp_type(cg_type(dest))} {held} = {x};")
            values.push(da_discard(dest) ? held : cg_hoisted(&held, cg_type(dest)))
        }
    }
    for i in 0..targets.len {
        dest := targets[i]
        if da_discard(dest) {
            if values[i].len > 0 {
                cg_line("(void){values[i]};")
            }
        } else if kc_arena_string_memory(dest) != 0 {
            place := cg_place(dest)
            cg_flush()
            cg_line("{place} = {values[i]};")
        } else {
            cg_store(dest, values[i])
        }
    }
}

fun cg_single_assign(dest, v: int) {
    if da_discard(dest) {
        value := cg_expr(v)
        cg_flush()
        cg_line("(void)({value});")
        return
    }
    if kc_arena_string_memory(dest) != 0 {
        target := cg_arena_target(dest)
        value := cg_arena_string(v, kc_arena_string_memory(target))
        cg_flush()
        parent := cg_left(target)
        name := cp_name(CpName.Symbol, cg_symbol(parent))
        cg_line("{name}->{cg_field_name(cg_type(parent), kc_tc_expr(dest, 26))} = {value};")
        return
    }
    value := cg_assigned_value(dest, v)
    cg_flush()
    symbol := cg_symbol(dest)
    t := cg_type(dest)
    if cg_readable() && tc_expr_kind(dest) == ExprKind.Ident && symbol != 0 && !cg_reference(symbol) &&
    kc_tc_symbol(symbol, 24) == 0 && kb_numeric_bool(t) {
        cg_store(dest, &value)
        return
    }
    saved := cg_fresh("assigned")
    cg_mark(v)
    cg_line("{cp_type(t)} {saved} = {value};")
    cg_mark(dest)
    cg_store(dest, &saved)
}

fun cg_assign(statement: int) {
    count := kc_sc_statement(statement, 36)
    values := kc_sc_statement(statement, 37)
    op := LexKind(kc_sc_statement(statement, 30))
    if count == 1 && values == 1 && kc_da_read(1, cg_lhs(statement, 0), 1) != 0 {
        cg_store_packet(cg_lhs(statement, 0), cg_rhs(statement, 0))
        return
    }
    if op != LexKind.Assign {
        cg_update(statement, op)
        return
    }
    if count == 1 {
        cg_single_assign(cg_target(cg_lhs(statement, 0), false), cg_rhs(statement, 0))
        return
    }
    if count > 1 {
        targets: list[int]
        for i in 0..count {
            targets.push(cg_target(cg_lhs(statement, i), false))
        }
        if values == 1 {
            cg_unpack(&targets, cg_rhs(statement, 0))
        } else {
            cg_multi_assign(statement, *targets)
        }
    }
}

