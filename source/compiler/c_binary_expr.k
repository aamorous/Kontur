fun cg_comparison(op: LexKind, value: &string) -> string {
    if op == LexKind.Ne {
        return "(!{value})"
    }
    return value.clone()
}

fun cg_matrix(t: int) -> bool = kc_tc_type(t, 4) != 0 || kc_tc_type(t, 6) != 0

fun cg_arithmetic(e: int, op: LexKind, left, right: int) -> string {
    a := cg_expr(left)
    b := cg_expr(right)
    x := cg_type(left)
    y := cg_type(right)
    equality := op == LexKind.Eq || op == LexKind.Ne
    if kc_tc_expr(e, 30) != 0 {
        return "({a} {cg_operator(op)} ({b}))"
    }
    if tc_kind(x) == TcTypeKind.Handle {
        return cg_comparison(op, "k_handle_eq({a}, {b})")
    }
    if tc_kind(x) == TcTypeKind.Set {
        if tc_kind(y) != TcTypeKind.Set {
            b = "((u64)1 << {b})"
        }
        if op == LexKind.Plus || op == LexKind.Pipe {
            return "({a} | {b})"
        }
        if op == LexKind.Minus {
            return "({a} & ~{b})"
        }
        return "({a} {cg_operator(op)} {b})"
    }
    if kc_tc_type(x, 5) != 0 || kc_tc_type(y, 5) != 0 {
        vector := cp_type(kc_tc_type(x, 5) != 0 ? x : y)
        if kc_tc_type(x, 5) == 0 {
            a = "{vector}_splat({a})"
        }
        if kc_tc_type(y, 5) == 0 {
            b = "{vector}_splat({b})"
        }
        return "{vector}_{cg_operation(op)}({a}, {b}, {cg_where(e)})"
    }
    if cg_matrix(x) || cg_matrix(y) {
        matrix := cp_type(cg_matrix(x) ? x : y)
        if equality {
            prefix := op == LexKind.Ne ? "!" : ""
            return "({prefix}{matrix}_eq({a}, {b}))"
        }
        if op == LexKind.Plus || op == LexKind.Minus {
            return "{matrix}_{cg_operation(op)}({a}, {b})"
        }
        if op == LexKind.Slash {
            return "{matrix}_divs({a}, {b})"
        }
        if x == builtins.f32_id {
            return "{matrix}_scale({b}, {a})"
        }
        if y == builtins.f32_id {
            return "{matrix}_scale({a}, {b})"
        }
        operation := kc_tc_type(y, 3) != 0 ? "mulv" : "mul"
        return "{matrix}_{operation}({a}, {b})"
    }
    if kc_tc_type(x, 3) != 0 || kc_tc_type(y, 3) != 0 {
        vector := cp_type(kc_tc_type(x, 3) != 0 ? x : y)
        if equality {
            prefix := op == LexKind.Ne ? "!" : ""
            return "({prefix}{vector}_eq({a}, {b}))"
        }
        if kc_tc_type(y, 3) == 0 {
            operation := op == LexKind.Star ? "scale" : "divs"
            return "{vector}_{operation}({a}, {b})"
        }
        if kc_tc_type(x, 3) == 0 {
            return "{vector}_scale({b}, {a})"
        }
        return "{vector}_{cg_operation(op)}({a}, {b})"
    }
    if equality && kc_tc_type(ti_unview(x), 32) != 0 {
        return cg_comparison(op, cp_value_equal(x, &a, &b))
    }
    if equality && (tc_kind(x) == TcTypeKind.Struct || tc_kind(x) == TcTypeKind.Union) {
        return cg_comparison(op, cp_plain_equal(x, &a, &b))
    }
    if tc_string(x) && tc_string(y) {
        if x == builtins.string_id {
            a = "k_String_view({a})"
        }
        if y == builtins.string_id {
            b = "k_String_view({b})"
        }
        if equality {
            return cg_comparison(op, "k_str_eq({a}, {b})")
        }
        return "(k_str_cmp({a}, {b}) {cg_operator(op)} 0)"
    }
    t := cg_type(e)
    if cp_flag(CpFlag.Readable) && !cg.constant && x == builtins.int_id && y == builtins.int_id &&
    (t == builtins.bool_id || op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Star ||
        op == LexKind.Percent || op == LexKind.Slash) {
        a = cg_int_argument(left, &a)
        b = cg_int_argument(right, &b)
    }
    if tc_integer(t) {
        integer := cg_int_operation(op, t, &a, &b, cg_position(e))
        if integer.len > 0 {
            return integer
        }
    }
    return "({a} {cg_operator(op)} {b})"
}

