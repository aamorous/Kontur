@safe extern fun kc_cg_asm_part(statement, index, field: int) -> int

fun cg_assembly(s: int) {
    arm := tc_text(14, 0) == "arm64"
    text: string
    for i in 0..kc_cg_asm_part(s, 0, 0) {
        literal := kc_cg_asm_part(s, i, 1)
        if literal != 0 {
            text.push(tr_text(literal))
            continue
        }
        operand := kc_cg_asm_part(s, i, 2)
        t := cg_type(kc_sc_asm_operand(s, operand))
        width: string
        if arm {
            if t == builtins.f32_id || t == builtins.f64_id {
                width = t == builtins.f32_id ? "s" : "d"
            } else {
                width = tc_integer(t) && cg_bits(t) <= 32 ? "w" : "x"
            }
        }
        text.push("%{width}{operand}")
    }
    inputs, outputs: list[string]
    count := kc_sc_statement(s, 36)
    for i in 0..count + kc_sc_statement(s, 37) {
        e := kc_sc_asm_operand(s, i)
        regs := tc_kind(cg_type(e)) == TcTypeKind.Float ? (arm ? "w" : "x") : "r"
        if i < count {
            // Early clobber keeps outputs distinct from inputs still in use.
            outputs.push("\"=&{regs}\" ({cg_place(e)})")
        } else {
            inputs.push("\"{regs}\" ({cg_expr(e)})")
        }
    }
    cg_flush()
    cg_line("__asm__ __volatile__(\"{cp_escape(&text)}\" : {cg_join(&outputs)} : {cg_join(&inputs)} : \"cc\", \"memory\");")
}

fun cg_packed_push(dst, storage, arg: int) {
    row := cg_storage_field(storage, CgStorage.RowLoop) != 0
    name := cg_name(dst)
    item: string
    if row {
        cg_direct_row(dst, arg)
        if cg_storage_field(storage, CgStorage.Flat) != 0 {
            cg_line("{name}.len++;")
            return
        }
    } else {
        item = cg_fresh("item")
        elem := cg_elem(cg_symbol_type(dst))
        value := cg_value(arg, elem)
        cg_flush()
        cg_line("{cp_type(elem)} {item} = {value};")
    }
    data := cg_storage_text(storage, CgStorage.Data)
    index := cg_storage_text(storage, CgStorage.Index)
    packed_type := cg_storage_text(storage, CgStorage.PackedType)
    if index.len > 0 {
        if cg_storage_field(storage, CgStorage.Bits) != 0 {
            word := cg_storage_text(storage, CgStorage.Word)
            cg_line("{word} |= (u64){item} << {index};")
        } else {
            cg_line("{data}[{index}] = ({packed_type}){item};")
        }
        return
    }
    cg_line("if ({name}.len == {name}.cap) {data} = k_list_grow_storage({data}, {name}.len, &{name}.cap, sizeof(*{data}), {name}.len + 1, &{name}.in);")
    if row {
        rows := cg_storage_text(storage, CgStorage.Rows)
        cg_line("{data}[{name}.len++] = {rows}.len;")
    } else {
        cg_line("{data}[{name}.len++] = ({packed_type}){item};")
    }
}

fun cg_expression_statement(s: int) {
    if cg.frame && cg_frame_wait_stmt(s) {
        return
    }
    dst := kb_push_target(s)
    if s == cg.arena_push {
        name := cg_name(dst)
        limit := tr_text(cg.arena_limit)
        cg_line("if (!{name}.cap) k_arena_fill_hint({name}.in, {limit}, sizeof(*{name}.data));")
    }
    storage := cg_storage(dst)
    fold := cg_storage_field(storage, CgStorage.Fold)
    e := cg_transfer(s)
    if fold != 0 {
        arg := cg_arg(e, 0)
        if cg_storage_field(storage, CgStorage.RowLoop) != 0 {
            cg_direct_row(dst, arg)
        } else {
            value := cg_value(arg, cg_elem(cg_symbol_type(dst)))
            cg_flush()
            cg_fold_item(fold, &value)
        }
        return
    }
    if cg_storage_field(storage, CgStorage.PackedType) != 0 {
        cg_packed_push(dst, storage, cg_arg(e, 0))
        return
    }
    value := cg_expr(e)
    cg_flush()
    if !cp_flag(CpFlag.Readable) || value != "((void)0)" {
        cg_line("(void)({value});")
    }
}

fun cg_stmt_inner(s: int) {
    kc_cp_mark(cg.output, kc_sc_statement_position(s))
    kind := cg_statement_kind(s)
    switch kind {
    case StmtKind.Block:
        if kc_sc_statement(s, 8) != 0 {
            cg_lock(s)
        } else {
            cg_block(s)
        }
    case StmtKind.Variable:
        cg_variables(s)
    case StmtKind.Assembly:
        cg_assembly(s)
    case StmtKind.While:
        cg_while(s)
    case StmtKind.Return:
        cg_return(s)
    case StmtKind.Break, StmtKind.Continue:
        cg_jump(s, kind == StmtKind.Break)
    case StmtKind.Defer:
        cg_defer(cg_inner(s), kc_sc_statement(s, 10) != 0)
    case StmtKind.Assign, StmtKind.Expression, StmtKind.If, StmtKind.Range, StmtKind.Switch, StmtKind.Select:
        temps := cg_temps(s)
        part switch kind {
        case StmtKind.Assign:
            if cg.frame {
                _ = cg_frame_wait_stmt(s)
            }
            cg_assign(s)
        case StmtKind.Expression:
            cg_expression_statement(s)
        case StmtKind.If:
            cg_if(s)
        case StmtKind.Range:
            cg_counted(s)
        case StmtKind.Switch:
            cg_switch(s)
        case StmtKind.Select:
            cg_select(s)
        }
        cg_end_scope(temps)
    }
}
