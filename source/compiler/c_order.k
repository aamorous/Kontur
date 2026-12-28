fun cg_indent(delta: int) {
    cg.indent += delta
    assert(cg.indent >= 0)
}

// A scope is addressed by depth. Allocate its action list lazily and reuse
// its capacity for subsequent statements at the same depth. Unwinding may
// open more scopes, so never keep a view of an action across cg_statement.
struct CgAction {
    statement, type_id: int
    on_error: bool
    text: string
}

struct CgScope {
    loop: bool
    items: list[CgAction]
}

cg_scopes: list[CgScope]
cg_depth: int
cg_scope_base: int
cg_loops: list[int]
cg_pending: list[string]
cg_pre_base: int

fun cg_at(index: int) -> int {
    assert(index >= 0 && index < cg_depth - cg_scope_base)
    return cg_scope_base + index + 1
}

fun cg_scope(loop: bool) -> int {
    if cg_scopes.len == cg_depth {
        cg_scopes.push(CgScope{loop: loop})
    } else {
        cg_scopes[cg_depth].loop = loop
    }
    cg_depth += 1
    return cg_depth
}

fun cg_pop() {
    assert(cg_depth > cg_scope_base)
    cg_depth -= 1
    cg_scopes[cg_depth].items.clear()
}

fun cg_own(scope, symbol: int) {
    assert(scope > cg_scope_base && scope <= cg_depth)
    cg_scopes[scope - 1].items.push(CgAction{type_id: cg_symbol_type(symbol), text: cg_name(symbol)})
}

fun cg_own_value(name: &string, type_id: int) {
    assert(cg_depth > cg_scope_base && type_id != 0)
    cg_scopes[cg_depth - 1].items.push(CgAction{type_id: type_id, text: name.clone()})
}

fun cg_cleanup(text: &string) {
    assert(cg_depth > cg_scope_base)
    cg_scopes[cg_depth - 1].items.push(CgAction{text: text.clone()})
}

fun cg_defer(statement: int, on_error: bool) {
    assert(cg_depth > cg_scope_base && statement != 0)
    cg_scopes[cg_depth - 1].items.push(CgAction{statement: statement, on_error: on_error})
}

fun cg_loop_stack(statement: int) {
    if statement != 0 {
        cg_loops.push(statement)
    } else {
        assert(cg_loops.len != 0)
        _ = cg_loops.pop()
    }
}

fun cg_pre(text: &string) {
    cg_pending.push(text.clone())
}

fun cg_entry(procedure: int) -> string = ci_entry(procedure)

fun cg_readable() -> bool = cp_flag(CpFlag.Readable) && !cg.frame

fun cg_join(parts: &list[string], separator: &string = ", ") -> string {
    out: string
    for i in 0..parts.len {
        if i != 0 {
            out.push(separator)
        }
        out.push(parts[i])
    }
    return out
}

fun cg_end_scope(scope: int) {
    cg_unwind(scope)
    cg_pop()
}

fun cg_int_argument(e: int, value: &string) -> string {
    if cp_flag(CpFlag.Readable) && tc_expr_kind(e) == ExprKind.Integer && cg_type(e) == builtins.int_id && kc_tc_expr(e, 13) == 0 {
        number := kc_tc_expr(e, 17)
        if number >= 0 && number <= 2147483647 {
            return "{number}"
        }
    }
    return value.clone()
}

fun cg_single(e, type_id: int) -> string {
    if !cg_readable() || cg_type(e) != type_id || kc_tc_expr(e, 53) != 0 || type_id == builtins.void_id {
        return cg_value(e, type_id)
    }
    saved := cg.sink
    cg.sink = e
    value := cg_value(e, type_id)
    cg.sink = saved
    return cg_int_argument(e, &value)
}

// Remove parentheses only when the matching closing parenthesis is last.
fun cg_condition(value: &string) -> string {
    if !cp_flag(CpFlag.Readable) || value.len < 2 || value[0] != 40 {
        return value.clone()
    }
    depth := 0
    quote := 0
    i := 0
    for i < value.len {
        c := int(value[i])
        if quote != 0 {
            if c == 92 {
                i += 1
            } else if c == quote {
                quote = 0
            }
        } else if c == 34 || c == 39 {
            quote = c
        } else if c == 40 {
            depth += 1
        } else if c == 41 {
            depth -= 1
            if depth == 0 {
                if i == value.len - 1 {
                    return value[1..i].clone()
                }
                break
            }
        }
        i += 1
    }
    return value.clone()
}

fun cg_plain(e: int) -> bool {
    return e != 0 && kc_tc_expr(e, 48) == 0 && kc_tc_expr(e, 55) == 0 && kc_tc_expr(e, 53) == 0 &&
    kc_tc_expr(e, 13) == 0 && kc_tc_expr(e, 50) == 0
}

fun cg_simple_read(e: int) -> bool {
    if !cg_plain(e) || tc_expr_kind(e) != ExprKind.Ident {
        return false
    }
    symbol := cg_symbol(e)
    if symbol == 0 || kc_tc_symbol(symbol, 24) != 0 {
        return false
    }
    kind := cg_symbol_kind(symbol)
    return kind == TcSymbolKind.Variable || kind == TcSymbolKind.Parameter
}

