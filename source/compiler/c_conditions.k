fun cg_else_if(branch: int) {
    temps := cg_temps(branch)
    cg_if(branch)
    cg_end_scope(temps)
}

fun cg_if(s: int) {
    bind := kc_sc_statement(s, 5)
    constant := kc_sc_statement(s, 11)
    yes := kc_sc_statement(s, 3)
    no := kc_sc_statement(s, 4)
    another := no != 0 && cg_statement_kind(no) == StmtKind.If
    if bind == 0 && constant != 0 {
        if constant == 2 {
            cg_block(yes)
        } else if another {
            cg_else_if(no)
        } else if no != 0 {
            cg_block(no)
        }
        return
    }
    e := cg_transfer(s)
    if bind != 0 && (kc_sc_statement(s, 6) != 0 || kc_sc_statement(s, 28) != 0) {
        // A borrowed get binds the selected slot only in the success branch.
        name := cg_fresh(cg_name(bind))
        cg_rename(bind, &name)
        reference := cg_reference(bind)
        pointer := reference ? name.clone() : cg_fresh("p")
        raw := cg_get_ref(e, false)
        t := cp_type(cg_symbol_type(bind))
        cg_line("{t} *{pointer} = {raw};")
        cg_line("if ({pointer}) {{")
        cg_indent(1)
        if !reference {
            cg_line("{t} {name} = *{pointer};")
            cg_line("(void){name};")
        }
        scope := cg_scope(false)
        cg_statements(yes)
        cg_finish(scope, kc_codegen_block_exits(yes))
    } else if bind != 0 {
        // Transfer the option payload to a local owner, or drop it at '_'.
        ot := cg_type(e)
        value := cg_value(e, ot)
        cg_flush()
        temp := cg_fresh("b")
        cg_line("{cp_type(ot)} {temp} = {value};")
        cg_line("if ({temp}.ok) {{")
        cg_indent(1)
        scope := cg_scope(false)
        t := cg_symbol_type(bind)
        if tc_text(4, bind) != "_" {
            cg_line("{cp_type(t)} {cg_name(bind)} = {temp}.value;")
            if kc_tc_symbol(bind, 4) != 0 {
                cg_own(scope, bind)
            }
        } else if kc_tc_type(t, 12) != 0 {
            cg_line("{cp_drop(t)}(&{temp}.value);")
        }
        cg_statements(yes)
        cg_finish(scope, kc_codegen_block_exits(yes))
    } else {
        // The condition finishes before either branch can suspend.
        cg_change_plain(1)
        test := cg_expr(e)
        cg_flush()
        cg_change_plain(-1)
        cg_line("if ({cg_condition(&test)}) {{")
        cg_indent(1)
        cg_statements(yes)
        if no == 0 {
            cg_close()
            return
        }
    }
    cg_indent(-1)
    cg_line("}} else {{")
    cg_indent(1)
    if another {
        cg_else_if(no)
    } else if no != 0 {
        cg_statements(no)
    }
    cg_close()
}

