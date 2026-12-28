// Replace a read-only loop over strings.lines/fields/split with each_*.
// Only an immutable, stable argument can remain borrowed across iterations.
fun cg_string_parts(s, call, val: int) -> bool {
    if kc_bnd_debug() || cg.frame || kc_task_give_on() || kc_sc_statement(s, 6) != 0 ||
    kc_sc_iteration_info(s, 2) != 0 || tc_expr_kind(call) != ExprKind.Call || tc_call_kind(call) != CallKind.Proc ||
    cg_symbol_type(val) != builtins.string_id {
        return false
    }
    callee := kc_tc_expr(call, 7)
    owner := kc_tc_proc(callee, 4)
    if owner == 0 || kc_call_package(owner, 0, 0) == 0 || tc_text(10, owner) != "strings" {
        return false
    }
    name := tc_text(6, callee)
    each := name == "lines" ? "each_line" : name == "fields" ? "each_field" : name == "split" ? "each_split" : ""
    n := name == "split" ? 2 : 1
    if each.len == 0 || kc_tc_expr(call, 37) != n {
        return false
    }
    for i in 0..n {
        arg := cg_full(call, i)
        if arg == 0 || !tc_string(cg_type(arg)) || kc_tc_expr(arg, 9) != 0 ||
        (tc_expr_kind(arg) != ExprKind.Ident && tc_expr_kind(arg) != ExprKind.String) {
            return false
        }
    }
    symbol := kc_tc_name(0, tc_native_text(each), kc_tc_package_scope(owner), 0)
    if symbol == 0 || cg_symbol_kind(symbol) != TcSymbolKind.Procedure || kc_tc_symbol(symbol, 7) != 1 {
        return false
    }
    procedure := kc_tc_item(2, symbol, 0)
    t := kc_tc_proc(procedure, 1)
    if t == 0 || kc_tc_proc(procedure, 6) != n + 1 || kc_tc_parameter(procedure, n, 1) != int(ParameterMode.Mutate) ||
    tc_kind(t) != TcTypeKind.Option || cg_elem(t) != builtins.text_view {
        return false
    }
    scan := KbKeep{list: val, ok: true, string_part: true, borrow_input: !cp_flag(CpFlag.Spawns)}
    kb_keep_statement(*scan, cg_inner(s))
    if !scan.ok {
        return false
    }
    args: list[string]
    for i in 0..n {
        arg := cg_full(call, i)
        value := cg_view(arg)
        cg_flush()
        v := cg_symbol(arg)
        stable := scan.borrow_input && v != 0 && cg_symbol_kind(v) == TcSymbolKind.Parameter &&
        kc_da_read(2, v, 2) == int(ParameterMode.Read) && cg_symbol_type(v) == builtins.text_view &&
        !cg_reference(v) && kc_tc_symbol(v, 6) == 0 && kc_bnd_symbol(v, 3) == 0
        if tc_expr_kind(arg) != ExprKind.String && !stable {
            copy := cg_fresh("parts_text")
            cg_line("k_String {copy} = k_String_from({value});")
            cg_own_value(&copy, builtins.string_id)
            value = "k_String_view({copy})"
        }
        args.push(value)
    }
    state := cg_fresh("parts_it")
    part := cg_fresh("part")
    cg_line("{cp_type(kc_tc_parameter(procedure, n, 0))} {state} = {{0}};")
    key := cg_iterator_key(s)
    index: string
    if key != 0 {
        index = cg_fresh("parts_index")
        cg_line("k_int {index} = 0;")
    }
    cg_line("for (;;) {{")
    cg_line("\t{cp_type(t)} {part} = {cp_name(CpName.Procedure, procedure)}({cg_join(&args)}, &{state});")
    cg_line("\tif (!{part}.ok) break;")
    if key != 0 {
        cg_line("\tk_int {cg_name(key)} = {index}++;")
    }
    if tr_text(kc_sc_iteration_info(s, 1)) != "_" {
        cg_line("\tk_String {cg_name(val)} = k_String_lit({part}.value);")
    }
    return true
}
