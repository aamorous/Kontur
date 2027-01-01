fun cg_resume_point(position: int) -> int {
    n := cg_next_wait()
    if !kc_task_resume_valid(n) {
        kc_cli_fatal(tc_native_text((kc_english() ? "{cg_location(position)}: more than 32,767 waits in one task" : "{cg_location(position)}: в задаче больше 32767 ожиданий")))
    }
    cg_line("fr->_w.w.st = {n};")
    return n
}

fun cg_wait(sel: &string, position: int, n: int = 1, fallback: bool = false, rotation: &string = "NULL", pick: &string = "") {
    step := cg_resume_point(position)
    cg_line("/* fallthrough */")
    cg_line("case {step}:;")
    call := "k_select_step(&fr->_w, {sel}, {n}, {cg_bool(fallback)}, {rotation}, {cg_location(position)})"
    if pick.len == 0 {
        cg_line("if ({call} == -2) return 0; // (put aside: on from here when woken)")
    } else {
        cg_line("{pick} = {call};")
        cg_line("if ({pick} == -2) return 0;")
    }
}

fun cg_frame_send(call: int, sel: &string) {
    channel := cg_left(cg_left(call))
    elem := cg_elem(cg_type(channel))
    ch := cg_expr(channel)
    arg := cg_arg(call, 0)
    value := cg_value(arg, elem)
    cg_flush()
    source: string
    switch kc_task_send_storage(arg, elem) {
    case 0:
        // A shared literal remains immutable throughout a queued send.
        source = "_sent{cg_unique()}"
        cg_line("static const {cp_type(elem)} {source} = {value};")
    case 1:
        source = cg_name(cg_symbol(arg))
    default:
        // Standalone sends share one union. A select keeps each case live.
        slot := cg_unique()
        cp_put(cg.sends, "\t\t{cp_type(elem)} s{slot};\n")
        source = "fr->_send.s{slot}"
        cg_line("{source} = {value};")
    }
    cg_line("{sel}[0] = (k_Sel){{.ch = ({ch}).p, .val = (void *)&{source}, .send = true}};")
    cg_wait(sel, cg_position(call))
    if kc_tc_type(elem, 12) != 0 {
        cg_line("if (!{sel}[0].ok) {cp_drop(elem)}(&{source});")
    }
}

fun cg_frame_receive(s: int, sel: &string) -> bool {
    value := cg_rhs(s, 0)
    recv := kc_task_stmt_recv(value)
    channel := cg_left(cg_left(recv))
    elem := cg_elem(cg_type(channel))
    ch := cg_expr(channel)
    cg_flush()
    if kc_task_plain_receive(s, recv, elem) {
        symbol := cg_declaration(s, 0)
        name := cg_name(symbol)
        t := cg_symbol_type(symbol)
        cg_line("{cp_type(t)} {name};")
        cg_line("{sel}[0] = (k_Sel){{.ch = ({ch}).p, .val = &{name}, .send = false}};")
        cg_wait(sel, cg_position(recv))
        cg_change_plain(1)
        cg_line("if (!{sel}[0].ok) {{")
        cg_indent(1)
        fallback := cg_value(cg_right(value), t)
        cg_flush()
        cg_line("{name} = {fallback};")
        cg_close()
        return true
    }
    slot := cg_fresh("rv")
    cg_line("{cp_option(elem)} {slot} = {{0}};")
    cg_line("{sel}[0] = (k_Sel){{.ch = ({ch}).p, .val = &{slot}.value, .send = false}};")
    cg_wait(sel, cg_position(recv))
    cg_line("{slot}.ok = {sel}[0].ok;")
    cg_frame_slots.push(CgSlot{expression: recv, previous: kc_tc_expr(recv, 50)})
    kc_tc_expr_set(recv, 50, tc_native_text(&slot))
    cg_change_plain(1)
    return false
}

fun cg_frame_wait_stmt(s: int) -> bool {
    sel := "(&fr->_w.sel)"
    switch kc_task_wait_kind(s) {
    case 1:
        // Schedule exactly once, even if the timer fires before parking.
        call := cg_transfer(s)
        seconds := cg_expr(cg_arg(call, 0))
        cg_flush()
        step := cg_resume_point(cg_position(call))
        cg_line("if (k_sleep_step(&fr->_w, (f64)({seconds}), {cg_where(call)})) return 0;")
        cg_line("/* fallthrough */")
        cg_line("case {step}:;")
        return true
    case 2:
        cg_frame_send(cg_transfer(s), sel)
        return true
    case 3:
        return cg_frame_receive(s, sel)
    default:
        return false
    }
}

