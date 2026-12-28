fun cg_row_element(loop, dst: int) -> string {
    body := cg_inner(loop)
    last := cg_count(body) - 1
    for i in 0..last {
        cg_statement(cg_child(body, i))
    }
    expression := cg_arg(cg_transfer(cg_child(body, last)), 0)
    value := cg_value(expression, cg_elem(cg_elem(cg_symbol_type(dst))))
    cg_flush()
    return value
}

// Over-large rows grow one contiguous chunk at a time. Limit speculative
// allocation using the same byte budget as for a non-nested counted fill.
fun cg_row_chunks(loop, dst, storage: int, data, count: &string) {
    done := cg_fresh("row_done")
    chunk := cg_fresh("row_chunk")
    room := cg_fresh("row_room")
    cg_line("for (k_int {done} = 0; {done} < {count};) {{")
    cg_indent(1)
    cg_line("k_int {chunk} = {count} - {done}, {room} = {data}.cap - {data}.len;")
    cg_line("if ({chunk} > {room}) {{")
    cg_indent(1)
    cg_line("if ((u64){chunk} > {CgReserveBytes}u / sizeof(*{data}.data) || {chunk} > INT64_MAX - {data}.len)")
    cg_line("\t{chunk} = {room} ? {room} : 1;")
    cg_line("if ({chunk} > {room}) {{")
    cg_line("\tif ({data}.len == INT64_MAX) k_panic(\"list fill\", \"row data too large\");")
    cg_line("\t{data}.data = k_list_grow({data}.data, &{data}.cap, sizeof(*{data}.data), {data}.len + {chunk});")
    cg_line("}}")
    cg_close()
    base := cg_fresh("row_base")
    idx := cg_fresh("row_i")
    lane := cg_storage_text(storage, CgStorage.RowType)
    cg_line("{lane} *{base} = {data}.data + {data}.len;")
    cg_line("for (k_int {idx} = 0; {idx} < {chunk}; {idx}++) {{")
    cg_indent(1)
    _ = cg_scope(false)
    symbol := cg_iterator_value(loop)
    if !cg_ignored(symbol) {
        cg_line("k_int {cg_name(symbol)} = {done} + {idx};")
    }
    cg_open()
    value := cg_row_element(loop, dst)
    cg_line("{base}[{idx}] = ({lane})({value});")
    cg_close()
    cg_pop()
    cg_close()
    cg_line("{data}.len += {chunk}; {done} += {chunk};")
    cg_close()
}

fun cg_direct_row(dst, call: int) {
    procedure := kc_tc_expr(call, 7)
    storage := cg_storage(dst)
    loop := cg_storage_field(storage, CgStorage.RowLoop)
    arg := cg_fresh("row_arg")
    count := cg_fresh("row_count")
    t := kc_tc_parameter(procedure, 0, 0)
    value := cg_value(cg_full(call, 0), t)
    cg_flush()
    cg_line("{cp_type(t)} {arg} = {value};")
    cg_open()
    _ = cg_scope(false)
    cg_line("{cp_type(t)} {cp_parameter(procedure, 0)} = {arg};")
    body := kc_tc_proc(procedure, 17)
    for i in 0..cg_count(body) - 3 {
        cg_statement(cg_child(body, i))
    }
    limit := cg_expr(cg_right(cg_iterator(loop)))
    cg_flush()
    cg_line("k_int {count} = {limit};")
    fold := cg_storage_field(storage, CgStorage.Fold)
    if fold != 0 {
        symbol := cg_iterator_value(loop)
        index := cg_ignored(symbol) ? cg_fresh("row_i") : cg_name(symbol)
        cg_line("for (k_int {index} = 0; {index} < {count}; {index}++) {{")
        cg_indent(1)
        _ = cg_scope(false)
        cg_fold_item(fold, cg_row_element(loop, dst))
        cg_pop()
        cg_close()
    } else {
        cg_row_chunks(loop, dst, storage, cg_storage_text(storage, CgStorage.Rows), &count)
    }
    cg_pop()
    cg_close()
}
