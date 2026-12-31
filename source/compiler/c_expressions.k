// The code generator owns its per-procedure state. Only growable byte
// buffers cross the boundary into the native writer.
struct CgContext {
    output, procedure, indent: int
    fields, sends, frame_plain, waits: int
    frame, scalar_result, returning, constant: bool
    ret_error, text_into, sink: int
    unique, helper_count, local_buffers: int
    arena_push, arena_limit: int
}

struct CgSlot {
    expression, previous: int
}

cg: CgContext
cg_frame_slots: list[CgSlot]

@safe extern fun kc_cp_buffer() -> int

@safe extern fun kc_cp_length(buffer: int) -> int

@safe extern fun kc_cp_release(buffer: int)

@safe extern fun kc_cp_helpers() -> int

@safe extern fun kc_cg_line(output, indent: int, bytes: ptr[u8], length: int)

fun cg_begin(output, procedure: int, scalar, frame: bool) {
    assert(cg.output == 0 && output != 0)
    cg = {output: output, procedure: procedure, indent: 1, scalar_result: scalar, frame: frame}
    if frame {
        cg.fields = kc_cp_buffer()
        cg.sends = kc_cp_buffer()
    }
}

fun cg_end() {
    assert(cg_depth == 0 && cg_scope_base == 0 && cg_loops.len == 0)
    assert(cg.indent == 1 && cg_pending.len == 0 && cg_pre_base == 0)
    if cg.frame {
        // Restore in reverse order even when the same receive was emitted
        // in multiple branches. An ordinary call must see its original AST.
        for i in 0..cg_frame_slots.len {
            slot := cg_frame_slots[cg_frame_slots.len - 1 - i]
            kc_tc_expr_set(slot.expression, 50, slot.previous)
        }
        cg_frame_slots.clear()
        kc_cp_release(cg.fields)
        kc_cp_release(cg.sends)
        kc_cp_release(cg.output)
    }
    cg = {}
}

fun cg_scope_count() -> int = cg_depth - cg_scope_base

fun cg_current_loop() -> int = cg_loops.len != 0 ? cg_loops[cg_loops.len - 1] : 0

fun cg_unique() -> int {
    cg.unique += 1
    return cg.unique
}

fun cg_next_wait() -> int {
    cg.waits += 1
    return cg.waits
}

@safe extern fun kc_cg_log(expr, why: int, loop: bool)

@safe extern fun kc_cg_clone_expr(expr: int) -> int

@safe extern fun kc_cg_proc_reason(procedure: int) -> int

@safe extern fun kc_cg_reason_line(procedure: int) -> int

fun cg_fresh(prefix: &string) -> string {
    name := prefix.clone()
    if cg_readable() {
        switch prefix {
        case "r":
            name = "result"
        case "tx":
            name = "text"
        case "eval":
            name = "arg"
        case "evaluated":
            name = "value"
        }
    }
    number := cg_unique()
    if kc_task_temp_record(cg.frame, cg.frame_plain != 0) {
        return "fr->_{name}{number}"
    }
    return "_{name}{number}"
}

fun cg_flush() {
    for i in cg_pre_base..cg_pending.len {
        cg_line(cg_pending[i])
    }
    for cg_pending.len > cg_pre_base {
        _ = cg_pending.pop()
    }
}

fun cg_mark(expr: int) {
    kc_cp_mark(cg.output, cg_position(expr))
}

fun cg_log(expr: int, why: &string) {
    if !cp_flag(CpFlag.CopyLog) {
        return
    }
    loop := false
    for i in cg_scope_base..cg_depth {
        if cg_scopes[i].loop {
            loop = true
            break
        }
    }
    kc_cg_log(expr, tc_native_text(why), loop)
}

fun cg_is_sink(expr: int) -> bool = expr == cg.sink

fun cg_clone_expr(expr: int) -> int = kc_cg_clone_expr(expr)

