enum CgStorage {
    Fill
    RowLoop
    RowType
    Bits
    PackedType
    ReadType
    Fold
    Data
    Rows
    Flat
    Index
    Word
}

@safe extern fun kc_bnd_storage_read(storage, field: int) -> int

fun cg_storage(symbol: int) -> int = kc_bnd_symbol(symbol, 4)

fun cg_storage_field(storage: int, field: CgStorage) -> int = kc_bnd_storage_read(storage, int(field))

fun cg_storage_text(storage: int, field: CgStorage) -> string = tr_text(cg_storage_field(storage, field))

fun cg_storage_set(storage: int, field: CgStorage, value: int) {
    kc_bnd_storage_write(storage, int(field), value)
}

fun cg_storage_name(storage: int, field: CgStorage, prefix: &string) -> string {
    name := cg_fresh(prefix)
    cg_storage_set(storage, field, tc_native_text(&name))
    return name
}

fun cg_row_view(symbol, index: int) -> bool {
    base := cg_left(index)
    if tc_expr_kind(index) != ExprKind.Index || tc_expr_kind(base) != ExprKind.Ident {
        return false
    }
    outer := cg_storage(cg_symbol(base))
    if cg_storage_field(outer, CgStorage.Rows) == 0 {
        return false
    }
    j := cg_expr(cg_right(index))
    start := cg_fresh("row_start")
    cg_flush()
    offsets := cg_storage_text(outer, CgStorage.Data)
    name := cg_name(symbol)
    cg_line("k_int {start} = {j} ? {offsets}[{j} - 1] : 0;")
    cg_line("{cp_type(cg_symbol_type(symbol))} {name} = {{0}};")
    storage := kc_bnd_storage_new(symbol)
    data := cg_storage_name(storage, CgStorage.Data, "row_items")
    row_type := cg_storage_field(outer, CgStorage.RowType)
    cg_storage_set(storage, CgStorage.ReadType, row_type)
    rows := cg_storage_text(outer, CgStorage.Rows)
    cg_line("{tr_text(row_type)} *{data} = {rows}.data ? {rows}.data + {start} : NULL;")
    cg_line("{name}.len = {offsets}[{j}] - {start};")
    return true
}

fun cg_local_storage(s, symbol, t: int, name: &string) {
    storage := cg_storage(symbol)
    row_type := cg_storage_field(storage, CgStorage.RowType)
    if row_type != 0 {
        cg_storage_set(storage, CgStorage.Flat, cg_flat_rows(s, symbol) ? 1 : 0)
        rows := cg_storage_name(storage, CgStorage.Rows, "row_values")
        cg_line("struct {{ {tr_text(row_type)} *data; k_int len, cap; }} {rows} = {{0}};")
    }
    packed_type := cg_storage_field(storage, CgStorage.PackedType)
    local := cg.local_buffers
    if packed_type != 0 && cg_storage_field(storage, CgStorage.Flat) == 0 {
        data := cg_storage_name(storage, CgStorage.Data, "packed_items")
        if local < 8 {
            buffer := cg_fresh("local_items")
            cg_line("{tr_text(packed_type)} {buffer}[8], *{data} = {buffer};")
            cg_line("{name}.cap = 8; {name}.in = K_LIST_STACK;")
            cg.local_buffers = local + 1
        } else {
            cg_line("{tr_text(packed_type)} *{data} = NULL;")
        }
    } else if !cg.frame && local < 8 && kb_local_buffer(s, symbol, false) {
        buffer := cg_fresh("local_items")
        cg_line("{cp_type(cg_elem(t))} {buffer}[8];")
        cg_line("{name}.data = {buffer}; {name}.cap = 8; {name}.in = K_LIST_STACK;")
        cg.local_buffers = local + 1
    }
    memory := kc_da_read(2, symbol, 0)
    if memory != 0 && (tc_kind(t) == TcTypeKind.List || tc_kind(t) == TcTypeKind.Map) {
        address := cg_reference(memory) ? "" : "&"
        cg_line("{name}.in = k_arena_get({address}{cg_name(memory)});")
    }
}

