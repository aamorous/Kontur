@safe extern fun kc_cp_proc(procedure, field: int) -> int

@safe extern fun kc_cp_reference(symbol: int)

// All callers, callback adapters and hot trampolines must agree on this
// decision. Only internal read-only records use the large-parameter shortcut.
fun kc_cp_indirect(procedure, index: int) -> bool {
    if kc_tc_parameter(procedure, index, 1) != int(ParameterMode.Read) || kc_tc_parameter(procedure, index, 2) != 0 {
        return false
    }
    type_id := kc_tc_parameter(procedure, index, 0)
    if type_id == 0 {
        return false
    }
    if tc_borrowed_parameter_address(procedure, index) {
        return true
    }
    kind := tc_kind(type_id)
    if (kind != TcTypeKind.Struct && kind != TcTypeKind.Array) || kc_tc_type(type_id, 30) != 0 ||
    kc_tc_proc(procedure, 5) != 0 || kc_ts_proc(procedure, 5, 0) != 0 ||
    kc_tc_proc(procedure, 9) != 0 || kc_tc_proc(procedure, 7) != 0 || ce_layout(type_id).size <= 32 {
        return false
    }
    for i in 0..kc_sp_count(14, 0) {
        if kc_sf_thread(kc_sp_item(12, 0, i), 0) == procedure {
            return false
        }
    }
    return true
}

// On supported hosts an internal integer result can keep its success bit
// and value in registers. The error string is written only on failure.
fun kc_cp_scalar(procedure: int) -> bool {
    if kc_cp_proc(procedure, 0) == 0 || kc_cp_proc(procedure, 1) != 0 ||
    tc_context(13) != 0 || cp_flag(CpFlag.Trace) || cp_flag(CpFlag.Hot) ||
    kc_tc_proc(procedure, 5) != 0 || kc_ts_proc(procedure, 5, 0) != 0 ||
    kc_tc_proc(procedure, 7) != 0 || kc_tc_proc(procedure, 17) == 0 {
        return false
    }
    result_type := kc_tc_proc(procedure, 1)
    if tc_kind(result_type) != TcTypeKind.Result || kc_tc_type(result_type, 2) != builtins.string_id {
        return false
    }
    item := kc_tc_type(result_type, 1)
    if tc_kind(item) != TcTypeKind.Int || kc_tc_type(item, 13) != 0 ||
    kc_tc_type(item, 12) != 0 || kc_tc_type(item, 14) > 64 {
        return false
    }
    arch := tc_text(14, 0)
    return tc_text(13, 0) != "windows" && (arch == "amd64" || arch == "arm64")
}

fun cp_storage(procedure: int) -> string {
    if kc_tc_proc(procedure, 5) != 0 {
        return "extern "
    }
    if kc_ts_proc(procedure, 5, 0) != 0 {
        return kc_cp_proc(procedure, 4) != 0 ? "K_RUNTIME_EXPORT " : "K_EXPORT "
    }
    return "static "
}

fun cp_parameter(procedure, index: int) -> string {
    symbol := kc_tc_item(4, procedure, index)
    if symbol != 0 {
        return cp_name(CpName.Symbol, symbol)
    }
    return ci_local(tr_text(kc_ob_parameter(procedure, index, 0)))
}

fun cp_signature(procedure: int, name, storage: &string, scalar: bool = false, compact: bool = false) -> string {
    signature := storage.clone()
    if !cp_flag(CpFlag.Hot) && ts_has_attr(procedure, "inline") {
        signature.push("inline ")
    }
    result_type := scalar ? "k_IntOutcome" : cp_type(kc_tc_proc(procedure, 1))
    signature.push("{result_type} {name}(")
    count := kc_tc_proc(procedure, 6)
    if scalar {
        signature.push("k_String *k_out_error")
    } else if compact {
        signature.push("{cp_type(kc_tc_parameter(procedure, 0, 0))} *k_input_owner, ")
    } else if count == 0 {
        signature.push("void")
    }
    for index in 0..count {
        if scalar || index > 0 {
            signature.push(", ")
        }
        signature.push(cp_type(kc_tc_parameter(procedure, index, 0)))
        if kc_tc_parameter(procedure, index, 1) == int(ParameterMode.Mutate) {
            signature.push(" *")
        } else if kc_cp_indirect(procedure, index) {
            signature.push(" *")
            symbol := kc_tc_item(4, procedure, index)
            if symbol != 0 {
                kc_cp_reference(symbol)
            }
        } else {
            signature.push(" ")
        }
        signature.push(cp_parameter(procedure, index))
    }
    signature.push(")")
    return signature
}

fun cp_adapter(output, procedure: int, name: &string, scalar: bool) {
    private_name := scalar ? "k_scalar_{name}" : "k_compact_{name}"
    cp_put(output, cp_signature(procedure, private_name, "static ", scalar, !scalar))
    cp_put(output, ";\n")
    cp_put(output, cp_signature(procedure, name, "static K_UNUSED "))
    if scalar {
        cp_put(output, " {{\n\tk_String k_err = {{0}};\n\tk_IntOutcome k_r = {private_name}(&k_err")
    } else {
        cp_put(output, " {{ return {private_name}(NULL")
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        cp_put(output, ", {cp_parameter(procedure, index)}")
    }
    if scalar {
        result_type := kc_tc_proc(procedure, 1)
        tag := cp_type(result_type)
        payload := cp_type(kc_tc_type(result_type, 1))
        cp_put(output, ");\n\tif (k_r.ok) return ({tag}){{.ok = true, .data.value = ({payload})k_r.value}};\n")
        cp_put(output, "\treturn ({tag}){{.ok = false, .data.error = k_err}};\n}}\n")
    } else {
        cp_put(output, "); }}\n")
    }
}

fun cp_prototypes(output: int) {
    outcome, checked := false, false
    for index in 0..cp_count(CpTable.Procedures) {
        procedure := cp_item(CpTable.Procedures, index)
        if cp_omit(procedure) {
            continue
        }
        name := cp_name(CpName.Procedure, procedure)
        unit := kc_cp_proc(procedure, 5)
        if kc_cp_proc(procedure, 3) != 0 {
            cp_adapter(output, procedure, &name, false)
        } else if kc_cp_scalar(procedure) {
            if !outcome {
                cp_put(output, "typedef struct {{ u64 value; bool ok; }} k_IntOutcome;\n")
                outcome = true
            }
            cp_adapter(output, procedure, &name, true)
        } else if unit != 0 {
            if !checked {
                cp_put(output, "typedef char k_ir_int_abi[__builtin_types_compatible_p(k_int, signed long) ? 1 : -1];\n")
                cp_put(output, "typedef char k_ir_uint_abi[__builtin_types_compatible_p(u64, unsigned long) ? 1 : -1];\n")
                checked = true
            }
            cp_put(output, cp_signature(procedure, &name, "extern "))
            cp_put(output, " __asm__(\"{tc_text(11, unit)}\") __attribute__((visibility(\"hidden\")));\n")
        } else {
            if kc_tc_proc(procedure, 5) != 0 {
                owner := kc_tc_proc(procedure, 4)
                if kc_sp_package(owner, 1) != 0 || kc_sp_package(owner, 0) != 0 || cb_symbols.has(&name) {
                    continue
                }
            }
            cp_put(output, cp_signature(procedure, &name, cp_storage(procedure)))
            cp_put(output, ";\n")
        }
    }
    cp_put(output, "\n")
}