fun cg_binary(e: int) -> string {
    op := cg_op(e)
    left := cg_left(e)
    right := cg_right(e)
    lazy := op == LexKind.AndAnd || op == LexKind.OrOr
    readable := cp_flag(CpFlag.Readable)
    constant := cg.constant
    if !constant && lazy && !(cg_readable() && cg_simple_condition(e)) {
        a := readable ? cg_single(left, builtins.bool_id) : cg_expr(left)
        cg_flush()
        result := cg_fresh("lazy")
        prefix := op == LexKind.OrOr ? "!" : ""
        cg_line("bool {result} = {a};")
        cg_line("if ({prefix}{result}) {{")
        cg_indent(1)
        branch := cg_scope(false)
        b := readable ? cg_single(right, builtins.bool_id) : cg_expr(right)
        cg_flush()
        cg_line("{result} = {b};")
        cg_end_scope(branch)
        cg_indent(-1)
        cg_line("}}")
        return result
    }
    if (op == LexKind.Slash || op == LexKind.Percent) && cg_loop_div32(e) {
        a := cg_expr(left)
        if kc_expression_has_effect(left) {
            a = cg_save(cp_type(cg_type(left)), &a)
        }
        b := cg_expr(right)
        modulo := op == LexKind.Percent ? "true" : "false"
        return "(({cp_type(cg_type(e))})k_loop_div32((u32)({a}), (u64)({b}), {modulo}, {cg_where(e)}))"
    }
    if tc_nilish(left) || tc_nilish(right) {
        literal := tc_nilish(left) ? left : right
        other := literal == left ? right : left
        value := cg_expr(other)
        has := tc_expr_kind(literal) == ExprKind.None ? "({value}).ok" :
        tc_kind(cg_type(other)) == TcTypeKind.Union ? "(({value}).tag != 0)" : "({value}).set"
        if op == LexKind.Eq {
            return "(!{has})"
        }
        return has.clone()
    }
    if !constant && !lazy && (kc_expression_has_effect(left) || kc_expression_has_effect(right)) {
        // C makes no ordering guarantee for ordinary binary operands.
        steps: list[string]
        ordered := cg_clone_expr(e)
        if !cg_readable() || tc_expr_kind(left) != ExprKind.Integer {
            kc_tc_expr_set(ordered, 3, cg_sequence_expr(left, *steps))
        }
        if !cg_readable() || tc_expr_kind(right) != ExprKind.Integer {
            kc_tc_expr_set(ordered, 4, cg_sequence_expr(right, *steps))
        }
        value := cg_binary(ordered)
        if cg_readable() {
            return value
        }
        return "({cg_join(&steps)}, {value})"
    }
    if op == LexKind.KwIn {
        set_value := cg_expr(right)
        bit := cg_expr(left)
        return "((((u64)({set_value})) >> ({bit}) & 1) != 0)"
    }
    return cg_arithmetic(e, op, left, right)
}

fun cg_move(type_id: int) -> string {
    kind := tc_kind(type_id)
    if type_id == builtins.string_id || type_id == builtins.error_id || kc_tc_type(type_id, 29) != 0 ||
    kind == TcTypeKind.List || kind == TcTypeKind.Map {
        return "{cp_type(type_id)}_take"
    }
    return "{cp_type(type_id)}_move"
}

