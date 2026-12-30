fun cg_field_type(t, i: int) -> int = kc_tc_field(t, i, 0)

fun cg_field_name(t, i: int) -> string = cp_name(CpName.Field, t, i)

fun cg_field_recast(t, i: int) -> bool {
    if kc_tc_type(t, 30) == 0 || i < 0 || i >= kc_tc_type(t, 23) {
        return false
    }
    kind := tc_kind(cg_field_type(t, i))
    return kind == TcTypeKind.Array || kind == TcTypeKind.Procedure
}

fun cg_unchecked(e: int) -> bool = kc_bnd_expression(e, 0) != 0

fun cg_reference(symbol: int) -> bool = symbol != 0 && kc_task_symbol(symbol, 1) != 0

fun cg_soa_element(symbol: int) -> string {
    t := kc_tc_symbol(symbol, 25)
    return "{cp_type(t)}_load_({tr_text(kc_tc_symbol(symbol, 24))}, {tr_text(kc_tc_symbol(symbol, 26))})"
}

fun cg_soa_field(e: int) -> string {
    field := kc_tc_expr(e, 26)
    if tc_expr_kind(e) != ExprKind.Field || field < 0 || kc_tc_expr(e, 15) >= 0 {
        return ""
    }
    row := cg_left(e)
    st := cg_type(row)
    symbol := cg_symbol(row)
    if tc_expr_kind(row) == ExprKind.Ident && kc_tc_symbol(symbol, 24) != 0 {
        member := cg_field_name(st, field)
        if kc_tc_symbol(symbol, 27) != 0 {
            return "{tr_text(kc_tc_symbol(symbol, 27))}->{member}[{tr_text(kc_tc_symbol(symbol, 28))}]"
        }
        data := tr_text(kc_tc_symbol(symbol, 24))
        i := tr_text(kc_tc_symbol(symbol, 26))
        block := kc_gu_type(kc_tc_symbol(symbol, 25), 2, 0)
        if block != 0 {
            return "{data}->blocks[(u64){i} / {block}].{member}[(u64){i} % {block}]"
        }
        return "{data}->{member}[{i}]"
    }
    if tc_expr_kind(row) != ExprKind.Index {
        return ""
    }
    t := cg_type(cg_left(row))
    if tc_kind(t) != TcTypeKind.List || kc_tc_type(t, 18) == 0 {
        return ""
    }
    base := cg_index_base(cg_left(row), cg_right(row))
    data := cg_address_temp(base)
    i := cg_expr(cg_right(row))
    member := cg_field_name(st, field)
    if cg_unchecked(row) {
        if kc_gu_type(t, 2, 0) != 0 {
            return "(*{cp_type(t)}_f_{member}_({data}, {i}))"
        }
        return "({data})->{member}[{i}]"
    }
    return "(*{cp_type(t)}_f_{member}({data}, {i}, {cg_where(row)}))"
}

fun cg_unbox(e: int) -> string {
    base := cg_left(e)
    value := tc_place(base) ? cg_place(base) : cg_expr(base)
    t := cg_type(base)
    if tc_kind(t) == TcTypeKind.View {
        return "(*({value}).p)"
    }
    return "(*{cp_type(t)}_at({value}, {cg_where(e)}))"
}

fun cg_map_address(e: int) -> string {
    t := cg_type(cg_left(e))
    key_type := kc_typecheck_map_key_argument(t)
    m := cg_fresh("map")
    k := cg_fresh("key")
    cg_pre("{cp_type(t)} *{m};")
    cg_pre("{cp_type(key_type)} {k};")
    base := cg_index_base(cg_left(e), cg_right(e))
    insert := kc_tc_expr(e, 56) != 0
    receiver := insert ? cg_list_address(base) : cg_address(base)
    key := cg_value(cg_right(e), key_type)
    access := insert ? "{cp_type(t)}_at_or_zero({m}, {k})" : "{cp_type(t)}_at({m}, {k}, {cg_where(e)})"
    return "({m} = {receiver}, {k} = {key}, {access})"
}

// The same index path serves rvalues, mutable places, and their addresses.
// A checked place carries the bounds check exactly once.
enum CgAccess {
    Read
    Place
    Address
}

