fun ed_type(type_id: int) -> string = type_id == 0 ? "?" : tc_name(type_id)

fun ed_parameter_name(procedure, i: int) -> string = tr_text(kc_call_proc(procedure, 2, i))

fun ed_parameter_type(procedure, i: int) -> string {
    type_id := kc_tc_parameter(procedure, i, 0)
    if type_id != 0 {
        if type_id == builtins.cstr_id {
            return (kc_english() ? "string (automatically null-terminated for C)" : "string (строка C: ноль в конце — сам)").clone()
        }
        return type_id == builtins.text_view ? "string" : tc_name(type_id)
    }
    node := kc_ts_proc(procedure, 2, i)
    return node == 0 ? "?" : tr_name(node)
}

fun ed_signature(procedure: int) -> string {
    text: string
    owner := kc_tc_proc(procedure, 4)
    if kc_tc_proc(procedure, 3) != 0 {
        text.push("pub ")
    } else if kc_ts_proc(procedure, 7, 0) != 0 {
        text.push("file ")
    }
    if kc_tc_proc(procedure, 5) != 0 {
        text.push("extern ")
    } else if kc_ts_proc(procedure, 5, 0) != 0 {
        text.push("export ")
    }
    text.push("fun ")
    text.push(tc_text(6, procedure))
    text.push("(")
    count := kc_tc_proc(procedure, 6)
    for i in 0..count {
        if i != 0 {
            text.push(", ")
        }
        text.push(ed_parameter_name(procedure, i))
        text.push(": ")
        mode := ParameterMode(kc_tc_parameter(procedure, i, 1))
        if kc_tc_parameter(procedure, i, 3) != 0 {
            text.push("uniform ")
        } else if mode == ParameterMode.Mutate {
            text.push("*")
        } else if mode == ParameterMode.Read {
            text.push("&")
        }
        text.push(ed_parameter_type(procedure, i))
    }
    text.push(")")
    result := kc_tc_proc(procedure, 1)
    if result != 0 && result != builtins.void_id {
        text.push(" -> ")
        if tc_kind(result) == TcTypeKind.Tuple {
            for i in 0..kc_tc_type(result, 23) {
                if i != 0 {
                    text.push(", ")
                }
                text.push(ed_type(kc_tc_field(result, i, 0)))
            }
        } else {
            text.push(tc_name(result))
        }
    }
    if owner != 0 && kc_sp_package(owner, 1) != 0 {
        name := kc_ca_metadata(procedure, 19, 0)
        if name != 0 {
            text.push("   // C: ")
            text.push(tr_text(name))
        }
    }
    if kc_vc_read(7, procedure, 2) != 0 {
        text.push((kc_english() ? "\n// result → " : "\n// результат → "))
        from := kc_vc_view_from(procedure, false)
        found := false
        for i in 0..count {
            if i >= 64 {
                break
            }
            if (from & (u64(1) << u64(i))) != 0 {
                if found {
                    text.push(", ")
                }
                text.push(ed_parameter_name(procedure, i))
                found = true
            }
        }
        if !found {
            text.push((kc_english() ? "literal" : "литерал"))
        }
        text.push((kc_english() ? ": borrow without a copy" : ": вид, без копии"))
    } else if kc_cg_proc_reason(procedure) != 0 {
        text.push((kc_english() ? "\n// returns an owned string: {cg_proc_reason(procedure)} (line {cg_reason_line(procedure)})" : "\n// результат — своя строка: {cg_proc_reason(procedure)} (строка {cg_reason_line(procedure)})"))
    }
    return text
}

fun ed_type_summary(type_id: int) -> string {
    if type_id == 0 {
        return "?"
    }
    name := tc_name(type_id)
    kind := tc_kind(type_id)
    text: string
    if kind == TcTypeKind.Struct && !tc_algebra(type_id) {
        if kc_tr_type(type_id, 0) != 0 {
            return (kc_english() ? "struct {name} {{}}   // opaque C type. Use ptr[{name}] only" : "struct {name} {{}}   // только *{name}: что внутри, C не показывает").clone()
        }
        text.push("struct {name} {{ ")
        for i in 0..kc_tc_type(type_id, 23) {
            if i != 0 {
                text.push(", ")
            }
            if i == 12 {
                text.push("...")
                break
            }
            text.push(tc_text(15, type_id, i))
            text.push(": ")
            text.push(ed_type(kc_tc_field(type_id, i, 0)))
        }
        text.push(" }}")
        if kc_tc_type(type_id, 30) != 0 {
            text.push("   // C: ")
            text.push(cp_type(type_id))
        }
    } else if kind == TcTypeKind.Enum || kind == TcTypeKind.Union {
        tags := kind == TcTypeKind.Enum
        text.push(tags ? "enum " : "union ")
        text.push("{name} {{ ")
        for i in 0..kc_tc_type(type_id, tags ? 11 : 19) {
            if i != 0 {
                text.push(", ")
            }
            text.push(tags ? tc_text(7, type_id, i) : ed_type(kc_tc_item(6, type_id, i)))
        }
        text.push(" }}")
    } else {
        return name
    }
    return text
}

fun ed_symbol_detail(symbol: int) -> string {
    kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
    if kind == TcSymbolKind.Procedure && kc_tc_symbol(symbol, 7) > 0 {
        return ed_signature(kc_tc_item(2, symbol, 0))
    }
    if kind == TcSymbolKind.Type {
        return ed_type_summary(kc_tc_symbol(symbol, 1))
    }
    if kind == TcSymbolKind.Package {
        return (kc_english() ? "package" : "пакет").clone()
    }
    if kind == TcSymbolKind.Module {
        return "std"
    }
    return ed_type(kc_tc_symbol(symbol, 1))
}
