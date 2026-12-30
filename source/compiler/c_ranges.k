fun cg_call_iterator(s, it, val, key: int) {
    option := cg_fresh("o")
    count: string
    if key != 0 {
        count = cg_fresh("n")
        cg_line("k_int {count} = 0;")
    }
    state := kc_sc_iteration_info(s, 9)
    if state != 0 {
        cg_line("{cp_type(cg_symbol_type(state))} {cg_name(state)} = {{0}};")
    }
    cg_line("for (;;) {{")
    cg_indent(1)
    // The iteration owns the returned value. Do not also keep a temporary.
    call := kc_tc_expr(it, 48) != 0 ? cg_raw(it) : cg_expr(it)
    cg_flush()
    cg_line("{cp_type(cg_type(it))} {option} = {call};")
    cg_indent(-1)
    cg_line("\tif (!{option}.ok) break;")
    if key != 0 {
        cg_line("\tk_int {cg_name(key)} = {count}++;")
    }
    t := cg_symbol_type(val)
    if !cg_ignored(val) {
        cg_line("\t{cp_type(t)} {cg_name(val)} = {option}.value;")
    } else if kc_tc_type(t, 12) != 0 {
        cg_line("\t{cp_drop(t)}(&{option}.value);")
    }
}

fun cg_string_iterator(it, val, key: int) {
    name := cg_fresh("s")
    at := cg_fresh("at")
    value: string
    if cg_type(it) == builtins.string_id {
        value = "k_String_view(*{cg_address_temp(it)})"
    } else {
        value = cg_view(it)
    }
    cg_flush()
    cg_line("k_str {name} = {value};")
    cg_line("for (k_int {at} = 0; {at} < {name}.len;) {{")
    if key != 0 {
        cg_line("\tk_int {cg_name(key)} = {at};")
    }
    if cg_ignored(val) {
        cg_line("\t(void)k_str_next_rune({name}, &{at});")
    } else {
        cg_line("\tk_rune {cg_name(val)} = k_str_next_rune({name}, &{at});")
    }
}

fun cg_iteration_key(t, key: int, base, i: &string) {
    if key == 0 {
        return
    }
    kt := cp_type(cg_symbol_type(key))
    name := cg_name(key)
    switch tc_kind(t) {
    case TcTypeKind.Map:
        value := "{base}->e[{i}].key"
        if kc_tc_type(t, 2) == builtins.string_id {
            value = "k_String_view({value})"
        }
        cg_line("\t{kt} {name} = {value};")
    case TcTypeKind.Pool:
        cg_line("\tk_Handle {name} = {{(u32){i}, {base}->e[{i}].gen}};")
    default:
        cg_line("\t{kt} {name} = ({kt}){i};")
    }
}

fun cg_iteration_element(it, t: int, base, i: &string) -> string {
    storage := tc_expr_kind(it) == ExprKind.Ident ? cg_storage(cg_symbol(it)) : 0
    if cg_storage_field(storage, CgStorage.Data) != 0 {
        data := cg_storage_text(storage, CgStorage.Data)
        elem := cp_type(cg_elem(t))
        if cg_storage_field(storage, CgStorage.Bits) != 0 {
            return "(({elem})(({data}[{i} / 64] >> ({i} % 64)) & 1u))"
        }
        return "(({elem}){data}[{i}])"
    }
    switch tc_kind(t) {
    case TcTypeKind.List:
        return "{base}->data[{i}]"
    case TcTypeKind.Map, TcTypeKind.Pool:
        return "{base}->e[{i}].value"
    default:
        return "{base}->a[{i}]"
    }
}