fun cg_proc_reason(procedure: int) -> string = tr_text(kc_cg_proc_reason(procedure))

fun cg_reason_line(procedure: int) -> int = kc_cg_reason_line(procedure)

fun cg_line(text: &string) {
    if cg.frame {
        value := cg_frame_decl(text)
        if value.len > 0 {
            unsafe {
                kc_cg_line(cg.output, cg.indent, ptr[u8](value), value.len)
            }
        }
    } else {
        unsafe {
            kc_cg_line(cg.output, cg.indent, ptr[u8](text), text.len)
        }
    }
}

fun cg_type(e: int) -> int = kc_tc_expr(e, 2)

fun cg_left(e: int) -> int = kc_tc_expr(e, 3)

fun cg_right(e: int) -> int = kc_tc_expr(e, 4)

fun cg_symbol(e: int) -> int = kc_tc_expr(e, 8)

fun cg_op(e: int) -> LexKind = LexKind(kc_tc_expr(e, 1))

fun cg_elem(type_id: int) -> int = kc_tc_type(type_id, 1)

fun cg_arg(e, i: int) -> int = kc_tc_item(0, e, i)

fun cg_args(e: int) -> int = kc_tc_expr(e, 12)

fun cg_symbol_kind(symbol: int) -> TcSymbolKind = TcSymbolKind(kc_tc_symbol(symbol, 0))

fun cg_literal_string(e: int) -> string {
    escaped := cp_name(CpName.Escaped, kc_tc_expr(e, 49))
    return "K_STR(\"{escaped}\")"
}

// XCC can lose low bits when a decimal constant passes through its C
// formatter and parser. Spell the rounded binary significand exactly.
// A subnormal uses 0.x at the minimum normal exponent, so the divisor
// computed by the C parser stays finite even for the smallest double.
fun cg_web_finite(bits: u64) -> string {
    exponent := int((bits >> 52) & 2047)
    fraction := bits & 4503599627370495
    sign := (bits >> 63) != 0 ? "-" : ""
    if exponent == 0 && fraction == 0 {
        return "{sign}0.0"
    }
    out: string
    out.push(sign)
    out.push(exponent == 0 ? "0x0." : "0x1.")
    digits := "0123456789abcdef"
    for i in 0..13 {
        shift := 48 - 4 * i
        out.push(digits[int(fraction >> shift) & 15])
        if (fraction & ((u64(1) << shift) - 1)) == 0 {
            break
        }
    }
    power := exponent == 0 ? -1022 : exponent - 1023
    out.push("p{power}")
    return out
}

fun cg_integer(value, type_id: int) -> string {
    if tc_kind(type_id) == TcTypeKind.Float && tc_text(13, 0) == "web" {
        real := cg_bits(type_id) == 64 ? f64(value as u64) : f64(f32(value as u64))
        number := cg_web_finite(kc_cv_float_bits(real))
        if tc_half(type_id) {
            return "k_f16_from({number}f)"
        }
        suffix := cg_bits(type_id) == 32 ? "f" : ""
        return "(({cp_type(type_id)}){number}{suffix})"
    }
    if tc_half(type_id) {
        return "k_f16_from({value as u64}.0f)"
    }
    name := cp_type(type_id)
    if tc_kind(type_id) == TcTypeKind.Float {
        suffix := cg_bits(type_id) == 32 ? "f" : ""
        return "(({name}){value as u64}.0{suffix})"
    }
    if cp_flag(CpFlag.Readable) && value >= 0 && value <= 2147483647 {
        return "(({name}){value})"
    }
    if kc_tc_type(type_id, 7) == 0 && kc_tc_type(type_id, 14) == 64 {
        return "(({name}){value as u64}ULL)"
    }
    if value == -9223372036854775808 {
        return "((k_int)(-9223372036854775807LL - 1))"
    }
    return "(({name}){value}LL)"
}

