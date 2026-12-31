struct CgSelectArm {
    index: int
    receive: bool
    element: int
    buffer: string
}

fun cg_select_arm(call: int, sel: &string, index: int) -> CgSelectArm {
    elem := cg_elem(cg_type(call))
    ch := cg_expr(cg_left(cg_left(call)))
    cg_flush()
    arm := CgSelectArm{index: index, receive: tc_text(0, cg_left(call)) == "recv", element: elem}
    if arm.receive {
        arm.buffer = cg_fresh("rv")
        cg_line("{cp_type(elem)} {arm.buffer};")
        cg_line("{sel}[{index}] = (k_Sel){{.ch = ({ch}).p, .val = &{arm.buffer}, .send = false}};")
        return arm
    }
    arg := cg_arg(call, 0)
    if kc_tc_type(elem, 12) != 0 && tc_place(arg) && cg_type(arg) == elem && kc_tc_expr(arg, 53) == 0 {
        arm.buffer = cg_address(arg)
    } else {
        // A later case can mutate this value. Snapshot it in source order.
        temp := cg_fresh("sv")
        value := cg_value(arg, elem)
        cg_flush()
        cg_line("{cp_type(elem)} {temp} = {value};")
        if kc_tc_type(elem, 12) != 0 {
            cg_own_value(&temp, elem)
        }
        arm.buffer = "&{temp}"
    }
    cg_flush()
    cg_line("{sel}[{index}] = (k_Sel){{.ch = ({ch}).p, .val = {arm.buffer}, .send = true}};")
    return arm
}

fun cg_select_body(clause: int, arm: &CgSelectArm, sel: &string) {
    cg_indent(1)
    scope := cg_scope(false)
    if arm.index >= 0 {
        elem := arm.element
        if arm.receive {
            symbol := kc_sc_case(clause, 2)
            if symbol != 0 {
                t := cg_symbol_type(symbol)
                name := cg_name(symbol)
                cg_line("{cp_type(t)} {name} = {{0}};")
                cg_line("if ({sel}[{arm.index}].ok) {{ {name}.value = {arm.buffer}; {name}.ok = true; }}")
                if kc_tc_type(t, 12) != 0 {
                    cg_own(scope, symbol)
                }
            } else if kc_tc_type(elem, 12) != 0 {
                cg_line("if ({sel}[{arm.index}].ok) {cp_drop(elem)}(&{arm.buffer});")
            }
        } else if kc_tc_type(elem, 12) != 0 {
            cg_line("memset({arm.buffer}, 0, sizeof({cp_type(elem)})); // (it's in the channel now)")
        }
    }
    cg_case_statements(clause, scope)
    cg_indent(-1)
}

fun cg_select(s: int) {
    count := cg_case_count(s)
    n := 0
    for i in 0..count {
        if kc_sc_case(cg_case(s, i), 9) != 0 {
            n += 1
        }
    }
    cg_open()
    scope := cg_scope(false)
    sel := cg_fresh("sel")
    capacity := n > 1 ? n : 1
    cg_line("k_Sel {sel}[{capacity}];")
    arms: list[CgSelectArm]
    index := 0
    for i in 0..count {
        call := kc_sc_case(cg_case(s, i), 9)
        if call == 0 {
            arms.push(CgSelectArm{index: -1})
        } else {
            arms.push(cg_select_arm(call, &sel, index))
            index += 1
        }
    }
    frame := cg.frame
    if frame {
        cg_change_plain(1)
    }
    pick := cg_fresh("pick")
    rotation: string = "NULL"
    if n > 1 {
        counter := cg_fresh("select_turn")
        cg_line("static unsigned {counter};")
        rotation = "&{counter}"
    }
    if frame {
        cg_change_plain(-1)
        cg_line("int {pick};")
        cg_wait(&sel, kc_sc_statement_position(s), n, count != n, &rotation, &pick)
    } else {
        cg_line("int {pick} = k_select({sel}, {n}, {cg_bool(count != n)}, {rotation}, {cg_statement_location(s)});")
    }
    for i in 0..count {
        if arms[i].index >= 0 {
            cg_case_start(i == 0, "{pick} == {arms[i].index}")
        } else {
            cg_case_start(i == 0, "{pick} < 0")
        }
        cg_select_body(cg_case(s, i), arms[i], &sel)
    }
    if count > 0 {
        cg_line("}}")
    }
    cg_end_scope(scope)
    cg_close()
}