// A set, SoA or AoSoA consumes the entire body here. Other containers
// leave the header open for the shared iteration cleanup below.
fun cg_container(s, it, t, val, key: int, counter: &string) -> bool {
    base := cg_fresh("l")
    consumes := kc_sc_iteration_info(s, 11) != 0
    address: string
    if consumes {
        // Register the entire list before entering the loop. Moved elements
        // leave empty slots, so early exits also drop the unvisited suffix.
        owner := cg_fresh("owned")
        value := cg_expr(it)
        cg_flush()
        cg_line("{cp_type(t)} {owner} = {value};")
        cg_cleanup("{cp_drop(t)}(&{owner});")
        address = "&{owner}"
    } else {
        address = cg_address_temp(it)
    }
    cg_flush()
    cg_line("{cp_type(t)} *{base} = {address};")
    i := cg_fresh("i")
    kind := tc_kind(t)
    if kind == TcTypeKind.Set {
        elem := cg_elem(t)
        cg_line("for (int {i} = 0; {i} < {kc_tc_type(elem, 11)}; {i}++) {{")
        cg_line("\tif (!((*{base} >> {i}) & 1)) continue;")
        if !cg_ignored(val) {
            cg_line("\t{cp_type(elem)} {cg_name(val)} = ({cp_type(elem)}){i};")
        }
        cg_indent(1)
        cg_column_body(s, counter)
        return true
    }
    if kind == TcTypeKind.List && kc_ce_type(t, 1) != 0 {
        cg_aosoa_blocks(s, &base, &i, counter, "0", "{base}->len")
        return true
    }
    if kind == TcTypeKind.List && kc_tc_type(t, 18) != 0 {
        if !kc_task_give_on() && cg_soa_independent(cg_inner(s), val) {
            cg_line("#if defined(__GNUC__) && __GNUC__ >= 5 && !defined(__clang__) && !defined(__TINYC__) && !defined(__XCC)")
            cg_line("#pragma GCC ivdep")
            cg_line("#endif")
        }
        cg_line("for (k_int {i} = 0; {i} < {base}->len; {i}++) {{")
        if key != 0 {
            cg_line("\tk_int {cg_name(key)} = {i};")
        }
        cg_bind_columns(val, t, &base, &i)
        cg_indent(1)
        cg_column_body(s, counter)
        return true
    }
    if kind == TcTypeKind.Pool {
        dense := cg_fresh("dense")
        cg_line("const bool {dense} = {base}->len == {base}->used;")
        cg_line("for (k_int {i} = 0; {i} < {base}->used; {i}++) {{")
        cg_line("\tif (!{dense} && !({base}->e[{i}].gen & 1)) continue;")
    } else if kind == TcTypeKind.List || kind == TcTypeKind.Map {
        cg_line("for (k_int {i} = 0; {i} < {base}->len; {i}++) {{")
    } else {
        cg_line("for (k_int {i} = 0; {i} < {kc_tc_type(t, 8)}; {i}++) {{")
    }
    cg_iteration_key(t, key, &base, &i)
    if !cg_ignored(val) {
        elem := cg_iteration_element(it, t, &base, &i)
        if consumes && kc_tc_type(cg_elem(t), 12) != 0 {
            cg_line("\t{cp_type(cg_elem(t))} {cg_name(val)} = {cg_move(cg_elem(t))}(&{elem});")
        } else if cg_reference(val) {
            cg_line("\t{cp_type(cg_elem(t))} *{cg_name(val)} = &{elem};")
        } else {
            cg_line("\t{cp_type(cg_elem(t))} {cg_name(val)} = {elem};")
        }
    }
    return false
}

@safe extern fun kc_cg_invariant(s, procedure: int, frame: bool) -> int

fun cg_invariant(s: int) -> int = kc_cg_invariant(s, cg.procedure, cg.frame)

fun cg_nonnegative(e: int) -> bool = tc_expr_kind(e) == ExprKind.Integer && kc_tc_expr(e, 17) >= 0

