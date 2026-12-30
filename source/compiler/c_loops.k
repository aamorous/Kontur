fun cg_give_counter(s: int) -> string {
    if !kc_task_give_counter(s, cg.frame, cg.frame_plain != 0) {
        return ""
    }
    name := cg_fresh("gc")
    cg_line("unsigned {name} = 0;")
    return name
}

fun cg_give_point(s: int, counter: &string) {
    switch kc_task_give_kind(s, counter.len > 0) {
    case 1:
        cg_line("if (__builtin_expect((++{counter} & 1023) == 0, 0)) K_GIVE();")
    case 2:
        step := cg_next_wait()
        if !kc_task_resume_valid(step) {
            kc_cli_fatal(tc_native_text((kc_english() ? "more than 32,767 waits and loops in one task" : "в задаче больше 32767 ожиданий и циклов")))
        }
        cg_line("if (__builtin_expect(K_LOAD_RELAXED(k_give_n) != 0, 0) && k_give_step()) {{")
        cg_line("\tfr->_w.w.st = {step};")
        cg_line("\treturn 0;")
        cg_line("case {step}:;")
        cg_line("}}")
    default:
        return
    }
}

fun cg_loop_start(s: int) {
    cg_loop_stack(s)
    kc_sc_statement_set(s, 44, 0)
    base := kc_sc_statement(s, 40)
    if base != 0 && kc_sc_statement(s, 41) != 0 && !cg.frame {
        cg_line("k_temp_back({tr_text(base)});")
        return
    }
    if kc_sc_statement(s, 42) == 0 || kc_sc_statement(s, 43) != 0 || cg.constant {
        return
    }
    mark := cg_fresh("tm")
    kc_sc_statement_set(s, 44, tc_native_text(&mark))
    cg_line("k_TempMark {mark} = k_temp_mark();")
}

fun cg_rewind(s: int) {
    mark := kc_sc_statement(s, 44)
    if mark != 0 {
        cg_line("k_temp_back({tr_text(mark)});")
    }
}

fun cg_loop_end(s: int) {
    if kc_sc_statement(s, 17) != 0 {
        cg_line("_cont{kc_sc_statement(s, 15)}: ;")
    }
    cg_rewind(s)
    cg_loop_stack(0)
}

fun cg_break_label(s: int) {
    if kc_sc_statement(s, 16) != 0 {
        cg_line("_brk{kc_sc_statement(s, 15)}: ;")
    }
}

fun cg_jump(s: int, stop: bool) {
    loops := kc_sc_statement(s, 14)
    count := cg_scope_count()
    for i in 0..count {
        scope := cg_at(count - 1 - i)
        cg_unwind(scope)
        if cg_scopes[scope - 1].loop {
            if loops == 0 {
                break
            }
            loops -= 1
        }
    }
    target := kc_sc_statement(s, 13)
    if target != 0 {
        label := stop ? "brk" : "cont"
        cg_line("goto _{label}{kc_sc_statement(target, 15)};")
        return
    }
    loop := cg_current_loop()
    if !stop {
        cg_rewind(loop)
        cg_line("continue;")
    } else if kc_sc_statement(loop, 45) != 0 {
        kc_sc_statement_set(loop, 46, 1)
        cg_line("goto {tr_text(kc_sc_statement(loop, 45))};")
    } else {
        cg_line("break;")
    }
}

fun cg_while(s: int) {
    counter := cg_give_counter(s)
    e := cg_transfer(s)
    simple := cg_readable() && counter.len == 0 && kc_cg_temporary(s, 0, 0) == 0 &&
    kc_task_statement(s, 14) == 0 && cg_simple_condition(e)
    if simple {
        condition := cg_expr(e)
        cg_flush()
        cg_line("while ({cg_condition(&condition)}) {{")
    } else {
        cg_line("for (;;) {{")
    }
    cg_indent(1)
    _ = cg_scope(true)
    if !simple {
        cg_give_point(s, &counter)
        cg_change_plain(1)
        temps := cg_temps(s)
        name: string
        if e != 0 {
            value := cp_flag(CpFlag.Readable) ? cg_single(e, builtins.bool_id) : cg_expr(e)
            cg_flush()
            name = cg_fresh("condition")
            cg_line("bool {name} = {value};")
        }
        cg_end_scope(temps)
        cg_change_plain(-1)
        if name.len > 0 {
            cg_line("if (!{name}) break;")
        }
    }
    cg_loop_start(s)
    if simple {
        cg_statements(cg_inner(s))
    } else {
        cg_block(cg_inner(s))
    }
    cg_loop_end(s)
    cg_pop()
    cg_close()
    cg_break_label(s)
}

fun cg_counted(s: int) {
    kc_sc_statement_set(s, 40, 0)
    if kc_sc_statement(s, 41) != 0 && !cg.frame {
        base := cg_fresh("rolling")
        kc_sc_statement_set(s, 40, tc_native_text(&base))
        cg_line("k_TempMark {base} = k_temp_mark();")
    }
    cg_range(s)
    cg_break_label(s)
}

