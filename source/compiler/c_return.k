fun cg_failure_flag(t: int, result: &string) -> int {
    if tc_kind(t) == TcTypeKind.Result {
        return tc_native_text("!{result}.ok")
    }
    if t == builtins.error_id {
        return tc_native_text("{result}.set")
    }
    if tc_kind(t) == TcTypeKind.Union {
        return tc_native_text("{result}.tag != 0")
    }
    if tc_kind(t) == TcTypeKind.Tuple && kc_tc_type(t, 23) > 0 {
        index := kc_tc_type(t, 23) - 1
        last := cg_field_type(t, index)
        if last == builtins.error_id || tc_kind(last) == TcTypeKind.Union {
            return cg_failure_flag(last, "{result}.{cg_field_name(t, index)}")
        }
    }
    return 0
}

// Forward both outcomes of 'return ok f()?' exactly once. The caller still
// runs its cleanup, including conditional errdefer actions.
fun cg_forwarded(ctor, t: int) -> int {
    if cg.frame || tc_expr_kind(ctor) != ExprKind.Call || tc_call_kind(ctor) != CallKind.ResultOk ||
    cg_type(ctor) != t || cg_args(ctor) != 1 {
        return ctor
    }
    arg := cg_arg(ctor, 0)
    if tc_expr_kind(arg) != ExprKind.Catch || kc_sc_extra_expr(arg, 1) == 0 || kc_sc_extra_expr(arg, 0) == 0 ||
    kc_sc_extra_expr(arg, 3) != 0 || kc_tc_expr(arg, 53) != 0 || kc_tc_expr(arg, 48) != 0 {
        return ctor
    }
    call := cg_left(arg)
    if tc_expr_kind(call) != ExprKind.Call || cg_type(call) != t || kc_tc_expr(call, 48) != 0 || kc_tc_expr(call, 53) != 0 {
        return ctor
    }
    if cg.scalar_result && tc_call_kind(call) == CallKind.Proc && kc_cp_scalar(kc_tc_expr(call, 7)) {
        return ctor
    }
    return call
}

fun cg_return_value(s, t, count: int) -> string {
    if count == 0 {
        return cg_default(t)
    }
    cg.returning = true
    if tc_kind(t) != TcTypeKind.Tuple || count == 1 {
        result := cg_single(cg_forwarded(kc_sc_item(0, s, 0), t), t)
        cg.returning = false
        return result
    }
    parts: list[string]
    last := -1
    for i in 0..count {
        if cg_hoists(kc_sc_item(0, s, i)) || kc_expression_has_effect(kc_sc_item(0, s, i)) {
            last = i
        }
    }
    for i in 0..count {
        field := cg_field_type(t, i)
        value := cg_value(kc_sc_item(0, s, i), field)
        if i < last {
            value = cg_hoisted(cg_save(cp_type(field), &value), field)
        }
        parts.push(value)
    }
    cg.returning = false
    return "({cp_type(t)}){{{cg_join(&parts)}}}"
}

fun cg_clean() -> bool {
    for i in 0..cg_scope_count() {
        if cg_scopes[cg_at(i) - 1].items.len != 0 {
            return false
        }
    }
    return true
}

fun cg_return(s: int) {
    t := kc_tc_proc(cg.procedure, 1)
    count := kc_sc_statement(s, 9)
    _ = cg_temps(s)
    name: string
    scalar := cg.scalar_result
    if t != builtins.void_id {
        value := cg_return_value(s, t, count)
        cg_flush()
        if cg_readable() && !scalar && cg_clean() {
            cg_line("return {value};")
            cg_pop()
            return
        }
        name = cg_fresh("r")
        cg_line("{cp_type(t)} {name} = {value};")
    } else if count != 0 {
        value := cg_expr(kc_sc_item(0, s, 0))
        cg_flush()
        if value.len > 0 && (!cp_flag(CpFlag.Readable) || value != "((void)0)") {
            cg_line("(void)({value});")
        }
    }
    saved := cg.ret_error
    if name.len > 0 {
        cg.ret_error = cg_failure_flag(t, &name)
    }
    cg_unwind_scopes()
    cg.ret_error = saved
    if cg.frame {
        if name.len > 0 && kc_tc_type(t, 12) != 0 {
            cg_line("{cp_drop(t)}(&{name});")
        }
        cg_line("return 1;")
    } else if scalar {
        cg_line("if ({name}.ok) return (k_IntOutcome){{(u64){name}.data.value, true}};")
        cg_line("*k_out_error = {name}.data.error;")
        cg_line("return (k_IntOutcome){{0}};")
    } else if name.len > 0 {
        cg_line("return {name};")
    } else {
        cg_line("return;")
    }
    cg_pop()
}

// A lock holds a separate handle until every exit has run its cleanup.
fun cg_lock(s: int) {
    e := cg_transfer(s)
    t := cg_type(e)
    if t == 0 || tc_kind(t) != TcTypeKind.Mutex {
        return
    }
    cg_open()
    temps := cg_temps(s)
    value := cg_expr(e)
    cg_flush()
    name := cg_fresh("lk")
    cg_line("{cp_type(t)} {name} = {cp_clone(t, &value)};")
    bind := kc_sc_statement(s, 5)
    local := bind != 0 ? cg_name(bind) : cg_fresh("in")
    enter, leave: string
    if kc_tc_type(t, 36) != 0 {
        guard := cg_fresh("guard")
        cg_line("k_RWGuard {guard};")
        leave = ", &{guard}"
        enter = "{leave}, {cg_bool(kc_sc_statement(s, 7) != 0)}"
    }
    cg_line("{cp_type(cg_elem(t))} *{local} = {cp_type(t)}_enter({name}, {cg_statement_location(s)}{enter});")
    if bind == 0 {
        cg_line("(void){local};")
    }
    scope := cg_scope(false)
    cg_cleanup("{cp_type(t)}_leave(&{name}{leave});")
    cg_block(s)
    cg_finish(scope, kc_codegen_block_exits(s))
    cg_end_scope(temps)
    cg_close()
}

