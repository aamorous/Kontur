@safe extern fun kc_cp_callback(type_id, index: int) -> int

fun cp_parameter_type(procedure, index: int) -> string {
    type_id := kc_tc_parameter(procedure, index, 0)
    if kc_tc_parameter(procedure, index, 1) == int(ParameterMode.Mutate) || kc_cp_indirect(procedure, index) {
        return "{cp_type(type_id)} *"
    }
    return cp_type(type_id)
}

fun cp_callback_result(type_id: int) -> string {
    spelling := kc_cp_callback(type_id, -1)
    return spelling != 0 ? tc_text(11, spelling) : cp_type(kc_tc_proc(kc_tc_type(type_id, 15), 1))
}

fun cp_callback_parameter(type_id, index: int) -> string {
    spelling := kc_cp_callback(type_id, index)
    return spelling != 0 ? tc_text(11, spelling) : cp_parameter_type(kc_tc_type(type_id, 15), index)
}

fun cp_callback_entry(type_id, procedure: int) -> string = "k_foreign_{cp_type(type_id)}_{cp_name(CpName.Procedure, procedure)}"

// A cast between incompatible function pointers cannot change the calling
// convention. Generate one real entry point per procedure and C signature.
fun cp_callback_wrapper(output, foreign, local, procedure: int) {
    signature := kc_tc_type(local, 15)
    count := kc_tc_proc(signature, 6)
    result := cp_callback_result(foreign)
    cp_put(output, "static K_UNUSED {result} {cp_callback_entry(foreign, procedure)}(")
    if count == 0 {
        cp_put(output, "void")
    }
    for index in 0..count {
        if index != 0 {
            cp_put(output, ", ")
        }
        cp_put(output, "{cp_callback_parameter(foreign, index)} a{index}")
    }
    cp_put(output, ") {{ ")
    if kc_tc_proc(signature, 1) != builtins.void_id {
        cp_put(output, "return ")
        if kc_cp_callback(foreign, -1) != 0 {
            cp_put(output, "({result})")
        }
    }
    cp_put(output, "{cp_name(CpName.Procedure, procedure)}(")
    for index in 0..count {
        if index != 0 {
            cp_put(output, ", ")
        }
        if kc_cp_callback(foreign, index) != 0 {
            cp_put(output, "({cp_callback_parameter(local, index)})")
        }
        cp_put(output, "a{index}")
    }
    cp_put(output, "); }}\n")
}

fun cp_callbacks(output: int) {
    count := cp_count(CpTable.Signatures)
    for ci in 0..count {
        foreign := cp_item(CpTable.Signatures, ci)
        if kc_cp_callback(foreign, -2) == 0 {
            continue
        }
        for ki in 0..count {
            local := cp_item(CpTable.Signatures, ki)
            if kc_tc_type(local, 10) != 0 || !tc_proc_compatible(local, foreign) {
                continue
            }
            signature := kc_tc_type(local, 15)
            callees := kc_sf_procedure(signature, 0, 0)
            for i in 0..callees {
                procedure := kc_sf_procedure(signature, 1, i)
                if !cp_omit(procedure) {
                    cp_callback_wrapper(output, foreign, local, procedure)
                }
            }
            dest, source := cp_type(foreign), cp_type(local)
            cp_put(output, "static K_UNUSED {dest} k_adapt_{dest}_{source}({source} f) {{\n")
            for i in 0..callees {
                procedure := kc_sf_procedure(signature, 1, i)
                if !cp_omit(procedure) {
                    cp_put(output, "\tif (f == {cp_name(CpName.Procedure, procedure)}) return {cp_callback_entry(foreign, procedure)};\n")
                }
            }
            // Remaining addresses came from C or an explicit unsafe cast.
            cp_put(output, "\treturn ({dest})f;\n}}\n")
        }
    }
}

// Host entry addresses stay stable while the implementation table changes.
// The module supplies bodies only. Both enumerate procedures in source order.
fun cp_trampoline(output, procedure, slot: int) {
    name := cp_name(CpName.Procedure, procedure)
    header := cp_signature(procedure, &name, "K_EXPORT K_NOINLINE ")
    cp_put(output, "\n{header} {{\n\tkh_auto_call call;\n\tkh_auto_enter({slot}, k_hot_context(), &call);\n")
    result_type := kc_tc_proc(procedure, 1)
    result := cp_type(result_type)
    count := kc_tc_proc(procedure, 6)
    cp_put(output, "\ttypedef {result} (*Fn)(")
    if count == 0 {
        cp_put(output, "void")
    }
    for index in 0..count {
        if index != 0 {
            cp_put(output, ", ")
        }
        cp_put(output, cp_parameter_type(procedure, index))
    }
    cp_put(output, ");\n\t")
    if result_type != builtins.void_id {
        cp_put(output, "{result} result = ")
    }
    cp_put(output, "((Fn)call.function)(")
    for index in 0..count {
        if index != 0 {
            cp_put(output, ", ")
        }
        cp_put(output, cp_parameter(procedure, index))
    }
    cp_put(output, ");\n\tkh_auto_leave(&call);\n")
    if result_type != builtins.void_id {
        cp_put(output, "\treturn result;\n")
    }
    cp_put(output, "}}\n")
}

fun cp_hot_table(output: int) {
    module := cp_flag(CpFlag.Module)
    count := cp_count(CpTable.Procedures)
    if !module {
        slot := 0
        for index in 0..count {
            procedure := cp_item(CpTable.Procedures, index)
            if kc_tc_proc(procedure, 5) == 0 {
                cp_trampoline(output, procedure, slot)
                slot += 1
            }
        }
    }
    cp_put(output, "\nstatic const kh_auto_fn k_hot_functions[] = {{\n")
    for index in 0..count {
        procedure := cp_item(CpTable.Procedures, index)
        if kc_tc_proc(procedure, 5) == 0 {
            cp_put(output, "\t(kh_auto_fn){cp_name(CpName.Procedure, procedure)}__hot_impl,\n")
        }
    }
    cp_put(output, "}};\nstatic const kh_auto_exports k_hot_exports = {{2, sizeof(k_hot_functions)/sizeof(k_hot_functions[0]), KONTUR_INTERNAL_HOT_SCHEMA_LITERAL, k_hot_functions, KONTUR_INTERNAL_HOT_BASE_LITERAL}};\n")
    if module {
        cp_put(output, "K_EXPORT const kh_auto_exports *kontur_hot_module(void) {{ return &k_hot_exports; }}\n")
    }
}

