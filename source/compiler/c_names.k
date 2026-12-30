// Keep generated components distinct from the spelling used to encode bytes.
// Human-readable C accepts the Russian alphabet directly, including ё and Ё.
fun ci_identifier(name: &string, readable: bool) -> bool {
    if name.len == 0 || digit(name[0]) || tc_instance_starts(name, "__kontur_") {
        return false
    }
    i := 0
    for i < name.len {
        ch := name[i]
        if ch < 128 && (letter(ch) || digit(ch)) {
            i += 1
            continue
        }
        if !readable || i + 1 >= name.len {
            return false
        }
        tail := name[i + 1]
        if (ch == 0xd0 && ((tail >= 0x90 && tail <= 0xbf) || tail == 0x81)) ||
        (ch == 0xd1 && ((tail >= 0x80 && tail <= 0x8f) || tail == 0x91)) {
            i += 2
            continue
        }
        return false
    }
    return true
}

fun ci_encoded(name, prefix: &string) -> string {
    digits := "0123456789abcdef"
    out := prefix.clone()
    out.reserve(prefix.len + 2 * name.len)
    for i in 0..name.len {
        ch := int(name[i])
        out.push(digits[ch >> 4])
        out.push(digits[ch & 15])
    }
    return out
}

fun ci_component(name: &string) -> string {
    if ci_identifier(name, cp_flag(CpFlag.Readable)) {
        return name.clone()
    }
    return ci_encoded(name, "__kontur_n_")
}

fun ci_local(name: &string) -> string {
    readable := cp_flag(CpFlag.Readable)
    if tc_instance_starts(name, "$capture_") {
        prefix := readable ? "captured_" : "__kontur_capture_"
        return "{prefix}{name[9..]}"
    }
    if readable && ci_identifier(name, true) {
        return "kv_{name}"
    }
    for i in 0..name.len {
        if name[i] >= 128 {
            return ci_encoded(name, "__kontur_u_")
        }
    }
    return "__kontur_v_{name}"
}

fun ci_upper(name: &string) -> string {
    out: string
    out.reserve(name.len)
    for i in 0..name.len {
        c := name[i]
        out.push(c >= 'a' && c <= 'z' ? u8(int(c) - 32) : c)
    }
    return out
}

fun ti_part(t: int) -> string {
    if kc_tr_generic_const(t) {
        value := kc_tr_generic_value(t)
        // Remove the sign from the decimal spelling so INT64_MIN is valid.
        if value < 0 {
            text := "{value}"
            return "Const_neg_{text[1..]}"
        }
        return "Const_{value}"
    }
    file := kc_ts_private(t)
    if file != 0 {
        return "File{file}_{ci_component(tc_name(t))}"
    }
    pkg := kc_tc_type(t, 24)
    if kc_tc_type(t, 13) != 0 && pkg != 0 {
        return "{tr_text(kc_sp_package(pkg, 5))}{ci_component(tc_name(t))}"
    }
    kind := tc_kind(t)
    if kind == TcTypeKind.Int || kind == TcTypeKind.Float || kind == TcTypeKind.Bool {
        return ci_component(tc_name(t))
    }
    if t == builtins.text_view {
        return "str"
    }
    if kind == TcTypeKind.List && kc_tc_type(t, 17) != 0 {
        return "View_{cp_type(t)}"
    }
    if t == builtins.string_id {
        return "String"
    }
    if t == builtins.error_id {
        return "Error"
    }
    switch kind {
    case TcTypeKind.Pointer:
        return "Ptr_{ti_part(kc_tc_type(t, 1))}"
    case TcTypeKind.Box:
        return "Box_{ti_part(kc_tc_type(t, 1))}"
    case TcTypeKind.Handle:
        return "Handle_{ti_part(kc_tc_type(t, 1))}"
    case TcTypeKind.Set:
        return "Set_{ti_part(kc_tc_type(t, 1))}"
    default:
    }
    code := cp_type(t)
    if kc_tc_type(t, 30) != 0 {
        if tc_instance_starts(&code, "struct ") {
            return "C_{ci_component(code[7..])}"
        }
        if tc_instance_starts(&code, "union ") {
            return "C_{ci_component(code[6..])}"
        }
        return "C_{ci_component(&code)}"
    }
    return code
}

