fun cg_unwind_scopes() {
    count := cg_scope_count()
    for count > 0 {
        count -= 1
        cg_unwind(cg_at(count))
    }
}

fun cg_unwind_all(error: &string) {
    saved := cg.ret_error
    cg.ret_error = tc_native_text(error)
    cg_unwind_scopes()
    cg.ret_error = saved
}

fun cg_part(t, i: int) -> string {
    if tc_kind(t) == TcTypeKind.Option {
        return i == 0 ? "value" : "ok"
    }
    return "_{i}"
}

struct CgFallible {
    missing: string
    value: string
    cleanup: string
    drop_error: bool
}

fun cg_fallible(e: int) -> CgFallible {
    t := cg_type(e)
    value := cg_single(e, t)
    cg_flush()
    r := cg_fresh("r")
    cg_line("{cp_type(t)} {r} = {value};")
    result: CgFallible
    result.drop_error = true
    switch tc_kind(t) {
    case TcTypeKind.Option:
        result.missing = "!{r}.ok"
        result.value = "{r}.value"
        result.drop_error = false
    case TcTypeKind.Result:
        result.missing = "!{r}.ok"
        if cg_elem(t) != builtins.void_id {
            result.value = "{r}.data.value"
        }
        error_type := kc_tc_type(t, 2)
        if kc_tc_type(error_type, 12) != 0 {
            result.cleanup = "{cp_drop(error_type)}(&{r}.data.error);"
        }
    case TcTypeKind.Error:
        result.missing = "{r}.set"
        result.cleanup = "{cp_drop(t)}(&{r});"
    default:
        err := "{r}.{cg_part(t, 1)}"
        error_type := cg_field_type(t, 1)
        result.missing = (error_type == builtins.error_id ? "{err}.set" : "{err}.tag != 0").clone()
        result.value = "{r}.{cg_part(t, 0)}"
        payload := cg_field_type(t, 0)
        if kc_tc_type(error_type, 12) != 0 {
            result.cleanup = "{cp_drop(error_type)}(&{err});"
        }
        if kc_tc_type(payload, 12) != 0 {
            result.cleanup.push(" {cp_drop(payload)}(&{result.value});")
        }
    }
    return result
}

fun cg_get_view(e: int, call: &string) -> string {
    t := cg_type(e)
    if tc_kind(t) == TcTypeKind.Option {
        if cg_elem(t) == builtins.text_view {
            name := cg_fresh("g")
            cg_pre("{cp_option(builtins.string_id)} {name};")
            return "({name} = {call}, ({cp_type(t)}){{k_String_view({name}.value), {name}.ok}})"
        }
        if kc_tc_type(t, 12) != 0 && tc_auto_copy(t) {
            cg_log(e, (kc_english() ? "get returns an independent value while the container retains its element" : "get возвращает независимое значение; контейнер сохраняет свой элемент"))
            return cp_clone(t, call)
        }
    }
    return call.clone()
}

fun cg_get_ref(e: int, cast_index: bool = true) -> string {
    kind := tc_call_kind(e)
    recv := cg_left(cg_left(e))
    t := cg_type(recv)
    ordered := kind == CallKind.UnionGet ? recv : cg_index_base(recv, cg_arg(e, 0))
    pointer := cg_address(ordered)
    key: string
    switch kind {
    case CallKind.UnionGet:
        key = "{kc_tc_expr(e, 26)}"
    case CallKind.MapGet:
        key = cg_value(cg_arg(e, 0), kc_typecheck_map_key_argument(t))
    case CallKind.ListGet:
        key = cg_expr(cg_arg(e, 0))
        if cast_index {
            key = "(k_int)({key})"
        }
    default:
        key = cg_expr(cg_arg(e, 0))
    }
    cg_flush()
    return "{cp_type(t)}_ref({pointer}, {key})"
}

fun cg_optional_root(left: int) -> string {
    optional := cg_type(left)
    st := cg_elem(optional)
    base := cg_fresh("o")
    if tc_expr_kind(left) == ExprKind.Call && tc_get_call(tc_call_kind(left)) {
        access := cg_get_ref(left)
        cg_line("{cp_type(st)} *{base} = {access};")
    } else {
        value := cg_address_temp(left)
        cg_flush()
        pointer := cg_fresh("o")
        cg_line("{cp_type(optional)} *{pointer} = {value};")
        cg_line("{cp_type(st)} *{base} = {pointer}->ok ? &{pointer}->value : 0;")
    }
    return base
}

