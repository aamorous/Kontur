fun cg_field(e: int) -> string {
    base := cg_left(e)
    t := cg_type(base)
    variant := kc_tc_expr(e, 15)
    if variant >= 0 {
        return "{cp_type(cg_type(e))}_{cp_name(CpName.Variant, t, variant)}"
    }
    field := kc_tc_expr(e, 26)
    if field == -2 {
        return "k_String_view(({cg_expr(base)}).msg)"
    }
    if field == -5 {
        return "({cg_expr(base)}).cap"
    }
    if field == -4 {
        return "((k_int)k_popcount64({cg_expr(base)}))"
    }
    if field == -3 {
        // Read the source vector once even for a repeated axis.
        v := cg_fresh("sw")
        cg_pre("{cp_type(t)} {v};")
        name := tc_text(0, e)
        members: list[string]
        for i in 0..name.len {
            c := name[i]
            index := c == 'x' || c == 'r' ? 0 : c == 'y' || c == 'g' ? 1 : c == 'z' || c == 'b' ? 2 : 3
            members.push("{v}.{cg_field_name(t, index)}")
        }
        return "({v} = {cg_expr(base)}, ({cp_type(cg_type(e))}){{{cg_join(&members)}}})"
    }
    if tc_kind(t) == TcTypeKind.Pointer {
        return cp_field_at(cg_expr(base), true, cg_elem(t), field)
    }
    soa := cg_soa_field(e)
    if soa.len > 0 {
        return soa
    }
    if field < 0 {
        // A cloned string owns fresh storage but has the same byte length.
        // Restrict this projection to a direct read. Calls, temporary owners
        // and indexed expressions keep their original ordering and drops.
        if field == -1 && t == builtins.string_id && tc_expr_kind(base) == ExprKind.Call &&
        tc_call_kind(base) == CallKind.Clone && cg_args(base) == 0 && tc_text(0, e) == "len" {
            receiver := cg_left(cg_left(base))
            if cg_simple_read(receiver) && tc_string(cg_type(receiver)) {
                return "({cg_expr(receiver)}).len"
            }
        }
        if tc_kind(t) == TcTypeKind.Array {
            length := kc_tc_type(t, 8)
            if cg.constant {
                return "((k_int){length})"
            }
            return "((void)({cg_expr(base)}), ((k_int){length}))"
        }
        if cg_readable() && cg_simple_read(base) && !cg_reference(cg_symbol(base)) {
            return "{cg_expr(base)}.len"
        }
        return "({cg_expr(base)}).len"
    }
    if cg_field_recast(t, field) {
        if tc_place(base) {
            return cp_field_at(cg_place(base), false, t, field)
        }
        v := cg_fresh("cv")
        cg_pre("{cp_type(t)} {v};")
        return "({v} = {cg_expr(base)}, {cp_field_at(&v, false, t, field)})"
    }
    return "({cg_expr(base)}).{cg_field_name(t, field)}"
}

fun cg_slice(e, base, bounds: int) -> string {
    steps: list[string]
    t := cg_type(base)
    text := tc_string(t)
    pointer: string
    if text {
        pointer = cg_sequence("k_str", cg_view(base), *steps)
    } else if tc_kind(t) == TcTypeKind.Pointer {
        pointer = cg_sequence(cp_type(t), cg_expr(base), *steps)
    } else {
        pointer = cg_sequence("const {cp_type(t)} *", cg_address_temp(base), *steps)
    }
    begin := cg_left(bounds)
    end := cg_right(bounds)
    lo := begin != 0 ? cg_slice_bound(begin, *steps) : "0"
    hi := end != 0 ? cg_slice_bound(end, *steps) : "0"
    if kc_tc_expr(bounds, 40) != 0 {
        hi = "k_slice_end({hi}, {cg_where(bounds)})"
    }
    open := end != 0 ? "false" : "true"
    if text {
        call := kc_tc_expr(e, 41) != 0 && kc_gg_checked_math() ? "k_str_slice_letters" : "k_str_slice"
        return "{call}({pointer}, {lo}, {hi}, {open}, {cg_where(e)})"
    }
    name := cp_type(ti_type(TcTypeKind.List, cg_elem(t)))
    data: string
    length: string
    switch tc_kind(t) {
    case TcTypeKind.Pointer:
        data = pointer
        length = hi.clone()
    case TcTypeKind.Array:
        data = "({cp_type(cg_elem(t))} *){pointer}->a"
        length = "{kc_tc_type(t, 8)}"
    default:
        data = "{pointer}->data"
        length = "{pointer}->len"
    }
    return "{name}_part({data}, {length}, {lo}, {hi}, {open}, {cg_where(e)})"
}

fun cg_packed(e: int) -> int {
    if tc_expr_kind(e) != ExprKind.Index || tc_expr_kind(cg_left(e)) != ExprKind.Ident {
        return 0
    }
    symbol := cg_symbol(cg_left(e))
    return kc_tc_symbol(symbol, 29) != 0 ? symbol : 0
}

fun cg_bit_index(e, symbol: int) -> string {
    value := cg_expr(cg_right(e))
    cg_flush()
    index := cg_fresh("bit_index")
    if cg_unchecked(e) {
        cg_line("k_int {index} = {value};")
    } else {
        cg_line("k_int {index} = k_check_index({value}, {cp_name(CpName.Symbol, symbol)}.len, {cg_where(e)});")
    }
    return index
}

fun cg_index(e: int) -> string {
    bits := cg_packed(e)
    if bits != 0 {
        i := cg_bit_index(e, bits)
        packed_data := tr_text(kc_tc_symbol(bits, 29))
        return "(({cp_type(cg_type(e))})(({packed_data}[{i} / 64] >> ({i} % 64)) & 1u))"
    }
    if tc_expr_kind(cg_right(e)) == ExprKind.Range {
        return cg_slice(e, cg_left(e), cg_right(e))
    }
    return cg_index_access(e, CgAccess.Read)
}