fun cg_string_reason(e: int) -> string {
    if cg.returning {
        procedure := cg.procedure
        if procedure != 0 {
            proc_name := tc_text(6, procedure)
            reason := cg_proc_reason(procedure)
            if reason.len > 0 {
                return (kc_english() ? "return: {proc_name} requires an owned string ({reason}, line {cg_reason_line(procedure)}). Copying a borrow" : "на выходе: результат {proc_name} — своя строка ({reason}, строка {cg_reason_line(procedure)}), а это вид — копия").clone()
            }
            return (kc_english() ? "return: {proc_name} requires an owned string. Copying a borrow" : "на выходе: результат {proc_name} — своя строка, а это вид — копия").clone()
        }
    }
    why := (kc_english() ? "a read-only string (&string or s[a..b]) is used where an owned string is required" : "только для чтения (параметр &string, кусок s[a..b]), а здесь нужна своя строка")
    switch tc_expr_kind(e) {
    case ExprKind.Ident:
        symbol := cg_symbol(e)
        if symbol != 0 && cg_symbol_kind(symbol) == TcSymbolKind.Variable {
            origin := kc_vs_read(1, symbol, 4)
            if origin != 0 {
                return (kc_english() ? "{tc_text(0, e)} is borrowed ({expression_source_text(origin)}), but fields, lists and maps own their values" : "{tc_text(0, e)} — вид ({expression_source_text(origin)}), а поле, список и map хранят своё").clone()
            }
        }
        return "{tc_text(0, e)} — {why}"
    case ExprKind.Call:
        if tc_call_kind(e) == CallKind.TempFormat {
            return (kc_english() ? "temp.format stores text in frame memory. An owned string is required here" : "temp.format — текст во временной памяти кадра, а здесь нужна своя строка").clone()
        }
        return (kc_english() ? "the result is a string slice. An owned string is required here" : "результат — кусок строки (без копии), а здесь нужна своя").clone()
    case ExprKind.Index:
        return (kc_english() ? "s[a..b] borrows a string. An owned string is required here" : "кусок s[a..b] смотрит в чужую строку, а здесь нужна своя").clone()
    default:
        return why.clone()
    }
}

fun cg_copy_reason(e: int) -> string {
    if tc_retained_value(cg_type(e)) {
        return (kc_english() ? "this copy keeps the shared resource alive" : "копия продлевает время жизни общего ресурса").clone()
    }
    kind := tc_expr_kind(e)
    if kind == ExprKind.Ident && cg_symbol(e) != 0 {
        symbol := cg_symbol(e)
        name := tc_text(4, symbol)
        if kc_tc_symbol(symbol, 4) != 0 {
            return (kc_english() ? "{name} needs an independent value. Mutation or a move prevents copy elimination" : "{name} сохраняет независимое значение; изменение или передача значения не позволяет убрать копию").clone()
        }
        if cg_symbol_kind(symbol) == TcSymbolKind.Parameter {
            if ParameterMode(kc_da_read(2, symbol, 2)) == ParameterMode.Read {
                return (kc_english() ? "{name} is a read-only parameter. An owned string is required here" : "{name} — параметр только для чтения, а здесь нужна своя строка").clone()
            }
            return (kc_english() ? "{name} borrows the caller's string. An owned string is required here" : "{name} — &-параметр (строка того, кто позвал), а здесь нужна своя").clone()
        }
        if cg_symbol_kind(symbol) == TcSymbolKind.Global {
            return (kc_english() ? "{name} is a global. An owned string is required here" : "{name} — глобальная, а здесь нужна своя строка").clone()
        }
        return (kc_english() ? "{name} is a list element in a loop. An owned string is required here" : "{name} — элемент списка в цикле, а здесь нужна своя строка").clone()
    }
    if kind == ExprKind.Field || kind == ExprKind.Index {
        return (kc_english() ? "the field or element stays in place. An owned string is required here" : "поле или элемент остаётся на месте, а здесь нужна своя строка").clone()
    }
    return (kc_english() ? "an owned string is required here" : "здесь нужна своя строка").clone()
}

