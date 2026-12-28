@safe extern fun kc_cg_temporary(statement, index, field: int) -> int

fun cg_change_plain(delta: int) {
    cg.frame_plain += delta
    assert(cg.frame_plain >= 0)
}

fun cg_rename(symbol: int, name: &string) {
    kc_tc_symbol_set(symbol, 33, tc_native_text(name))
}

fun cg_name(symbol: int) -> string = cp_name(CpName.Symbol, symbol)

fun cg_symbol_type(symbol: int) -> int = kc_tc_symbol(symbol, 1)

fun cg_declaration(s, index: int) -> int = kc_task_item(13, s, index)

fun cg_statement_kind(s: int) -> StmtKind = StmtKind(kc_sc_statement(s, 0))

fun cg_transfer(s: int) -> int = kc_sc_statement(s, 1)

fun cg_inner(s: int) -> int = kc_sc_statement(s, 2)

fun cg_statement(s: int) {
    plain := cg.frame_plain
    if cg.frame && plain == 0 && !kc_task_stmt_waits(s) {
        cg.frame_plain = 1
    }
    cg_stmt_inner(s)
    cg.frame_plain = plain
}

// LIFO, including errdefer. A deferred action cannot be suspended halfway.
fun cg_unwind(scope: int) {
    procedure := cg.procedure
    count := cg_scopes[scope - 1].items.len
    for offset in 0..count {
        i := count - 1 - offset
        statement := cg_scopes[scope - 1].items[i].statement
        if statement != 0 {
            conditional := cg_scopes[scope - 1].items[i].on_error
            if conditional {
                condition := cg.ret_error
                if condition == 0 {
                    continue
                }
                cg_line("if ({tr_text(condition)}) {{")
                cg_indent(1)
            }
            cg_change_plain(1)
            cg_statement(statement)
            cg_change_plain(-1)
            if conditional {
                cg_close()
            }
            continue
        }
        t := cg_scopes[scope - 1].items[i].type_id
        if t == 0 {
            cg_line(cg_scopes[scope - 1].items[i].text)
            continue
        }
        name := cg_scopes[scope - 1].items[i].text
        if procedure != 0 && kc_tc_proc(procedure, 21) == t && kc_tc_type(t, 26) == procedure {
            cg_line("{cp_type(t)}_drop_fields(&{name});")
        } else {
            cg_line("{cp_drop(t)}(&{name});")
        }
    }
}

fun cg_finish(scope: int, exits: bool) {
    if !exits {
        cg_unwind(scope)
    }
    cg_pop()
}

fun cg_temps(s: int) -> int {
    scope := cg_scope(false)
    for i in 0..kc_cg_temporary(s, 0, 0) {
        t := kc_cg_temporary(s, i, 1)
        name := cg_temp(kc_cg_temporary(s, i, 2))
        count := kc_cg_temporary(s, i, 3)
        if count > 0 {
            cg_line("{cp_type(t)} {name}[{count}];")
        } else {
            cg_line("{cp_type(t)} {name} = {{0}};")
            cg_own_value(&name, t)
        }
    }
    return scope
}

fun cg_statements(block: int) {
    scope := cg_scope(false)
    procedure := cg.procedure
    reserve := kc_tc_proc(procedure, 22)
    read := kc_tc_proc(procedure, 23)
    count := kc_sc_statement(block, 18)
    i := 0
    for i < count {
        s := kc_sc_item(1, block, i)
        i += 1
        if reserve == s {
            cg_reuse_reserve(s)
        }
        if read == s {
            item := cg_declaration(s, 0)
            src := kc_tc_item(4, procedure, 0)
            index := cg_rhs(s, 0)
            name := cg_name(item)
            cg_line("{cp_type(cg_symbol_type(item))} {name};")
            cg_line("memcpy(&{name}, {cp_type(cg_symbol_type(src))}_at(&{cg_name(src)}, {cg_name(cg_symbol(cg_right(index)))}, {cg_where(index)}), sizeof({name}));")
            continue
        }
        next := i < count ? kc_sc_item(1, block, i) : 0
        if next != 0 && cg_statement_kind(s) == StmtKind.Variable && cg_match_stream(s, next) {
            i += 1
            continue
        }
        if cg_recv_append(s) || (next != 0 && cg_last_send(s, next)) {
            continue
        }
        cg_statement(s)
    }
    cg_finish(scope, kc_codegen_block_exits(block))
}

fun cg_block(block: int) {
    cg_open()
    cg_statements(block)
    cg_close()
}

