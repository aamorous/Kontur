fun cg_result(e, t: int, success: bool) -> string {
    payload := success ? cg_elem(t) : kc_tc_type(t, 2)
    if payload == builtins.void_id {
        return "(({cp_type(t)}){{.ok = true}})"
    }
    value: string
    if success && tc_kind(payload) == TcTypeKind.Tuple && cg_args(e) > 1 {
        if cg.constant {
            parts: list[string]
            for i in 0..cg_args(e) {
                parts.push(cg_value(cg_arg(e, i), cg_field_type(payload, i)))
            }
            value = "(({cp_type(payload)}){{{cg_join(&parts)}}})"
        } else {
            p := cg_fresh("payload")
            cg_line("{cp_type(payload)} {p} = {{0}};")
            value = cg_hoisted(&p, payload)
            for i in 0..cg_args(e) {
                item := cg_value(cg_arg(e, i), cg_field_type(payload, i))
                cg_flush()
                cg_line("{p}.{cg_field_name(payload, i)} = {item};")
            }
        }
    } else {
        value = cg_value(cg_arg(e, 0), payload)
    }
    member := success ? "value" : "error"
    return "(({cp_type(t)}){{.ok = {cg_bool(success)}, .data.{member} = {value}}})"
}

fun cg_fit(e, target, a, source: int) -> string {
    bits := cg_bits(target)
    name := cp_type(target)
    signed := cg_signed(target)
    x := cg_expr(a)
    if cg_signed(source) {
        lo := signed ? "{-1 - ce_signed_high(bits)}LL" : "0"
        hi := signed ? "{ce_signed_high(bits)}LL" : bits >= 64 ? "INT64_MAX" : "{ce_unsigned_high(bits)}LL"
        return "(({name})k_fit_s((int64_t)({x}), {lo}, {hi}, \"{tc_name(target)}\", {cg_where(e)}))"
    }
    hi := signed ? u64(ce_signed_high(bits)) : ce_unsigned_high(bits)
    return "(({name})k_fit_u((uint64_t)({x}), {hi}ULL, \"{tc_name(target)}\", {cg_where(e)}))"
}

fun cg_convert(e, target: int) -> string {
    a := cg_arg(e, 0)
    source := cg_type(a)
    from := tc_kind(source)
    to := tc_kind(target)
    name := cp_type(target)
    if target == builtins.text_view && from == TcTypeKind.Pointer {
        return "k_str_from_c({cg_expr(a)})"
    }
    if tc_half(target) {
        if tc_half(source) {
            return cg_expr(a)
        }
        return "k_f16_from((f32)({cg_expr(a)}))"
    }
    if tc_half(source) && to == TcTypeKind.Float {
        return "(({name})k_f16_to({cg_expr(a)}))"
    }
    if target == builtins.text_view && from == TcTypeKind.Array {
        value := tc_place(a) ? cg_place(a) : cg_expr(a)
        return "k_str_from_arr((const u8 *)({value}).a, {kc_tc_type(source, 8)})"
    }
    if to == TcTypeKind.Pointer && tc_string(source) {
        return "(({name})({cg_view(a)}).ptr)"
    }
    if to == TcTypeKind.Pointer && from == TcTypeKind.List {
        return "(({name})({cg_expr(a)}).data)"
    }
    if target == builtins.text_view {
        return cg_view(a)
    }
    if target == builtins.string_id {
        return "k_String_from({cg_view(a)})"
    }
    if target == source {
        return cg_expr(a)
    }
    if tc_enum_checked(target) && tc_integer(source) {
        input := cg_expr(a)
        unsigned := cg_bool(!cg_signed(source))
        if kc_tc_type(target, 33) != 0 {
            return "kE_{name}_check((int64_t)({input}), {unsigned}, {cg_where(e)})"
        }
        return "(({name})k_check_enum((int64_t)({input}), {kc_tc_type(target, 11)}, \"{tc_name(target)}\", {unsigned}, {cg_where(e)}))"
    }
    if (kc_gg_checked_math() || kc_lane_expr_checked(e)) && !cg.constant &&
    tc_integer(target) && tc_integer(source) && !cg_fits(source, target) {
        return cg_fit(e, target, a, source)
    }
    if tc_integer(target) && from == TcTypeKind.Float {
        // Saturate outside the destination range before the C conversion.
        value := cp_float_value(source, cg_expr(a))
        bits := cg_bits(target)
        if cg_signed(target) {
            return "(({name})k_f2i({value}, INT{bits}_MIN, INT{bits}_MAX))"
        }
        return "(({name})k_f2u({value}, UINT{bits}_MAX))"
    }
    return "(({name}){cg_expr(a)})"
}

fun cg_clone_view(t: int, x: &string) -> string {
    result := tc_clone_result_type(t)
    if result != t {
        if t == builtins.text_view {
            return "k_String_from({x})"
        }
        if tc_kind(t) == TcTypeKind.View {
            return cp_clone(cg_elem(t), "(*({x}).p)")
        }
        if tc_kind(t) == TcTypeKind.Option {
            payload := cg_clone_view(cg_elem(t), "({x}).value")
            return "(({cp_type(result)}){{.ok = ({x}).ok, .value = ({x}).ok ? {payload} : (({cp_type(cg_elem(result))}){{0}})}})"
        }
    }
    return cp_clone(result, x)
}