fun ci_field(t, i: int) -> string {
    if kc_tc_type(t, 30) != 0 {
        return tr_text(kc_ts_actual(t, i, 4))
    }
    name := ts_field_name(t, i)
    owner := kc_tc_type(t, 24)
    if tc_kind(t) == TcTypeKind.Tuple || tc_algebra(t) ||
    (owner != 0 && kc_sp_package(owner, 0) != 0 && name != "stdout" && name != "stderr" && name != "stdin") {
        return name
    }
    return ci_local(&name)
}

fun ci_enum(t, bits: int) -> string {
    code := cp_type(t)
    if kc_tc_type(t, 7) == 0 {
        return "(({code}){bits as u64}ULL)"
    }
    if bits == -9223372036854775807 - 1 {
        return "(({code})(-9223372036854775807LL - 1))"
    }
    return "(({code}){bits}LL)"
}

@safe extern fun kc_ci_file(position: int) -> int

fun ci_location(position: int) -> string {
    file := cp_escape(tr_text(kc_ci_file(position)))
    return "\"{file}:{kc_vs_read(4, position, 1)}:{kc_vs_read(4, position, 2)}\""
}

fun ci_entry(procedure: int) -> string {
    t := kc_tc_proc(procedure, 21)
    if t == 0 {
        return tr_text(kc_gi_c_name(procedure))
    }
    if kc_tc_parameter(procedure, 0, 1) == int(ParameterMode.Mutate) {
        return cp_drop(t)
    }
    return "{cp_type(t)}_drop_value"
}

fun ci_decl(owner, name, file: int) -> int {
    base := tr_text(kc_sp_package(owner, 5))
    component := ci_component(tr_text(name))
    if file >= 0 {
        return tc_native_text("{base}FILE{file}_{component}")
    }
    return tc_native_text("{base}{component}")
}

fun ci_procedure_default(procedure, name: int) -> int {
    file := kc_ts_proc(procedure, 7, 0) != 0 ? kc_ts_proc(procedure, 6, 0) : -1
    return ci_decl(kc_tc_proc(procedure, 4), name, file)
}

// C puts typedefs, globals and functions in the same namespace. Reserve the
// source spellings first, then disambiguate generated names on demand.
fun ci_reserve(code: int) {
    _ = kc_gu_bindings(kc_gi_global_names(), 2, code, 1)
}

fun ci_unique(base: &string) -> int {
    code := tc_native_text(base)
    counter := 2
    for kc_la_name_taken(code) {
        code = tc_native_text("{base}_{counter}")
        counter += 1
    }
    ci_reserve(code)
    return code
}

fun ci_procedure(procedure, owner: int, name: &string, native, binding: bool) -> int {
    raw := kc_call_proc(procedure, 3, 0)
    if binding {
        key := tc_native_text("#proc:{name}:{kc_ts_proc(procedure, 4, 0)}")
        specific := kc_call_package(owner, 4, key)
        if specific != 0 {
            return specific
        }
        bound := kc_call_package(owner, 4, raw)
        if bound != 0 {
            return bound
        }
    }
    if native {
        return raw
    }
    lambda := kc_tc_proc(procedure, 7)
    if lambda != 0 {
        return tc_native_text("{tr_text(kc_sp_package(owner, 5))}proc_{lambda}")
    }
    if name == "main" && kc_sp_package(owner, 2) != 0 {
        return tc_native_text("k_main")
    }
    return ci_procedure_default(procedure, raw)
}

fun ci_lambda(procedure: int) {
    owner := kc_tc_proc(procedure, 4)
    name := "{tr_text(kc_sp_package(owner, 5))}lambda_{kc_tc_proc(procedure, 7)}"
    for kc_la_name_taken(tc_native_text(&name)) {
        name.push(u8('_'))
    }
    kc_la_reserve_name(procedure, tc_native_text(&name))
}
