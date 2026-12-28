@safe extern fun kc_cp_mark(output, position: int)

fun cp_boundary(type_id: int) -> string {
    if type_id == builtins.int_id {
        return "int64_t"
    }
    if type_id == builtins.bool_id {
        return "bool"
    }
    return cp_type(type_id)
}

// Split and monolithic translation units must agree on both the C calling
// convention and MIR argument numbering. Storage never changes a signature.
fun cp_mir_signature(output, procedure: int) {
    result_type := kc_tc_proc(procedure, 1)
    result := kc_cp_proc(procedure, 9) != 0 ? cp_type(result_type) : cp_boundary(result_type)
    cp_put(output, "{result} {cp_name(CpName.Procedure, procedure)}(")
    count := kc_tc_proc(procedure, 6)
    if count == 0 {
        cp_put(output, "void")
    }
    for index in 0..count {
        if index != 0 {
            cp_put(output, ", ")
        }
        type_name := cp_boundary(kc_tc_parameter(procedure, index, 0))
        by_address := kc_tc_parameter(procedure, index, 1) == int(ParameterMode.Mutate) || kc_cp_indirect(procedure, index)
        star := by_address ? "*" : ""
        cp_put(output, "{type_name} {star}v{index + 1}")
    }
    cp_put(output, ")")
}

fun cp_mir_definition(output, procedure: int, internal, retained: bool) {
    if internal {
        prefix := retained ? "static __attribute__((used,retain,noinline)) " : "static "
        cp_put(output, prefix)
        if !cp_flag(CpFlag.Hot) && ts_has_attr(procedure, "inline") {
            cp_put(output, "inline ")
        }
    }
    cp_mir_signature(output, procedure)
    cp_put(output, " {{\n")
    when build.os != "web" {
        measure_function(output, procedure)
    }
    kc_cp_raw(output, kc_cp_proc(procedure, 1))
}

fun cp_shard(output, procedure: int, definition, internal: bool) {
    if definition {
        cp_mir_definition(output, procedure, internal, false)
    } else {
        cp_put(output, internal ? "static " : "extern ")
        cp_mir_signature(output, procedure)
        if internal {
            cp_put(output, ";\n")
        } else {
            unit := tc_text(11, kc_cp_proc(procedure, 5))
            cp_put(output, " __asm__(\"{unit}\") __attribute__((visibility(\"hidden\")));\n")
        }
    }
}

fun cp_body_header(procedure: int, scalar: bool) -> string {
    name := cp_name(CpName.Procedure, procedure)
    if kc_cp_proc(procedure, 3) != 0 {
        return cp_signature(procedure, "k_compact_{name}", "static ", false, true)
    }
    if scalar {
        return cp_signature(procedure, "k_scalar_{name}", "static ", true)
    }
    if cp_flag(CpFlag.Hot) {
        return cp_signature(procedure, "{name}__hot_impl", "static K_UNUSED ")
    }
    return cp_signature(procedure, &name, cp_storage(procedure))
}

fun cp_specialize_sort(output, procedure, owner: int) {
    // Only std:sort.asc on exact int lists. Other comparators may have effects
    // and different representations may compare equal.
    if tc_context(13) != 0 || cp_flag(CpFlag.Trace) || owner == 0 || kc_sp_package(owner, 0) == 0 ||
    tc_text(10, owner) != "sort" || tc_text(6, procedure) != "asc" || kc_tc_proc(procedure, 6) != 1 {
        return
    }
    type_id := kc_tc_parameter(procedure, 0, 0)
    if tc_kind(type_id) == TcTypeKind.List && kc_tc_type(type_id, 1) == builtins.int_id {
        data := cp_parameter(procedure, 0)
        cp_put(output, "\tif (k_sort_dense_int({data}->data, {data}->len)) return;\n")
    }
}

fun cp_emit_scoped(procedure: int) -> bool {
    scope := cg_scope(false)
    for index in 0..kc_tc_proc(procedure, 6) {
        if kc_codegen_parameter_cleanup(procedure, index) {
            cg_own(scope, kc_tc_item(4, procedure, index))
        }
    }
    body := kc_tc_proc(procedure, 17)
    cg_statements(body)
    falls_through := !kc_codegen_block_exits(body)
    cg_finish(scope, !falls_through)
    return falls_through
}

fun kc_cp_body(output, procedure: int) {
    position := kc_sp_position(2, procedure)
    if kc_cp_proc(procedure, 1) != 0 {
        if kc_cp_proc(procedure, 5) == 0 {
            if kc_cp_proc(procedure, 7) != 0 {
                kc_cp_mark(output, position)
            }
            cp_mir_definition(output, procedure, true, cp_prove(procedure))
        }
        return
    }
    scalar := kc_cp_scalar(procedure)
    cg_begin(output, procedure, scalar, false)
    cp_put(output, "\n")
    owner := kc_tc_proc(procedure, 4)
    if cp_flag(CpFlag.Readable) && owner != 0 && kc_sp_package(owner, 0) == 0 {
        escaped := cp_name(CpName.Escaped, tc_native_text(tc_text(6, procedure)))
        cp_put(output, "// {cp_name(CpName.Location, position)}  fun {escaped}\n")
    }
    if cp_flag(CpFlag.Hot) {
        cp_put(output, "typedef int KONTUR_HOT_UNIT_{cp_name(CpName.Procedure, procedure)};\n")
    }
    kc_cp_mark(output, position)
    cp_put(output, "{cp_body_header(procedure, scalar)} {{\n")
    when build.os != "web" {
        measure_function(output, procedure)
    }
    if kc_ts_proc(procedure, 5, 0) != 0 && kc_cp_proc(procedure, 4) == 0 {
        cp_put(output, "\tk_globals_start();\n")
    }
    cp_specialize_sort(output, procedure, owner)
    if cp_emit_scoped(procedure) {
        result := kc_tc_proc(procedure, 1)
        if result == builtins.error_id {
            cp_put(output, "\treturn (k_Error){{0}};\n")
        } else if result != builtins.void_id {
            cp_put(output, "\tk_panic({cp_name(CpName.Location, position)}, \"конец процедуры без return\");\n")
            if scalar {
                cp_put(output, "\treturn (k_IntOutcome){{0}};\n")
            }
        }
    }
    cp_put(output, "}}\n")
    if cp_flag(CpFlag.Hot) {
        cp_put(output, "extern int KONTUR_HOT_END_UNIT;\n")
    }
    cg_end()
}

