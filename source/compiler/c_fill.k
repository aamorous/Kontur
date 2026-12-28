const CgReserveBytes: int = 64 * 1024 * 1024

fun cg_iterator(s: int) -> int = kc_sc_iteration_info(s, 7)

fun cg_iterator_value(s: int) -> int = kc_bnd_statement(s, 30)

fun cg_iterator_key(s: int) -> int = kc_bnd_statement(s, 31)

fun cg_count(block: int) -> int = kc_sc_statement(block, 18)

fun cg_child(block, index: int) -> int = kc_sc_item(1, block, index)

fun cg_ignored(symbol: int) -> bool = tc_text(4, symbol) == "_"

fun cg_arena_push(s: int) -> int {
    it := cg_iterator(s)
    block := cg_inner(s)
    if kc_bnd_debug() || cg.frame || kc_tc_expr(it, 40) != 0 || cg_type(it) != builtins.int_id ||
    tc_expr_kind(cg_left(it)) != ExprKind.Integer || kc_tc_expr(cg_left(it), 17) != 0 || cg_count(block) != 1 {
        return 0
    }
    push := cg_child(block, 0)
    if cg_statement_kind(push) == StmtKind.If && kc_sc_statement(push, 4) == 0 && kc_sc_statement(push, 5) == 0 &&
    cg_count(kc_sc_statement(push, 3)) == 1 {
        push = cg_child(kc_sc_statement(push, 3), 0)
    }
    dst := kb_push_target(push)
    t := cg_symbol_type(dst)
    if dst == 0 || kc_bnd_symbol(dst, 3) == 0 || kc_tc_symbol(dst, 4) == 0 || cg_reference(dst) ||
    kc_tc_type(t, 18) != 0 || !tc_numeric(cg_elem(t)) || !kb_fill_scalar(cg_arg(cg_transfer(push), 0)) {
        return 0
    }
    return push
}

// Length is measured in values, capacity in 64-bit words. Accumulate a
// word in a register and store it once, with unused high bits zeroed.
fun cg_bit_fill(s, dst, storage: int, limit: &string) {
    name := cg_name(dst)
    data := cg_storage_text(storage, CgStorage.Data)
    words := cg_fresh("word_count")
    base := cg_fresh("base")
    count := cg_fresh("lanes")
    word := cg_fresh("bits")
    lane := cg_fresh("lane")
    at := cg_fresh("word_index")
    cg_line("k_int {words} = {limit} > 0 ? 1 + ({limit} - 1) / 64 : 0;")
    cg_line("if ({words} > {name}.cap && {words} <= {CgReserveBytes} / 8)")
    cg_line("\t{data} = k_list_grow_storage({data}, 0, &{name}.cap, sizeof(u64), {words}, &{name}.in);")
    cg_line("for (k_int {base} = 0; {base} < {limit};) {{")
    cg_indent(1)
    cg_line("k_int {count} = {limit} - {base} < 64 ? {limit} - {base} : 64;")
    block := cg_inner(s)
    value := cg_count(block) == 1 ? cg_arg(cg_transfer(cg_child(block, 0)), 0) : 0
    kind := tc_expr_kind(value)
    if value != 0 && (kind == ExprKind.Boolean || kind == ExprKind.Integer) {
        ones := kind == ExprKind.Boolean ? kc_tc_expr(value, 31) != 0 : kc_tc_expr(value, 17) != 0
        if ones {
            cg_line("u64 {word} = UINT64_MAX >> (64 - {count});")
        } else {
            cg_line("u64 {word} = 0;")
        }
    } else {
        cg_line("u64 {word} = 0;")
        cg_line("for (k_int {lane} = 0; {lane} < {count}; {lane}++) {{")
        cg_indent(1)
        symbol := cg_iterator_value(s)
        if !cg_ignored(symbol) {
            cg_line("k_int {cg_name(symbol)} = {base} + {lane};")
        }
        cg_storage_set(storage, CgStorage.Index, tc_native_text(&lane))
        cg_storage_set(storage, CgStorage.Word, tc_native_text(&word))
        cg_block(block)
        cg_storage_set(storage, CgStorage.Index, 0)
        cg_storage_set(storage, CgStorage.Word, 0)
        cg_close()
    }
    cg_line("k_int {at} = {base} / 64;")
    cg_line("if ({at} == {name}.cap) {data} = k_list_grow_storage({data}, {at}, &{name}.cap, sizeof(u64), {at} + 1, &{name}.in);")
    cg_line("{data}[{at}] = {word};")
    cg_line("{base} += {count};")
    cg_close()
    cg_line("if ({limit} > 0) {name}.len = {limit};")
}

fun cg_packed_fill(s, dst, storage: int, start, limit: &string) {
    i := cg_fresh("fill_i")
    name := cg_name(dst)
    val := cg_iterator_value(s)
    cg_line("if ({limit} <= {name}.cap) {{")
    for pass in 0..2 {
        fast := pass == 0
        cg_indent(1)
        cg_line("for (k_int {i} = {start}; {i} < {limit}; {i}++) {{")
        cg_indent(1)
        if !cg_ignored(val) {
            cg_line("k_int {cg_name(val)} = {i};")
        }
        cg_storage_set(storage, CgStorage.Index, fast ? tc_native_text(&i) : 0)
        cg_block(cg_inner(s))
        cg_close()
        if fast {
            cg_line("if ({limit} > 0) {name}.len = {limit};")
        }
        cg_indent(-1)
        cg_line(fast ? "}} else {{" : "}}")
    }
}

fun cg_fill(s: int, start, limit: &string) -> bool {
    block := cg_inner(s)
    count := cg_count(block)
    if count == 0 {
        return false
    }
    dst := kb_push_target(cg_child(block, count - 1))
    storage := cg_storage(dst)
    if storage == 0 || cg_storage_field(storage, CgStorage.Fill) != s || cg_storage_field(storage, CgStorage.Flat) != 0 {
        return false
    }
    if cg_storage_field(storage, CgStorage.Bits) != 0 {
        cg_bit_fill(s, dst, storage, limit)
        return true
    }
    packed_type := cg_storage_field(storage, CgStorage.PackedType)
    t := cg_symbol_type(dst)
    physical := packed_type != 0 ? tr_text(packed_type) : cp_type(cg_elem(t))
    name := cg_name(dst)
    // A very large bound can still grow incrementally.
    cg_line("if ({limit} > {name}.cap && (u64){limit} <= {CgReserveBytes}u / sizeof({physical}))")
    if packed_type != 0 {
        data := cg_storage_text(storage, CgStorage.Data)
        cg_line("\t{data} = k_list_grow_storage({data}, {name}.len, &{name}.cap, sizeof({physical}), {limit}, &{name}.in);")
    } else {
        cg_line("\t{cp_type(t)}_reserve(&{name}, {limit}, \"list fill\");")
    }
    if packed_type != 0 && cg_storage_field(storage, CgStorage.RowLoop) == 0 &&
    kc_sc_statement(s, 42) == 0 && kc_sc_statement(s, 17) == 0 && kc_sc_statement(s, 16) == 0 {
        cg_packed_fill(s, dst, storage, start, limit)
        return true
    }
    return false
}