fun cg_ident(e: int) -> string {
    t := cg_type(e)
    variant := kc_tc_expr(e, 15)
    if variant >= 0 && tc_kind(t) == TcTypeKind.Enum {
        return "{cp_type(t)}_{cp_name(CpName.Variant, t, variant)}"
    }
    symbol := cg_symbol(e)
    if symbol == 0 {
        return "0"
    }
    switch cg_symbol_kind(symbol) {
    case TcSymbolKind.Procedure:
        callee := kc_tc_expr(e, 7)
        return callee != 0 ? cg_entry(callee) : "0"
    case TcSymbolKind.Constant:
        return cp_name(CpName.Symbol, symbol)
    case TcSymbolKind.Variable, TcSymbolKind.Parameter, TcSymbolKind.Global:
        if kc_tc_symbol(symbol, 24) != 0 {
            return cg_soa_element(symbol)
        }
        name := cp_name(CpName.Symbol, symbol)
        if kc_tc_expr(e, 55) != 0 {
            return "{cg_move(t)}(&{name})"
        }
        if kc_task_symbol(symbol, 1) != 0 {
            return "(*{name})"
        }
        return name
    default:
        return "0"
    }
}

fun cg_simd(e, source_type: int) -> string {
    source := cg_clone_expr(e)
    kc_tc_expr_set(source, 2, source_type)
    kc_tc_expr_set(source, 13, 0)
    kc_tc_expr_set(source, 48, 0)
    part := cg_raw(source)
    t := cg_type(e)
    if tc_numeric(source_type) {
        if cg.constant {
            lanes: string
            for i in 0..kc_tc_type(t, 8) {
                if i != 0 {
                    lanes.push(", ")
                }
                lanes.push(part)
            }
            return "(({cp_type(t)}){{{{{lanes}}}}})"
        }
        return "{cp_type(t)}_splat({part})"
    }
    name := cg_fresh("simd_load")
    cg_pre("{cp_type(source_type)} {name};")
    return "({name} = {part}, {cp_type(t)}_load({name}.data, {name}.len, {cg_where(e)}))"
}

fun cg_raw(e: int) -> string {
    source := kc_tc_expr(e, 13)
    if source != 0 {
        return cg_simd(e, source)
    }
    t := cg_type(e)
    switch tc_expr_kind(e) {
    case ExprKind.Integer:
        return cg_integer(kc_tc_expr(e, 17), t)
    case ExprKind.Float:
        return cg_float(e, t)
    case ExprKind.String:
        literal := cg_literal_string(e)
        if t == builtins.string_id {
            return "k_String_lit({literal})"
        }
        return literal
    case ExprKind.Boolean:
        return kc_tc_expr(e, 31) != 0 ? "true" : "false"
    case ExprKind.Ident:
        return cg_ident(e)
    case ExprKind.Unary:
        return cg_unary(e)
    case ExprKind.Binary:
        return cg_binary(e)
    case ExprKind.Switch:
        return cg_selection(e, t)
    case ExprKind.Conditional:
        return cg_choice(e, t)
    case ExprKind.Call:
        return cg_invocation(e)
    case ExprKind.Field:
        return cg_field(e)
    case ExprKind.Index:
        return cg_index(e)
    case ExprKind.Literal:
        return cg_literal(e, t)
    case ExprKind.Variadic:
        return cg_variadic(e, t)
    case ExprKind.None:
        return "(({cp_type(t)}){{0}})"
    case ExprKind.Nil:
        name := t != 0 ? cp_type(t) : "k_Error"
        return "(({name}){{0}})"
    case ExprKind.Catch:
        return cg_caught(e)
    case ExprKind.Cast:
        return "(({cp_type(t)})(uint{cg_bits(t)}_t)({cg_expr(cg_left(e))}))"
    case ExprKind.OptionalField:
        return cg_optional_field(e, t)
    case ExprKind.Unbox:
        return cg_unbox(e)
    case ExprKind.Procedure:
        return cp_name(CpName.Procedure, kc_tc_expr(e, 7))
    case ExprKind.Group:
        return cg_group(e, t)
    case ExprKind.Fallback:
        return cg_fallback(e)
    case ExprKind.Range:
        return "0"
    }
}

