fun vf_read_argument(context: *VrBody, expression: int) -> VrOrigin {
    if tc_expr_kind(expression) != ExprKind.Literal {
        return vf_expression(*context, expression)
    }
    result := vf_static()
    for index in 0..kc_tc_expr(expression, 12) {
        vf_join(*result, vf_read_argument(*context, kc_tc_item(0, expression, index)))
    }
    return result
}

fun vf_result_constructor(context: *VrBody, expression: int) -> bool {
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Call {
        return false
    }
    left := kc_tc_expr(expression, 3)
    if left == 0 || tc_expr_kind(left) != ExprKind.Ident || tc_text(1, left).len != 0 {
        return false
    }
    name := tc_text(0, left)
    return (name == "ok" || name == "fail") && vf_callees(*context, expression).len == 0
}

fun vf_expression_part(context: *VrBody, expression, part: int) -> VrOrigin {
    if expression != 0 && tc_expr_kind(expression) == ExprKind.Switch {
        result: VrOrigin
        block := kc_tc_expr(expression, 16)
        for index in 0..kc_sc_statement(block, 19) {
            vf_join(*result, vf_expression_part(*context, kc_switch_arm(block, kc_sc_item(2, block, index)), part))
        }
        return result
    }
    if vf_result_constructor(*context, expression) {
        procedure := context.procedure
        node := kc_ob_read(2, procedure, 8) == 1 ? kc_ob_item(4, procedure, 0) : 0
        for node != 0 && vn_name(node) == "?" && kc_vn_node(node, 3) != 0 {
            node = kc_vn_child(node, 0)
        }
        failure := tc_text(0, kc_tc_expr(expression, 3)) == "fail"
        payload := node != 0 && vn_name(node) == "or" && kc_vn_node(node, 3) == 2 ? kc_vn_child(node, failure ? 1 : 0) : 0
        arguments := expression
        count := kc_tc_expr(arguments, 12)
        if !failure && payload != 0 && vn_name(payload) == "," && count == 1 {
            literal := kc_tc_item(0, arguments, 0)
            if tc_expr_kind(literal) == ExprKind.Literal && kc_vf_expr(literal, 0) == 0 {
                positional := true
                for index in 0..kc_vf_expr(literal, 1) {
                    positional = positional && tc_text(18, literal, index).len == 0
                }
                if positional {
                    arguments = literal
                    count = kc_tc_expr(literal, 12)
                }
            }
        }
        if (failure && !kc_view_declared(payload)) || count == 0 {
            return vf_static()
        }
        tuple := payload != 0 && vn_name(payload) == "," && kc_vn_node(payload, 3) == count
        if part >= 0 && part < count && !tuple {
            return vf_expression(*context, kc_tc_item(0, arguments, part))
        }
        result := vf_static()
        for index in 0..count {
            if !tuple || kc_view_declared(kc_vn_child(payload, index)) {
                vf_join(*result, vf_expression(*context, kc_tc_item(0, arguments, index)))
            }
        }
        return result
    }
    if expression != 0 {
        kind := tc_expr_kind(expression)
        if kind == ExprKind.Call {
            return vf_call_part(*context, expression, part)
        }
        if kind == ExprKind.Catch {
            return vf_expression_part(*context, kc_tc_expr(expression, 3), part)
        }
        if kind == ExprKind.Fallback || kind == ExprKind.Conditional {
            result := vf_expression_part(*context, kc_tc_expr(expression, 3), part)
            vf_join(*result, vf_expression_part(*context, kc_tc_expr(expression, 4), part))
            return result
        }
    }
    return vf_expression(*context, expression)
}

// Traverse direct aliases on an explicit stack. A projected expression can
// enter this walk again, so only cache complete results for this output slot.
// A back edge can hide an outer source. Never reuse such a partial answer.
fun vf_local_origin(context: *VrBody, root, identifier: int) -> VrOrigin {
    result := vf_static()
    if context.locals[root].finding_origin {
        context.cycles += 1
        return result
    }
    if context.locals[root].resolved == context.round {
        vf_join(*result, &context.locals[root].origin)
        return result
    }
    cycles := context.cycles
    context.search += 1
    search := context.search
    pending: list[VrFrame]
    frame := VrFrame{local: root, identifier: identifier}
    context.locals[root].finding_origin = true
    for {
        local := frame.local
        count := context.locals[local].values.len
        if frame.next == count {
            context.locals[local].finding_origin = false
            context.locals[local].traced = search
            frame = pending.pop() or break
            continue
        }
        source := context.locals[local].values[frame.next]
        frame.next += 1
        value := source.expression
        if value == 0 {
            name := tc_text(0, frame.identifier)
            vf_join(*result, vf_own((kc_english() ? "{name} is a string owned by the function" : "{name} — своя строка процедуры"), kc_sc_position(0, frame.identifier)))
            frame.next = count
            continue
        }
        if tc_expr_kind(value) == ExprKind.Ident && tc_text(1, value).len == 0 {
            alias := vf_local(context, kc_vn_expr_text(value, 0))
            if alias >= 0 {
                if context.locals[alias].finding_origin {
                    context.cycles += 1
                } else if context.locals[alias].traced != search {
                    context.locals[alias].finding_origin = true
                    pending.push(frame)
                    frame = VrFrame{local: alias, identifier: value}
                }
                continue
            }
        }
        vf_join(*result, vf_expression_part(*context, value, source.part))
    }
    if cycles == context.cycles && (result.kind & 4) == 0 {
        context.locals[root].resolved = context.round
        context.locals[root].origin = VrOrigin{kind: result.kind, bits: result.bits, paths: result.paths.clone()}
    }
    return result
}

