@safe extern fun kc_gc_instantiate(procedure, bindings, origin: int) -> int

@safe extern fun kc_gc_argument(procedure, index: int) -> int

@safe extern fun kc_gc_note_at(procedure: int)

fun tc_context_signature_mode(mode, type_id: int) -> int {
    kind := tc_kind(type_id)
    if mode == 0 && type_id != 0 && (kind == TcTypeKind.Bool || kind == TcTypeKind.Int || kind == TcTypeKind.Float || kind == TcTypeKind.Enum || kind == TcTypeKind.Pointer || kind == TcTypeKind.Procedure || kind == TcTypeKind.Handle || kind == TcTypeKind.Set) {
        return 2
    }
    return mode
}

fun kc_typecheck_bind_generic_result(expression, procedure, bindings: int) -> bool {
    expected := kc_tc_expr(expression, 22)
    payload := kc_tc_expr(expression, 23)
    if (expected == 0 && payload == 0) || kc_ts_proc(procedure, 3, 0) != 1 || kc_gu_bindings(bindings, 3, 0, 0) == kc_tc_proc(procedure, 0) {
        return true
    }
    pattern := kc_ts_proc(procedure, 9, 0)
    name := tr_name(pattern)
    if expected == 0 && (name == "or" || name == "?") && kc_tr_node(pattern, 3, 0) != 0 {
        pattern = kc_tr_node(pattern, 5, 0)
        expected = payload
    }
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    if expected == 0 || !tc_mentions(pattern, &parameters) {
        return true
    }
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    matched := tc_unify(pattern, expected, &parameters, bindings)
    tc_generic_restore(saved)
    if !matched {
        tc_error(expression, (kc_english() ? "{tc_text(6, procedure)}: result does not match the expected {tc_name(expected)}" : "{tc_text(6, procedure)}: результат не соответствует ожидаемому {tc_name(expected)}"))
    }
    return matched
}

fun kc_typecheck_context_instance(procedure, wanted, origin: int) -> int {
    if wanted == 0 || tc_kind(wanted) != TcTypeKind.Procedure {
        return 0
    }
    signature := kc_tc_type(wanted, 15)
    count := kc_tc_proc(procedure, 6)
    if count != kc_tc_proc(signature, 6) {
        return 0
    }
    bindings := kc_gu_bindings(0, 0, 0, 0)
    saved := tc_generic_enter(kc_tc_proc(procedure, 4))
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    matched := true
    for index in 0..count {
        if !matched {
            break
        }
        actual := kc_gu_parameter(signature, index)
        type_id := kc_tr_parameter(actual, 1)
        expected_mode := tc_context_signature_mode(kc_tc_parameter(procedure, index, 1), type_id)
        if kc_tc_parameter(procedure, index, 2) != kc_tc_parameter(signature, index, 2) || expected_mode != tc_signature_mode(actual) {
            matched = false
        } else {
            matched = tc_unify(kc_gu_proc_pattern(procedure, index), type_id, &parameters, bindings)
        }
    }
    result := kc_tc_proc(signature, 1)
    outputs := kc_ts_proc(procedure, 3, 0)
    if matched && outputs == 1 {
        matched = tc_unify(kc_ts_proc(procedure, 9, 0), result, &parameters, bindings)
    } else if matched && outputs == 0 {
        matched = result == builtins.void_id
    } else if matched {
        matched = tc_kind(result) == TcTypeKind.Tuple && kc_tc_type(result, 23) == outputs
        for index in 0..outputs {
            if !matched {
                break
            }
            matched = tc_unify(kc_ts_proc(procedure, 9, index), kc_tc_field(result, index, 0), &parameters, bindings)
        }
    }
    for parameter in &parameters {
        if !matched {
            break
        }
        matched = kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0) != 0
    }
    name := tc_native_text(tc_text(6, procedure))
    for parameter in &parameters {
        if !matched {
            break
        }
        matched = tc_type_has(parameter, kc_gu_bindings(bindings, 1, kc_tr_constraint(parameter, 1), 0), name, origin)
    }
    instance := matched ? kc_gc_instantiate(procedure, bindings, origin) : 0
    tc_generic_restore(saved)
    if instance == 0 {
        return 0
    }
    actual := kc_ti_signature(instance, -1)
    return actual == wanted || (kc_tc_type(wanted, 10) != 0 && tc_proc_compatible(actual, wanted)) ? instance : 0
}

export fun kc_typecheck_instance_note(procedure: int) -> int {
    kc_gc_note_at(procedure)
    text := "{tc_text(6, procedure)}["
    template := kc_call_proc(procedure, 0, 0)
    parameters := tc_generic_parameters(kc_gu_proc_parameters(template))
    for index in 0..parameters.len {
        if index != 0 {
            text.push(", ")
        }
        text.push("{tr_text(kc_tr_constraint(parameters[index], 1))} = {tc_name(kc_gc_argument(procedure, index))}")
    }
    text.push("]")
    return tc_native_text(&text)
}