fun cg_index_access(e: int, access: CgAccess) -> string {
    subscript := cg_right(e)
    base := cg_index_base(cg_left(e), subscript)
    t := cg_type(base)
    kind := tc_kind(t)
    address := access == CgAccess.Address
    read := access == CgAccess.Read
    if !read && kc_tc_type(t, 18) != 0 {
        kc_cli_fatal(tc_native_text(address ? (kc_english() ? "internal error: address of a soa list element" : "внутренняя ошибка: адрес элемента soa list") : (kc_english() ? "internal error: soa list element used as a location" : "внутренняя ошибка: элемент soa list как место")))
    }
    if kind == TcTypeKind.Map && !read {
        target := cg_clone_expr(e)
        kc_tc_expr_set(target, 3, base)
        pointer := cg_map_address(target)
        if address {
            return pointer
        }
        return "(*{pointer})"
    }
    if kind == TcTypeKind.List || kind == TcTypeKind.Pool || kind == TcTypeKind.Map {
        data := read ? cg_address_temp(base) : cg_address(base)
        index := kind == TcTypeKind.Map ? cg_value(subscript, kc_typecheck_map_key_argument(t)) : cg_expr(subscript)
        if kind == TcTypeKind.List && kc_tc_type(t, 18) != 0 {
            if cg_unchecked(e) {
                return "{cp_type(t)}_load_({data}, {index})"
            }
            return "{cp_type(t)}_load({data}, {index}, {cg_where(e)})"
        }
        if kind == TcTypeKind.List && cg_unchecked(e) {
            prefix := address ? "&" : ""
            return "{prefix}({data})->data[{index}]"
        }
        pointer := "{cp_type(t)}_at({data}, {index}, {cg_where(e)})"
        if address {
            return pointer
        }
        return "(*{pointer})"
    }
    if address {
        target := cg_clone_expr(e)
        kc_tc_expr_set(target, 3, base)
        return "&{cg_place(target)}"
    }
    if kc_tc_type(t, 3) != 0 || kc_tc_type(t, 4) != 0 {
        if tc_place(base) {
            data := cg_place(base)
            index := cg_expr(subscript)
            return "(*{cp_type(t)}_at(&{data}, {index}, {cg_where(e)}))"
        }
        data := cg_expr(base)
        index := cg_expr(subscript)
        return "{cp_type(t)}_get({data}, {index}, {cg_where(e)})"
    }
    if kind == TcTypeKind.Pointer {
        data := cg_expr(base)
        index := cg_expr(subscript)
        return "({data})[{index}]"
    }
    if kind == TcTypeKind.Array {
        data := read ? cg_expr(base) : cg_place(base)
        index := cg_expr(subscript)
        if cg_unchecked(e) {
            return "({data}).a[{index}]"
        }
        return "({data}).a[k_check_index({index}, {kc_tc_type(t, 8)}, {cg_where(e)})]"
    }
    if tc_string(t) {
        data := cg_view(base)
        index := cg_expr(subscript)
        return "k_str_at({data}, {index}, {cg_where(e)})"
    }
    return "0"
}

fun cg_ident_place(e: int, address: bool) -> string {
    symbol := cg_symbol(e)
    if kc_tc_symbol(symbol, 24) != 0 {
        reason := address ? (kc_english() ? "address of a soa list element" : "адрес элемента soa list") : (kc_english() ? "soa list element used as a location" : "элемент soa list как место")
        kc_cli_fatal(tc_native_text((kc_english() ? "internal error: {reason} ({tc_text(4, symbol)})" : "внутренняя ошибка: {reason} ({tc_text(4, symbol)})")))
    }
    name := symbol != 0 ? cp_name(CpName.Symbol, symbol) : "0"
    if cg_reference(symbol) {
        if !address {
            return "(*{name})"
        }
    } else if address {
        return "&{name}"
    }
    return name
}

fun cg_place(e: int) -> string {
    switch tc_expr_kind(e) {
    case ExprKind.Ident:
        return cg_ident_place(e, false)
    case ExprKind.Unbox:
        return cg_unbox(e)
    case ExprKind.Field:
        soa := cg_soa_field(e)
        if soa.len != 0 {
            return soa
        }
        base := cg_left(e)
        t := cg_type(base)
        field := kc_tc_expr(e, 26)
        if tc_kind(t) == TcTypeKind.Pointer {
            return cp_field_at(cg_expr(base), true, cg_elem(t), field)
        }
        return cp_field_at(cg_place(base), false, t, field)
    case ExprKind.Index:
        return cg_index_access(e, CgAccess.Place)
    default:
        return cg_expr(e)
    }
}

fun cg_list_address(e: int) -> string {
    field := vc_arena_field(e)
    if field < 0 {
        return cg_address(e)
    }
    parent := cg_left(e)
    t := cg_type(parent)
    pointer := cg_fresh("ar")
    cg_pre("{cp_type(t)} *{pointer};")
    member := cg_field_name(t, field)
    arena_name := cg_field_name(t, kc_tc_field(t, field, 2) - 1)
    return "({pointer} = {cg_address(parent)}, {pointer}->{member}.cap ? 0 : ({pointer}->{member}.in = k_arena_get(&{pointer}->{arena_name})), &{pointer}->{member})"
}

fun cg_address(e: int) -> string {
    switch tc_expr_kind(e) {
    case ExprKind.Ident:
        return cg_ident_place(e, true)
    case ExprKind.Index:
        return cg_index_access(e, CgAccess.Address)
    default:
        return "&{cg_place(e)}"
    }
}

fun cg_address_temp(e: int) -> string {
    // SoA rows have no single address. Only their fields do.
    kind := tc_expr_kind(e)
    scattered := (kind == ExprKind.Index && kc_tc_type(cg_type(cg_left(e)), 18) != 0) ||
    (kind == ExprKind.Ident && kc_tc_symbol(cg_symbol(e), 24) != 0)
    if !scattered && tc_place(e) && !tc_unaligned(e) {
        return cg_address(e)
    }
    if kc_tc_expr(e, 48) > 0 {
        return cg_held(e, cg_raw(e), true)
    }
    v := cg_fresh("v")
    cg_pre("{cp_type(cg_type(e))} {v};")
    return "({v} = {cg_expr(e)}, &{v})"
}