// Convert the expression at its use site. A view of a literal can be
// promoted without a copy. Mutable or borrowed storage requires a clone.
fun cg_value(e, want: int) -> string {
    actual := cg_type(e)
    owned := builtins.string_id
    borrowed := builtins.text_view
    if kc_tc_expr(e, 33) != 0 && want == owned && actual == borrowed {
        return "k_String_lit({cg_expr(e)})"
    }
    kind := tc_expr_kind(e)
    target := tc_kind(want)
    if cg.constant && kc_tc_expr(e, 13) == 0 && kind == ExprKind.Ident && actual == want {
        symbol := cg_symbol(e)
        if symbol != 0 && cg_symbol_kind(symbol) == TcSymbolKind.Constant && kc_tc_symbol(symbol, 2) != 0 &&
        (target == TcTypeKind.Struct || target == TcTypeKind.Array || target == TcTypeKind.Tuple || tc_algebra(want)) {
            return cg_constant(kc_tc_symbol(symbol, 20), want)
        }
    }
    if target == TcTypeKind.View && actual == cg_elem(want) {
        return "(({cp_type(want)}){{.p = {cg_address(e)}}})"
    }
    if want != 0 && actual != want {
        if kind == ExprKind.Nil {
            return "(({cp_type(want)}){{0}})"
        }
        if target == TcTypeKind.Option && kind != ExprKind.None {
            return "(({cp_type(want)}){{.value = {cg_value(e, cg_elem(want))}, .ok = true}})"
        }
        if target == TcTypeKind.Union {
            i := tc_union_case(want, actual)
            if i >= 0 {
                part := cg_value(e, kc_tc_item(6, want, i))
                return "(({cp_type(want)}){{.tag = {i + 1}, .u.v{i} = {part}}})"
            }
        }
    }
    if want == builtins.cstr_id && tc_string(actual) {
        return "(const char *)k_temp_cstr({cg_view(e)})"
    }
    if want == owned && kind == ExprKind.Call && kc_tc_expr(e, 46) != 0 && kc_tc_expr(e, 48) == 0 &&
    kc_tc_expr(e, 44) == 0 && kc_tc_expr(e, 45) == 0 && !cg.constant && cg_scope_count() != 0 {
        formatted := cg_call(e, true)
        name := cg_fresh("formatted")
        cg_flush()
        cg_line("k_String {name} = {formatted};")
        return cg_hoisted(&name, owned)
    }
    x := cg_expr(e)
    if want != actual && target == TcTypeKind.Procedure && tc_kind(actual) == TcTypeKind.Procedure && tc_proc_compatible(want, actual) {
        if kc_cp_callback(want, -2) != 0 && kc_tc_type(actual, 10) == 0 {
            callee := kc_tc_expr(e, 7)
            if callee != 0 && (kind == ExprKind.Ident || kind == ExprKind.Field || kind == ExprKind.Procedure) {
                return cp_callback_entry(want, callee)
            }
            return "k_adapt_{cp_type(want)}_{cp_type(actual)}({x})"
        }
        return "(({cp_type(want)})({x}))"
    }
    if want != 0 && (!cp_flag(CpFlag.Readable) || want != actual) && tc_numeric_widen(actual, want) {
        if actual == builtins.f16_id {
            return "(({cp_type(want)})k_f16_to({x}))"
        }
        return "(({cp_type(want)})({x}))"
    }
    if want == borrowed && actual == owned {
        return "k_String_view({x})"
    }
    if want == owned && actual == borrowed {
        if kind == ExprKind.String || (kind == ExprKind.Ident && kc_tc_symbol(cg_symbol(e), 23) != 0) {
            return "k_String_lit({x})"
        }
        cg_log(e, cg_string_reason(e))
        return "k_String_from({x})"
    }
    if want == owned && kind == ExprKind.String {
        return "k_String_lit({cg_literal_string(e)})"
    }
    return x
}