// A short-circuit operand may stay inline only when it has no prelude or drops.
fun cg_simple_condition(e: int) -> bool {
    if !cg_plain(e) {
        return false
    }
    switch tc_expr_kind(e) {
    case ExprKind.Integer, ExprKind.Boolean, ExprKind.Float:
        return true
    case ExprKind.Ident:
        return cg_simple_read(e) && (cg_type(e) == builtins.bool_id || tc_numeric(cg_type(e)))
    case ExprKind.Field:
        left := cg_left(e)
        t := cg_type(left)
        return kc_tc_expr(e, 26) == -1 && kc_tc_expr(e, 15) < 0 && cg_simple_read(left) &&
        (tc_kind(t) == TcTypeKind.List || tc_string(t))
    case ExprKind.Unary:
        return cg_op(e) == LexKind.Bang && cg_simple_condition(cg_left(e))
    case ExprKind.Binary:
        switch cg_op(e) {
        case LexKind.Lt, LexKind.Le, LexKind.Gt, LexKind.Ge, LexKind.Eq, LexKind.Ne, LexKind.AndAnd, LexKind.OrOr:
            return cg_simple_condition(cg_left(e)) && cg_simple_condition(cg_right(e))
        default:
            return false
        }
    default:
        return false
    }
}

fun cg_hoists(e: int) -> bool {
    if e == 0 {
        return false
    }
    if cg_list_terminal(e) {
        return true
    }
    switch tc_expr_kind(e) {
    case ExprKind.Catch, ExprKind.Fallback, ExprKind.OptionalField, ExprKind.Group, ExprKind.Switch:
        return true
    default:
        if cg_hoists(cg_left(e)) || cg_hoists(cg_right(e)) || cg_hoists(kc_tc_expr(e, 5)) {
            return true
        }
        for i in 0..cg_args(e) {
            if cg_hoists(cg_arg(e, i)) {
                return true
            }
        }
    }
    return false
}

fun cg_save(type_name, value: &string) -> string {
    name := cg_fresh("eval")
    cg_flush()
    space := cp_flag(CpFlag.Readable) && type_name.len > 0 && type_name[type_name.len - 1] == 42 ? "" : " "
    cg_line("{type_name}{space}{name} = {value};")
    return name
}

fun cg_sequence(type_name, value: &string, steps: *list[string]) -> string {
    name := cg_save(type_name, value)
    steps.push("(void){name}")
    return name
}

fun cg_local(e, type_id: int, name: &string, reference: bool = false) -> int {
    at := ast_expression_at(e)
    native_name := tc_native_text(name)
    symbol := ast_variable(native_name, at, type_id)
    kc_tc_symbol_set(symbol, 33, native_name)
    kc_tc_symbol_set(symbol, 34, reference ? 1 : 0)
    value := ast_expression(ExprKind.Ident, at, type_id)
    kc_tc_expr_set(value, 8, symbol)
    return value
}

fun cg_sequence_typed(e, type_id: int, steps: *list[string], own: bool) -> int {
    value := cg_single(e, type_id)
    name := cg_sequence(cp_type(type_id), &value, *steps)
    result := cg_local(e, type_id, &name)
    if own {
        cg_own_value(&name, type_id)
        kc_tc_expr_set(result, 55, 1)
    }
    return result
}

fun cg_sequence_expr(e: int, steps: *list[string]) -> int {
    if tc_expr_kind(e) == ExprKind.Unary && cg_op(e) == LexKind.Amp {
        // A builtin keeps &place in its tree with the type of the referent.
        place := cg_left(e)
        type_id := cg_type(place)
        pointer := cg_sequence("{cp_type(type_id)} *", cg_address(place), *steps)
        held := cg_local(place, type_id, &pointer, true)
        reference := cg_clone_expr(e)
        kc_tc_expr_set(reference, 3, held)
        return reference
    }
    return cg_sequence_typed(e, cg_type(e), *steps, false)
}

fun cg_slice_bound(e: int, steps: *list[string]) -> string {
    value := cg_expr(e)
    t := cg_type(e)
    if tc_integer(t) && !cg_signed(t) && cg_bits(t) == 64 {
        value = "k_slice_bound_u({value}, {cg_where(e)})"
    }
    return cg_sequence("k_int", &value, *steps)
}

fun cg_index_base(base, index: int) -> int {
    if cg.constant || !kc_expression_has_effect(index) {
        return base
    }
    t := cg_type(base)
    if tc_kind(t) == TcTypeKind.Pointer {
        steps: list[string]
        return cg_sequence_expr(base, *steps)
    }
    // Evaluate the selected row before an index call that can mutate its index.
    if tc_string(t) {
        name := cg_save("k_str", cg_view(base))
        return cg_local(base, builtins.text_view, &name)
    }
    name := cg_save("{cp_type(t)} *", cg_address_temp(base))
    return cg_local(base, t, &name, true)
}

