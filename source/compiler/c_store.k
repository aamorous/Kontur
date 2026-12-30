fun cg_open() {
    cg_line("{{")
    cg_indent(1)
}

fun cg_close() {
    cg_indent(-1)
    cg_line("}}")
}

fun cg_store(place: int, value: &string) {
    bits := cg_packed(place)
    if bits != 0 {
        i := cg_bit_index(place, bits)
        mask := cg_fresh("bit_mask")
        word := cg_fresh("word")
        data := tr_text(kc_tc_symbol(bits, 29))
        cg_line("u64 {mask} = (u64)1 << ({i} % 64);")
        cg_line("u64 *{word} = &{data}[{i} / 64];")
        cg_line("*{word} = (*{word} & ~{mask}) | ((u64){value} << ({i} % 64));")
        return
    }
    t := cg_type(place)
    base := cg_left(place)
    parent := cg_type(base)
    field := vc_arena_field(place)
    if field >= 0 && t == builtins.text_view {
        name := cg_fresh("sv")
        obj := cg_fresh("so")
        cg_line("k_str {name} = {value};")
        address := cg_address(base)
        cg_flush()
        cg_line("{cp_type(parent)} *{obj} = {address};")
        memory := cg_field_name(parent, kc_tc_field(parent, field, 2) - 1)
        cg_line("{obj}->{cg_field_name(parent, field)} = k_arena_str(k_arena_get(&{obj}->{memory}), {name});")
        return
    }
    symbol := cg_symbol(place)
    kind := tc_expr_kind(place)
    if kind == ExprKind.Ident && kc_tc_symbol(symbol, 24) != 0 {
        columns := cp_type(kc_tc_symbol(symbol, 25))
        cg_line("{columns}_put_({tr_text(kc_tc_symbol(symbol, 24))}, {tr_text(kc_tc_symbol(symbol, 26))}, {value});")
        return
    }
    if kind == ExprKind.Index && kc_tc_type(parent, 18) != 0 {
        address := cg_address_temp(base)
        index := cg_expr(cg_right(place))
        cg_flush()
        cg_line("{cp_type(parent)}_put({address}, {index}, {value}, {cg_where(place)});")
        return
    }
    if kind == ExprKind.Index && tc_kind(parent) == TcTypeKind.Map {
        name := cg_fresh("mv")
        cg_open()
        cg_line("{cp_type(t)} {name} = {value};")
        address := cg_list_address(base)
        key := cg_value(cg_right(place), kc_typecheck_map_key_argument(parent))
        cg_flush()
        cg_line("{cp_type(parent)}_put({address}, {key}, {name});")
        cg_close()
        return
    }
    if kc_tc_type(t, 12) == 0 {
        target := cg_place(place)
        cg_flush()
        cg_line("{target} = {value};")
        return
    }
    name := cg_fresh("n")
    cg_open()
    cg_line("{cp_type(t)} {name} = {value};")
    is_map := tc_kind(t) == TcTypeKind.Map
    address := is_map ? cg_list_address(place) : cg_address(place)
    cg_flush()
    ptr_name := cg_fresh("p")
    if tc_unaligned(place) {
        old := cg_fresh("old")
        cg_line("void *{ptr_name} = {address};")
        cg_line("{cp_type(t)} {old}; memcpy(&{old}, {ptr_name}, sizeof {old});")
        if is_map {
            cg_line("{cp_type(t)}_install(&{old}, {name});")
            cg_line("memcpy({ptr_name}, &{old}, sizeof {old});")
        } else {
            cg_line("{cp_drop(t)}(&{old});")
            cg_line("memcpy({ptr_name}, &{name}, sizeof {name});")
        }
    } else {
        cg_line("{cp_type(t)} *{ptr_name} = {address};")
        if is_map {
            cg_line("{cp_type(t)}_install({ptr_name}, {name});")
        } else {
            cg_line("{cp_drop(t)}({ptr_name});")
            cg_line("*{ptr_name} = {name};")
        }
    }
    cg_close()
}