fun vf_expression(context: *VrBody, expression: int) -> VrOrigin {
    result := vf_static()
    if expression == 0 {
        return result
    }
    kind := tc_expr_kind(expression)
    left := kc_tc_expr(expression, 3)
    position := kc_sc_position(0, expression)
    reflect_field := builtins.reflect_field
    if kind == ExprKind.Field && left != 0 && kc_tc_expr(left, 2) == reflect_field && reflect_field != 0 {
        return result
    }
    switch kind {
    case ExprKind.String:
        text := tc_text(2, expression)
        for byte in &text {
            if byte == 123 {
                return vf_own((kc_english() ? "an interpolated string is a new value" : "строка с {{x} — новая"), position)
            }
        }
        return result
    case ExprKind.None:
        return result
    case ExprKind.Literal:
        return kc_tc_expr(expression, 12) == 0 && kc_vf_expr(expression, 0) == 0 ? result : vf_own((kc_english() ? "a new list" : "новый список"), position)
    case ExprKind.Ident:
        name := tc_text(0, expression)
        qualified := tc_text(1, expression)
        if qualified.len != 0 {
            return vf_own("{qualified}.{name}", position)
        }
        key := kc_vn_expr_text(expression, 0)
        local := vf_local(context, key)
        if local >= 0 {
            return vf_local_origin(*context, local, expression)
        }
        procedure := context.procedure
        count := kc_tc_proc(procedure, 6)
        if count > 64 {
            count = 64
        }
        for index in 0..count {
            if !kc_bf_text_equal(kc_vf_param(procedure, index, 1), key) {
                continue
            }
            type_id := kc_tc_parameter(procedure, index, 0)
            if type_id == 0 {
                type_id = vf_named_type(*context, kc_vf_param(procedure, index, 0))
            }
            if kc_tc_parameter(procedure, index, 1) == 2 && !kc_contains_view(type_id) {
                return vf_own((kc_english() ? "{name} was passed by value and is released on return" : "{name} передан по значению: он освободится при выходе"), position)
            }
            parameter := VrOrigin{kind: 2, bits: u64(1) << u64(index)}
            parameter.paths.push(tc_native_text("{index}:"))
            return parameter
        }
        return vf_own((kc_english() ? "{name} is not a parameter" : "{name} — не параметр"), position)
    case ExprKind.Index, ExprKind.Field, ExprKind.OptionalField:
        origin := vf_expression(*context, left)
        if (origin.kind & 4) != 0 {
            return vf_own_handle(origin.reason, origin.position)
        }
        if kind == ExprKind.Index {
            right := kc_tc_expr(expression, 4)
            return right != 0 && tc_expr_kind(right) == ExprKind.Range ? origin : vf_step(&origin, "[]")
        }
        return vf_step(&origin, tc_text(0, expression))
    case ExprKind.Switch:
        block := kc_tc_expr(expression, 16)
        for index in 0..kc_sc_statement(block, 19) {
            value := kc_switch_arm(block, kc_sc_item(2, block, index))
            if value != 0 {
                vf_join(*result, vf_expression(*context, value))
            }
        }
        return result
    case ExprKind.Conditional, ExprKind.Fallback:
        vf_join(*result, vf_expression(*context, left))
        vf_join(*result, vf_expression(*context, kc_tc_expr(expression, 4)))
        return result
    case ExprKind.Catch, ExprKind.Unbox:
        return vf_expression(*context, left)
    case ExprKind.Unary:
        return LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp ? vf_expression(*context, left) : vf_own((kc_english() ? "a new string" : "новая строка"), position)
    case ExprKind.Call:
        if vf_result_constructor(*context, expression) {
            return vf_expression_part(*context, expression, -1)
        }
        if left != 0 && tc_expr_kind(left) == ExprKind.Field && tc_text(0, left) == "clone" && kc_tc_expr(expression, 12) == 0 {
            return vf_own((kc_english() ? "a copy (.clone())" : "копия (.clone())"), position)
        }
        return vf_call_part(*context, expression, -1)
    default:
        return vf_own((kc_english() ? "a new string" : "новая строка"), position)
    }
}