// Capture the lower bound before evaluating a potentially mutating upper
// bound. The returned limit is empty if a specialized loop emitted the body.
fun cg_numeric_range(s, it, t, val, invariant: int) -> string {
    left := cg_left(it)
    right := cg_right(it)
    lower := cg_expr(left)
    cg_flush()
    simple := cg_readable() && t == builtins.int_id
    literal := simple && cg_nonnegative(left) && cg_nonnegative(right) && kc_tc_expr(right, 17) <= 2147483647
    inline_start := simple && cg_nonnegative(left) && kc_tc_expr(left, 17) <= 2147483647
    a := inline_start ? cg_int_argument(left, &lower) : cg_fresh("start")
    if !inline_start {
        cg_line("{cp_type(t)} {a} = {lower};")
    }
    upper := cg_expr(right)
    cg_flush()
    b := literal ? cg_int_argument(right, &upper) : cg_fresh("limit")
    if !literal {
        cg_line("{cp_type(t)} {b} = {upper};")
    }
    if cg_fill(s, &a, &b) {
        return ""
    }
    end := cg_fresh("end")
    name := cg_ignored(val) ? cg_fresh("i") : cg_name(val)
    if cg_tiled_range(s, &a, &b, &name) {
        return ""
    }
    if invariant == 0 && (cg_modulo_range(s, &a, &b, &name) || cg_disjoint_range(s, &a, &b, &name) || cg_snapshot_range(s, &a, &b, &name)) {
        return ""
    }
    inclusive := kc_tc_expr(it, 40) != 0
    if invariant != 0 {
        value := cg_expr(invariant)
        cg_flush()
        cached := cg_fresh("invariant")
        cg_line("for ({cp_type(t)} {name} = {a}, {end} = {b}, {cached} = ({name} < {end} ? {value} : 0); {name} < {end}; {name}++) {{")
        kc_tc_expr_set(invariant, 50, tc_native_text(&cached))
    } else if literal || (simple && !inclusive) {
        cg_line("for (k_int {name} = {a}; {name} {cg_range_test(it)} {b}; {name}++) {{")
    } else if inclusive {
        // Do not increment past the largest representable value. This also
        // applies to a labelled continue and to an index stored in a frame.
        more := cg_fresh("more")
        cg_line("bool {more} = true;")
        cg_line("for ({cp_type(t)} {name} = {a}, {end} = {b}; {more} && {name} <= {end}; {more} = {name} != {end}, {name} += {more}) {{")
    } else {
        cg_line("for ({cp_type(t)} {name} = {a}, {end} = {b}; {name} < {end}; {name}++) {{")
    }
    return b
}

fun cg_range(s: int) {
    it := cg_iterator(s)
    parallel := kc_sc_iteration_info(s, 5) != 0
    if kc_lane_statement(s, 4) != 0 && (kc_lane_statement(s, 5) != 1 || cp_flag(CpFlag.SingleMaps)) &&
    (parallel || (!cp_flag(CpFlag.Spawns) && !cg.frame)) {
        cg_lane_map(s)
        return
    }
    if parallel {
        cg_parallel(s)
        return
    }
    if cg_packed_sum(s) {
        return
    }
    counter := cg_give_counter(s)
    val := cg_iterator_value(s)
    key := cg_iterator_key(s)
    invariant := cg_invariant(s)
    previous := kc_tc_expr(invariant, 50)
    limit: string
    t := cg_type(it)
    numeric := tc_expr_kind(it) == ExprKind.Range
    enum_type := kc_sc_iteration_info(s, 8)
    calls := kc_sc_iteration_info(s, 2) != 0
    if numeric {
        limit = cg_numeric_range(s, it, t, val, invariant)
        if limit.len == 0 {
            return
        }
    } else if enum_type != 0 {
        i := cg_fresh("e")
        cg_line("for (int {i} = 0; {i} < {kc_tc_type(enum_type, 11)}; {i}++) {{")
        if !cg_ignored(val) {
            cg_line("\t{cp_type(enum_type)} {cg_name(val)} = kE_{cp_type(enum_type)}_values[{i}];")
        }
    } else if kc_sc_iteration_info(s, 11) != 0 || !cg_string_parts(s, it, val) {
        if calls {
            cg_call_iterator(s, it, val, key)
        } else if kc_sc_iteration_info(s, 3) != 0 {
            cg_string_iterator(it, val, key)
        } else if cg_container(s, it, t, val, key, &counter) {
            return
        }
    }
    cg_indent(1)
    scope := cg_scope(true)
    drops := (calls || kc_sc_iteration_info(s, 11) != 0) && !cg_ignored(val) && kc_tc_type(cg_symbol_type(val), 12) != 0
    if drops {
        cg_own(scope, val)
    }
    cg_give_point(s, &counter)
    cg_loop_start(s)
    hint := limit.len != 0 ? cg_arena_push(s) : 0
    saved_push := cg.arena_push
    saved_limit := cg.arena_limit
    if hint != 0 {
        cg.arena_push = hint
        cg.arena_limit = tc_native_text(&limit)
    }
    body := cg_inner(s)
    if cg_readable() && numeric && kc_sc_statement(s, 17) == 0 && kc_sc_statement(s, 44) == 0 {
        cg_statements(body)
    } else {
        cg_block(body)
    }
    if hint != 0 {
        cg.arena_push = saved_push
        cg.arena_limit = saved_limit
    }
    if drops && !kc_codegen_block_exits(body) {
        cg_line("{cp_drop(cg_symbol_type(val))}(&{cg_name(val)});")
    }
    cg_loop_end(s)
    cg_pop()
    cg_close()
    if invariant != 0 {
        kc_tc_expr_set(invariant, 50, previous)
    }
}
