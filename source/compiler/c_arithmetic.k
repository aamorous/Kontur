fun cg_operator(op: LexKind) -> string {
    switch op {
    case LexKind.Plus, LexKind.PlusWrap:
        return "+"
    case LexKind.Minus, LexKind.MinusWrap:
        return "-"
    case LexKind.Star, LexKind.StarWrap:
        return "*"
    case LexKind.Slash:
        return "/"
    case LexKind.Percent:
        return "%"
    case LexKind.Amp:
        return "&"
    case LexKind.Pipe:
        return "|"
    case LexKind.Caret:
        return "^"
    case LexKind.Shl:
        return "<<"
    case LexKind.Shr:
        return ">>"
    case LexKind.Eq:
        return "=="
    case LexKind.Ne:
        return "!="
    case LexKind.Lt:
        return "<"
    case LexKind.Le:
        return "<="
    case LexKind.Gt:
        return ">"
    case LexKind.Ge:
        return ">="
    case LexKind.AndAnd:
        return "&&"
    case LexKind.OrOr:
        return "||"
    default:
        return "?"
    }
}

fun cg_operation(op: LexKind) -> string {
    switch op {
    case LexKind.Plus, LexKind.PlusWrap:
        return "add"
    case LexKind.Minus, LexKind.MinusWrap:
        return "sub"
    case LexKind.Star, LexKind.StarWrap:
        return "mul"
    case LexKind.Slash:
        return "div"
    case LexKind.Percent:
        return "mod"
    case LexKind.Amp:
        return "and"
    case LexKind.Pipe:
        return "or"
    case LexKind.Caret:
        return "xor"
    case LexKind.Eq:
        return "eq"
    case LexKind.Ne:
        return "ne"
    case LexKind.Lt:
        return "lt"
    case LexKind.Le:
        return "le"
    case LexKind.Gt:
        return "gt"
    default:
        return "ge"
    }
}

fun cg_signed(type_id: int) -> bool = kc_tc_type(type_id, 7) != 0

fun cg_bits(type_id: int) -> int = kc_tc_type(type_id, 14)

fun cg_fits(a, b: int) -> bool {
    if cg_signed(a) == cg_signed(b) {
        return cg_bits(a) <= cg_bits(b)
    }
    return !cg_signed(a) && cg_bits(a) < cg_bits(b)
}

fun cg_location(position: int) -> string = cp_name(CpName.Location, position)

fun cg_position(e: int) -> int = kc_tc_expr(e, 54)

fun cg_where(e: int) -> string = cg_location(cg_position(e))

// Keep the source width even when C promotes small integers to signed int.
// For non-integer or ordinary C operators the caller uses the plain spelling.
fun cg_int_operation(op: LexKind, type_id: int, a, b: &string, position: int) -> string {
    if !tc_integer(type_id) {
        return ""
    }
    constant := cg.constant
    checked := kc_gg_checked_math()
    wrap := op == LexKind.PlusWrap || op == LexKind.MinusWrap || op == LexKind.StarWrap
    if cp_flag(CpFlag.Readable) && !constant && type_id == builtins.int_id {
        if wrap || (!checked && (op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Star)) {
            return "k_wrap_{cg_operation(op)}({a}, {b})"
        }
        if op == LexKind.Percent || (op == LexKind.Slash && !checked) {
            return "k_s{cg_operation(op)}({a}, {b}, {cg_location(position)})"
        }
    }
    bits := cg_bits(type_id)
    name := cp_type(type_id)
    unsigned_name := bits <= 32 ? "u32" : "u64"
    if wrap {
        return "(({name})({unsigned_name})(({unsigned_name})({a}) {cg_operator(op)} ({unsigned_name})({b})))"
    }
    switch op {
    case LexKind.Plus, LexKind.Minus, LexKind.Star:
        if constant || !checked || !cg_signed(type_id) {
            return "(({name})(({unsigned_name})({a}) {cg_operator(op)} ({unsigned_name})({b})))"
        }
        return "k_{cg_operation(op)}_i{bits}({a}, {b}, {cg_location(position)})"
    case LexKind.Slash, LexKind.Percent:
        if constant {
            if cg_signed(type_id) {
                // Neither MIN / -1 nor MIN % -1 can be evaluated in signed C.
                special := op == LexKind.Percent ? "0" : "((u64)0 - (u64)({a}))"
                return "(({name})(({b}) == -1 ? {special} : (({a}) {cg_operator(op)} ({b}))))"
            }
            return "(({name})(({a}) {cg_operator(op)} ({b})))"
        }
        if checked && op == LexKind.Slash && cg_signed(type_id) {
            return "(({name})k_sdiv_checked((i64)({a}), (i64)({b}), {bits}, {cg_location(position)}))"
        }
        prefix := cg_signed(type_id) ? "s" : "u"
        wide := cg_signed(type_id) ? "i64" : "u64"
        return "(({name})k_{prefix}{cg_operation(op)}(({wide})({a}), ({wide})({b}), {cg_location(position)}))"
    case LexKind.Shl, LexKind.Shr:
        count := checked && !constant ? "k_shift_count((i64)({b}), {bits}, {cg_location(position)})" : b.clone()
        cast := op == LexKind.Shl ? "(u64)" : ""
        return "(({name})({cast}({a}) {cg_operator(op)} (({count}) & {bits - 1})))"
    default:
        return ""
    }
}

