@safe extern fun kc_cg_symbol_flags(symbol: int) -> int

@safe extern fun kc_cg_owner_definitions(s: int, symbol: int) -> int

fun cg_symbol_flags(symbol: int) -> int = kc_cg_symbol_flags(symbol)

fun cg_owner_definitions(s: int, symbol: int) -> int = kc_cg_owner_definitions(s, symbol)

// The general path can cache stable headers. The vector path also needs
// a single proven lane for all reads and writes.
struct CgRangeAccess {
    lists, checked, writes: list[int]
}

fun cg_plain_local(symbol: int) -> bool = symbol != 0 &&
kc_proof_plain_local(kc_tc_symbol(symbol, 0), cg_symbol_flags(symbol))

fun cg_plain_scalar(t: int) -> bool = t != 0 && kc_proof_plain_scalar(kc_tc_type(t, 0), t == builtins.bool_id)

fun cg_range_scalar(e, lane: int, access: *CgRangeAccess) -> bool {
    if e == 0 || !cg_plain_scalar(cg_type(e)) {
        return false
    }
    switch tc_expr_kind(e) {
    case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean:
        return true
    case ExprKind.Ident:
        symbol := cg_symbol(e)
        return symbol != 0 && !cg_reference(symbol) && kc_tc_symbol(symbol, 3) == 0 &&
        (kb_list_symbol(symbol) || cg_symbol_kind(symbol) == TcSymbolKind.Constant)
    case ExprKind.Index:
        list := cg_left(e)
        t := cg_type(list)
        if tc_expr_kind(list) != ExprKind.Ident || !kb_list_symbol(cg_symbol(list)) ||
        tc_kind(t) != TcTypeKind.List || kc_tc_type(t, 18) != 0 {
            return false
        }
        index := cg_right(e)
        if lane != 0 {
            if !cg_unchecked(e) || tc_expr_kind(index) != ExprKind.Ident || cg_symbol(index) != lane {
                return false
            }
        } else if !cg_range_scalar(index, 0, *access) {
            return false
        }
        if !cg_unchecked(e) && tc_expr_kind(index) == ExprKind.Ident {
            access.checked.push(e)
        }
        for prior in &access.lists {
            if cg_symbol(prior) == cg_symbol(list) {
                return true
            }
        }
        access.lists.push(list)
        return access.lists.len <= 5
    case ExprKind.Binary:
        op := cg_op(e)
        return (lane == 0 || op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Star) &&
        cg_range_scalar(cg_left(e), lane, *access) && cg_range_scalar(cg_right(e), lane, *access)
    default:
        return false
    }
}

fun cg_single_update(s: int) -> bool = kb_kind(s) == StmtKind.Assign && kb_s(s, 4) == 1 && kb_s(s, 2) == 1

fun cg_keeps_headers(s: int, access: *CgRangeAccess) -> bool {
    if kb_s(s, 17) != 0 || kb_s(s, 18) != 0 || kb_s(s, 5) != 0 {
        return false
    }
    switch kb_kind(s) {
    case StmtKind.Block:
        for i in 0..cg_count(s) {
            if !cg_keeps_headers(cg_child(s, i), *access) {
                return false
            }
        }
        return true
    case StmtKind.If:
        other := kc_sc_statement(s, 4)
        return kb_s(s, 23) == 0 && cg_range_scalar(cg_transfer(s), 0, *access) &&
        cg_keeps_headers(kc_sc_statement(s, 3), *access) && (other == 0 || cg_keeps_headers(other, *access))
    case StmtKind.Assign:
        if !cg_single_update(s) || !cg_range_scalar(cg_lhs(s, 0), 0, *access) || !cg_range_scalar(cg_rhs(s, 0), 0, *access) {
            return false
        }
        if tc_expr_kind(cg_lhs(s, 0)) == ExprKind.Ident {
            access.writes.push(s)
        }
        return true
    case StmtKind.Variable:
        if kb_s(s, 3) != 1 {
            return false
        }
        symbol := cg_declaration(s, 0)
        return cg_plain_local(symbol) && cg_plain_scalar(cg_symbol_type(symbol)) &&
        (kb_s(s, 2) == 0 || kb_s(s, 2) == 1 && cg_range_scalar(cg_rhs(s, 0), 0, *access))
    default:
        return false
    }
}

// An outer cursor starting at the lower bound and advancing at most once
// by one can reach the upper bound but cannot pass it.
fun cg_unit_cursor(access: &CgRangeAccess, s: int) -> int {
    if kb_length_symbol(cg_right(cg_iterator(s))) == cg_symbol(access.lists[0]) {
        return 0
    }
    for e in &access.checked {
        candidate := cg_symbol(cg_right(e))
        if !cg_plain_local(candidate) || cg_symbol_type(candidate) != builtins.int_id ||
        kc_sf_symbol(candidate, 0) >= kc_sf_symbol(cg_iterator_value(s), 0) {
            continue
        }
        advances := false
        for write in &access.writes {
            if cg_symbol(cg_lhs(write, 0)) != candidate {
                continue
            }
            if advances || LexKind(kb_s(write, 16)) != LexKind.PlusAssign || (kb_constant(cg_rhs(write, 0)) or 0) != 1 {
                advances = false
                break
            }
            advances = true
        }
        if advances {
            return candidate
        }
    }
    return 0
}