fun cg_propagate_result(call: int) -> string {
    source := cg_type(call)
    target := kc_tc_proc(cg.procedure, 1)
    scalar := tc_expr_kind(call) == ExprKind.Call && tc_call_kind(call) == CallKind.Proc && kc_tc_expr(call, 48) == 0 &&
    kc_tc_expr(call, 53) == 0 && kc_cp_scalar(kc_tc_expr(call, 7))
    shared := cg.scalar_result
    r, failure, success: string
    if scalar {
        slot := shared ? "*k_out_error" : cg_fresh("call_error")
        if !shared {
            cg_line("k_String {slot} = {{0}};")
        }
        error_out := shared ? "k_out_error" : "&{slot}"
        value := cg_proc_call(call, error_out)
        cg_flush()
        r = cg_fresh("result")
        cg_line("k_IntOutcome {r} = {value};")
        failure = slot
        success = "(({cp_type(cg_elem(source))}){r}.value)"
    } else {
        value := cg_single(call, source)
        cg_flush()
        r = cg_fresh("result")
        cg_line("{cp_type(source)} {r} = {value};")
        failure = "{r}.data.error"
        success = "{r}.data.value"
    }
    cg_line("if (!{r}.ok) {{")
    cg_indent(1)
    out := cg_fresh("failure")
    if target == source && !scalar {
        out = r
    } else if !(scalar && shared) {
        // Scalar entries can pass the caller's error slot through unchanged.
        err := cg_local(call, kc_tc_type(source, 2), &failure)
        value := cg_value(err, kc_tc_type(target, 2))
        cg_flush()
        cg_line("{cp_type(target)} {out} = ({cp_type(target)}){{.ok = false, .data.error = {value}}};")
    }
    cg_unwind_all("true")
    if shared {
        if !scalar {
            cg_line("*k_out_error = {out}.data.error;")
        }
        cg_line("return (k_IntOutcome){{0}};")
    } else {
        cg_line("return {out};")
    }
    cg_indent(-1)
    cg_line("}}")
    return cg_hoisted(&success, cg_elem(source))
}

fun cg_propagate_error(e: int) -> string {
    t := cg_type(cg_left(e))
    value := cg_single(cg_left(e), t)
    cg_flush()
    r := cg_fresh("r")
    cg_line("{cp_type(t)} {r} = {value};")
    count := kc_tc_type(t, 23)
    err := t == builtins.error_id ? r : "{r}.{cg_part(t, count - 1)}"
    condition := kc_result_error_type(t) == builtins.error_id ? "{err}.set" : "{err}.tag != 0"
    cg_line("if ({condition}) {{")
    cg_indent(1)
    _ = cg_scope(false)
    if t != builtins.error_id {
        for i in 0..count - 1 {
            field := cg_field_type(t, i)
            if kc_tc_type(field, 12) != 0 {
                cg_line("{cp_drop(field)}(&{r}.{cg_part(t, i)});")
            }
        }
    }
    target := kc_tc_proc(cg.procedure, 1)
    ret: string
    if target == builtins.error_id {
        ret = err.clone()
    } else {
        parts: list[string]
        for i in 0..kc_tc_type(target, 23) - 1 {
            parts.push(cg_default(cg_field_type(target, i)))
        }
        parts.push(err.clone())
        ret = "({cp_type(target)}){{{cg_join(&parts)}}}"
    }
    context := kc_sc_extra_expr(e, 3)
    if context != 0 {
        text := cg_view(context)
        cg_flush()
        cg_line("{err} = k_error_wrap({err}, {text});")
    }
    rv := cg_fresh("r")
    cg_line("{cp_type(target)} {rv} = {ret};")
    cg_unwind_all("1")
    cg_line("return {rv};")
    cg_pop()
    cg_indent(-1)
    cg_line("}}")
    if t == builtins.error_id {
        return "((void)0)"
    }
    return cg_hoisted("{r}.{cg_part(t, 0)}", cg_type(e))
}

fun cg_caught(e: int) -> string {
    left := cg_left(e)
    if kc_sc_extra_expr(e, 1) != 0 {
        if tc_kind(cg_type(left)) == TcTypeKind.Result {
            return cg_propagate_result(left)
        }
        return cg_propagate_error(e)
    }
    attempt := cg_fallible(left)
    cg_line("if ({attempt.missing}) {{")
    cg_indent(1)
    if attempt.drop_error {
        cg_line(attempt.cleanup)
    }
    scope := cg_scope(false)
    block := kc_tc_expr(e, 16)
    cg_statements(block)
    if !kc_codegen_block_exits(block) {
        cg_unwind(scope)
    }
    cg_pop()
    cg_indent(-1)
    cg_line("}}")
    if attempt.value.len == 0 {
        return "((void)0)"
    }
    return cg_hoisted(attempt.value, cg_type(e))
}

fun cg_fallback(e: int) -> string {
    attempt := cg_fallible(cg_left(e))
    t := cg_type(e)
    result: string
    if t != builtins.void_id {
        result = cg_fresh("v")
        cg_line("{cp_type(t)} {result};")
    }
    cg_line("if (!({attempt.missing})) {{")
    if result.len > 0 {
        cg_line("\t{result} = {attempt.value};")
    }
    cg_line("}} else {{")
    cg_indent(1)
    if attempt.drop_error {
        cg_line(attempt.cleanup)
    }
    branch := cg_scope(false)
    alternative := cg_value(cg_right(e), t)
    cg_flush()
    if result.len > 0 {
        cg_line("{result} = {alternative};")
    } else {
        cg_line("{alternative};")
    }
    cg_end_scope(branch)
    cg_indent(-1)
    cg_line("}}")
    return cg_hoisted(&result, t)
}