fun cg_view(e: int) -> string {
    x := cg_expr(e)
    if cg_type(e) == builtins.string_id {
        return "k_String_view({x})"
    }
    return x
}

fun cg_arena_value(e, symbol: int) -> string {
    value := cg_value(e, builtins.text_view)
    if tc_expr_kind(e) == ExprKind.Call && tc_call_kind(e) == CallKind.TempFormat {
        return value
    }
    address := kc_task_symbol(symbol, 1) != 0 ? "" : "&"
    name := tc_text(4, symbol)
    cg_log(e, (kc_english() ? "string bytes copied to arena {name} (string in {name}) without a heap copy" : "байты строки копируются в арену {name} (string in {name}), без копии в куче"))
    return "k_arena_str(k_arena_get({address}{cp_name(CpName.Symbol, symbol)}), {value})"
}

fun cg_arena_string(e, memory: int) -> string {
    value := cg_clone_expr(e)
    kc_tc_expr_set(value, 44, 0)
    kc_tc_expr_set(value, 45, memory)
    if tc_expr_kind(e) == ExprKind.Call && tc_call_kind(e) == CallKind.TempFormat {
        return cg_value(value, builtins.text_view)
    }
    address := cg_address(memory)
    return "k_arena_str(k_arena_get({address}), {cg_value(value, builtins.text_view)})"
}

fun cg_held(e: int, raw: &string, address: bool) -> string {
    id := kc_tc_expr(e, 48)
    if id == 0 {
        return raw.clone()
    }
    temp_name := cg_temp(id)
    drop := cp_drop(cg_type(e))
    if cg_is_sink(e) && !address {
        cg_flush()
        cg_line("{drop}(&{temp_name});")
        cg_line("{temp_name} = {raw};")
        return temp_name
    }
    prefix := address ? "&" : ""
    return "({drop}(&{temp_name}), {temp_name} = {raw}, {prefix}{temp_name})"
}

fun cg_expr(e: int) -> string {
    type_id := cg_type(e)
    slot := kc_tc_expr(e, 50)
    if slot == 0 && kc_tc_expr(e, 51) != 0 {
        literal := kc_tc_expr(e, 52)
        if type_id == builtins.bool_id {
            return literal != 0 ? "true" : "false"
        }
        if type_id == builtins.int_id {
            return cg_integer(literal, type_id)
        }
    }
    kind := tc_expr_kind(e)
    if kind == ExprKind.Binary && slot != 0 {
        return tr_text(slot)
    }
    if kind == ExprKind.Call && tc_call_kind(e) == CallKind.Proc && kc_tc_expr(e, 48) == 0 && slot == 0 {
        literal := ce_fold_call(e)
        if literal != 0 {
            return cg_raw(literal)
        }
    }
    if kc_tc_expr(e, 53) != 0 && tc_auto_copy(type_id) {
        cg_log(e, cg_copy_reason(e))
        kc_tc_expr_set(e, 53, 0)
        x := cg_expr(e)
        kc_tc_expr_set(e, 53, 1)
        return "{cp_type(type_id)}_clone({x})"
    }
    direct := cg.text_into != 0 && kind == ExprKind.Call && tc_call_kind(e) == CallKind.TempFormat
    value := cg_held(e, cg_raw(e), false)
    if !cg.constant && !cg_is_sink(e) && kc_expression_has_effect(e) && !direct {
        cg_flush()
        cg_mark(e)
        if type_id == builtins.void_id {
            if !cp_flag(CpFlag.Readable) || value != "((void)0)" {
                cg_line("{value};")
            }
            return "((void)0)"
        }
        name := cg_fresh("evaluated")
        cg_line("{cp_type(type_id)} {name} = {value};")
        return name
    }
    return value
}