fun cg_float(e, type_id: int) -> string {
    real := kc_cv_expression_real(e)
    single := type_id == builtins.f32_id
    half := tc_half(type_id)
    rounded := single || half ? f64(f32(real)) : real
    bits := kc_cv_float_bits(rounded)
    if (bits >> 52 & u64(2047)) == u64(2047) {
        special := rounded != rounded ? "(0.0 / 0.0)" : rounded < 0 ? "(-1.0 / 0.0)" : "(1.0 / 0.0)"
        if half {
            return "k_f16_from((f32){special})"
        }
        return "(({cp_type(type_id)}){special})"
    }
    spelling := tc_text(13, 0) == "web" ? cg_web_finite(bits) : rounded == 0 ? ((bits >> 63) != 0 ? "-0.0" : "0.0") : tc_text(2, e)
    fractional := false
    for i in 0..spelling.len {
        byte := spelling[i]
        if byte == 46 || byte == 101 || byte == 69 {
            fractional = true
            break
        }
    }
    if !fractional {
        spelling.push(".0")
    }
    if half {
        return "k_f16_from({spelling}f)"
    }
    if single {
        return "{spelling}f"
    }
    return spelling
}

fun cg_unary(e: int) -> string {
    t := cg_type(e)
    x := cg_left(e)
    switch cg_op(e) {
    case LexKind.Minus:
        if kc_tc_type(t, 5) != 0 {
            return "{cp_type(t)}_neg({cg_expr(x)}, {cg_where(e)})"
        }
        if tc_algebra(t) {
            return "{cp_type(t)}_neg({cg_expr(x)})"
        }
        if tc_integer(t) {
            if cg_signed(t) {
                if tc_expr_kind(x) == ExprKind.Integer {
                    // The literal itself represents MIN. Avoid negating MIN in C.
                    value := 0 -% kc_tc_expr(x, 17)
                    if value == -9223372036854775808 {
                        return "(({cp_type(t)})(-9223372036854775807LL - 1))"
                    }
                    return "(({cp_type(t)}){value}LL)"
                }
                if kc_gg_checked_math() && !cg.constant {
                    return "k_neg_i{cg_bits(t)}({cg_expr(x)}, {cg_where(e)})"
                }
            }
            return "(({cp_type(t)})((u64)0 - (u64)({cg_expr(x)})))"
        }
        return "(-{cg_expr(x)})"
    case LexKind.Plus:
        return cg_expr(x)
    case LexKind.Bang:
        return "(!{cg_expr(x)})"
    case LexKind.Tilde:
        if kc_tc_type(t, 5) != 0 {
            return "{cp_type(t)}_not({cg_expr(x)})"
        }
        return "(({cp_type(t)})~{cg_expr(x)})"
    case LexKind.Amp:
        return cg_address(x)
    default:
        return "0"
    }
}