// A reference, map slot, packed field or borrowed alias breaks the proof
// that two distinct local owners also have disjoint storage.
fun cg_local_owner(expression: int) -> int {
    e := expression
    for e != 0 {
        base := cg_left(e)
        parent := cg_type(base)
        if parent == 0 {
            break
        }
        if tc_expr_kind(e) == ExprKind.Field && tc_kind(parent) == TcTypeKind.Struct && kc_tc_type(parent, 20) == 0 {
            e = base
            continue
        }
        if tc_expr_kind(e) == ExprKind.Index && (tc_kind(parent) == TcTypeKind.List || tc_kind(parent) == TcTypeKind.Array) && kc_tc_type(parent, 18) == 0 {
            e = base
            continue
        }
        break
    }
    if e == 0 || tc_expr_kind(e) != ExprKind.Ident {
        return 0
    }
    s := cg_symbol(e)
    t := kc_tc_symbol(s, 1)
    if s == 0 || cg_symbol_kind(s) != TcSymbolKind.Variable || kc_tc_symbol(s, 4) == 0 || kc_tc_type(t, 12) == 0 ||
    cg_reference(s) || kc_tc_symbol(s, 3) != 0 || kc_tc_symbol(s, 30) != 0 || kc_tc_symbol(s, 31) != 0 ||
    kc_tc_symbol(s, 32) != 0 || kc_contains_view(t) {
        return 0
    }
    return s
}

fun cg_disjoint_key(place: int, literal_rhs: bool) -> bool {
    base := cg_left(place)
    key := cg_right(place)
    kind := tc_kind(cg_type(place))
    if !literal_rhs || tc_expr_kind(base) != ExprKind.Ident || (kind != TcTypeKind.Int && kind != TcTypeKind.Float) || kc_expression_has_effect(key) {
        return false
    }
    owner := cg_local_owner(base)
    if owner == 0 {
        return false
    }
    if tc_expr_kind(key) == ExprKind.Ident && cg_type(key) == builtins.text_view {
        return true
    }
    other := cg_local_owner(key)
    return other != 0 && owner != other
}

// Snapshot each key before the RHS can move or resize its container.
// Re-resolve the actual destination only when writing the final value.
fun cg_target(place: int, literal_rhs: bool) -> int {
    kind := tc_expr_kind(place)
    if kind != ExprKind.Index && kind != ExprKind.Field && kind != ExprKind.Unbox {
        return place
    }
    target := cg_clone_expr(place)
    base := cg_left(place)
    kc_tc_expr_set(target, 3, cg_target(base, false))
    if kind != ExprKind.Index {
        return target
    }
    key := cg_right(place)
    kt := cg_type(key)
    is_map := tc_kind(cg_type(base)) == TcTypeKind.Map
    value: string
    if is_map && tc_string(kt) {
        s := cg_symbol(key)
        named := tc_expr_kind(key) == ExprKind.Ident && s != 0
        literal := tc_expr_kind(key) == ExprKind.String || (named && (kc_tc_symbol(s, 23) != 0 || cg_symbol_kind(s) == TcSymbolKind.Constant))
        value = cg_view(key)
        cg_flush()
        stable := literal_rhs && tc_expr_kind(base) == ExprKind.Ident && named && kc_tc_symbol(s, 4) != 0 && kt == builtins.string_id
        if !literal && !stable && !cg_disjoint_key(place, literal_rhs) {
            owned := cg_fresh("key")
            cg_line("k_String {owned} = k_String_from({value});")
            cg_own_value(&owned, builtins.string_id)
            value = "k_String_view({owned})"
            cg_log(key, (kc_english() ? "the map key is preserved until the multiple assignment completes because another write may replace its string" : "ключ map сохраняется до конца множественного присваивания: другая запись может заменить его строку"))
        }
        kt = builtins.text_view
    } else if is_map && kc_tc_type(kt, 12) != 0 {
        raw := cg_expr(key)
        owned := cg_fresh("key")
        cg_flush()
        cg_line("{cp_type(kt)} {owned} = {cp_clone(kt, &raw)};")
        cg_own_value(&owned, kt)
        value = owned
        cg_log(key, (kc_english() ? "the composite map key is preserved before evaluating the right-hand sides" : "составной ключ map сохраняется до вычисления правых частей присваивания"))
    } else {
        value = cg_expr(key)
    }
    cg_flush()
    name := cg_fresh("index")
    cg_line("{cp_type(kt)} {name} = {value};")
    kc_tc_expr_set(target, 4, cg_local(key, kt, &name))
    return target
}