fun cg_local_cleanup(symbol, scope: int) {
    if kc_tc_symbol(symbol, 4) == 0 || tc_text(4, symbol) == "_" {
        return
    }
    storage := cg_storage(symbol)
    if cg_storage_field(storage, CgStorage.Fold) != 0 {
        return
    }
    packed_type := cg_storage_field(storage, CgStorage.PackedType)
    cleanup: string
    if packed_type != 0 && cg_storage_field(storage, CgStorage.Flat) == 0 {
        name := cg_name(symbol)
        data := cg_storage_text(storage, CgStorage.Data)
        cleanup = "if (!{name}.in) {{ k_small_put({data}, (size_t){name}.cap * sizeof({tr_text(packed_type)})); }}"
    }
    if cg_storage_field(storage, CgStorage.RowType) != 0 {
        rows := cg_storage_text(storage, CgStorage.Rows)
        cleanup.push(" k_small_put({rows}.data, (size_t){rows}.cap * sizeof(*{rows}.data));")
    }
    if cleanup.len != 0 {
        cg_scopes[scope - 1].items.push(CgAction{text: cleanup.take()})
    } else {
        cg_own(scope, symbol)
    }
}

fun cg_variable(s, symbol, i: int) {
    if cg_fold_decl(s, symbol) {
        return
    }
    procedure := cg.procedure
    kb_plan_storage(s, symbol, !cg.frame && !kc_task_give_on(), kc_tc_proc(procedure, 4))
    t := cg_symbol_type(symbol)
    name := cg_name(symbol)
    if i < kc_sc_statement(s, 37) {
        e := cg_rhs(s, i)
        if cg_row_view(symbol, e) {
            return
        }
        if kc_tc_symbol(symbol, 3) != 0 {
            pointer := cg_list_address(cg_left(e))
            cg_flush()
            cg_line("{cp_type(t)} *{name} = {pointer};")
            return
        }
        // Returning the address of a shallow local copy would dangle.
        discard := tc_text(4, symbol) == "_"
        if kc_tc_symbol(symbol, 31) != 0 && procedure != 0 && tc_address_view_result(kc_tc_proc(procedure, 1)) &&
        !tc_soa_whole(e) && !tc_unaligned(e) && !discard {
            pointer := cg_address(e)
            cg_flush()
            cg_line("{cp_type(t)} *{name} = {pointer};")
            kc_cp_reference(symbol)
            return
        }
        memory := kc_da_read(2, symbol, 0)
        value := memory != 0 && t == builtins.text_view ? cg_arena_value(e, memory) : cg_single(e, t)
        cg_flush()
        if discard {
            temp := cg_fresh("u")
            cg_line("{cp_type(t)} {temp} = {value};")
            if kc_tc_type(t, 12) != 0 {
                cg_line("{cp_drop(t)}(&{temp});")
            }
            return
        }
        cg_line("{cp_type(t)} {name} = {value};")
    } else {
        initial: string
        if cg_readable() && !kc_cp_nonzero(t) {
            initial = t == builtins.bool_id ? "false" : tc_numeric(t) ? "0" : "{{0}}"
        } else {
            initial = cg_default(t)
        }
        cg_line("{cp_type(t)} {name} = {initial};")
    }
    cg_local_storage(s, symbol, t, &name)
}

fun cg_variables(s: int) {
    temps := cg_temps(s)
    if cg.frame && cg_frame_wait_stmt(s) {
        cg_end_scope(temps)
        return
    }
    count := kc_task_statement(s, 3)
    if kc_sc_statement(s, 37) == 1 && kc_task_statement(s, 15) > 1 {
        e := cg_rhs(s, 0)
        t := cg_type(e)
        value := cg_value(e, t)
        cg_flush()
        name := cg_fresh("u")
        cg_line("{cp_type(t)} {name} = {value};")
        for i in 0..count {
            symbol := cg_declaration(s, i)
            field := cg_symbol_type(symbol)
            part := "{name}.{cg_part(t, i)}"
            if tc_text(4, symbol) == "_" {
                if kc_tc_type(field, 12) != 0 {
                    cg_line("{cp_drop(field)}(&{part});")
                }
            } else {
                cg_line("{cp_type(field)} {cg_name(symbol)} = {part};")
            }
            cg_local_cleanup(symbol, temps - 1)
        }
    } else {
        for i in 0..count {
            symbol := cg_declaration(s, i)
            cg_variable(s, symbol, i)
            cg_local_cleanup(symbol, temps - 1)
        }
    }
    // Variables outlive their initializer temporaries.
    cg_end_scope(temps)
}
