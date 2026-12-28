    // Cache keys are length-delimited. An ABI-equivalent argument may share a
    // native placement while its source-level borrowing mode stays significant.
    @safe extern fun kc_ir_hash_span(digest: int, data: ptr[u8], size: int)

    @safe extern fun kc_ir_hash_lines(digest, file, first, end: int) -> bool

    @safe extern fun kc_ir_path(file: int) -> int

    @safe extern fun kc_ir_package_name(owner: int) -> int

    @safe extern fun kc_ir_absolute(path: int) -> int

    @safe extern fun kc_ir_type_data(t, field: int) -> int

    fun ir_key_text(digest: int, text: &string) {
        unsafe {
            kc_ir_hash_span(digest, ptr[u8](text), text.len)
        }
    }

    fun ir_key_package(digest, owner: int) {
        kc_ir_hash_text(digest, owner != 0 ? kc_ir_package_name(owner) : 0)
        local := owner != 0 && kc_sp_package(owner, 0) == 0
        kc_ir_hash_text(digest, local ? kc_ir_absolute(kc_sp_package(owner, 6)) : 0)
    }

    // A nominal declaration identifies recursive fields. Structural parameters
    // still contribute their own identities, including the defining package.
    fun ir_key_type(digest, t, depth: int) {
        kc_ir_hash_text(digest, t != 0 ? kc_ir_type_data(t, 0) : 0)
        if t == 0 || depth >= 32 {
            return
        }
        signature := kc_tc_type(t, 15)
        if tc_kind(t) == TcTypeKind.Procedure && signature != 0 {
            callback := kc_ir_type_data(t, 1)
            if callback != 0 {
                kc_ir_hash_text(digest, callback)
            }
            for i in 0..kc_tc_proc(signature, 6) {
                ir_key_type(digest, kc_tc_parameter(signature, i, 0), depth + 1)
            }
            ir_key_type(digest, kc_tc_proc(signature, 1), depth + 1)
            return
        }
        owner := kc_tc_type(t, 24)
        if owner != 0 {
            ir_key_package(digest, owner)
            file := kc_ir_type_data(t, 2)
            if file > 0 {
                path := kc_ir_path(file - 1)
                if path != 0 {
                    kc_ir_hash_text(digest, path)
                }
            }
            for i in 0..kc_gu_type(t, 1, -1) {
                ir_key_type(digest, kc_gu_type(t, 1, i), depth + 1)
            }
            return
        }
        elem := kc_tc_type(t, 1)
        key := kc_tc_type(t, 2)
        if elem != 0 {
            ir_key_type(digest, elem, depth + 1)
        }
        if key != 0 {
            ir_key_type(digest, key, depth + 1)
        }
        if tc_kind(t) == TcTypeKind.Tuple {
            for i in 0..kc_tc_type(t, 23) {
                ir_key_type(digest, cg_field_type(t, i), depth + 1)
            }
        }
    }

    export fun kc_ir_type_key(digest, t: int) {
        ir_key_text(digest, "kontur-type-v1")
        ir_key_type(digest, t, 0)
    }

    fun ir_by_pointer(procedure, index: int) -> bool =
    ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Mutate || kc_cp_indirect(procedure, index)

    fun ir_scalar_read_abi(procedure, index: int) -> bool =
    ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Read &&
    hg_scalar(kc_tc_parameter(procedure, index, 0)) != Ssa_No_Type && !kc_cp_indirect(procedure, index)

    fun ir_key_position(digest, position: int, with_line: bool) {
        column := kc_vs_read(4, position, 2)
        if with_line {
            ir_key_text(digest, "{kc_vs_read(4, position, 1)}:{column}")
        } else {
            ir_key_text(digest, "{column}")
        }
    }

    export fun kc_ir_declaration_key(digest, procedure: int, native: bool) {
        ir_key_text(digest, "kontur-declaration-v1")
        owner := kc_tc_proc(procedure, 4)
        ir_key_text(digest, owner != 0 && kc_sp_package(owner, 0) != 0 ? "std" : "source")
        ir_key_package(digest, owner)
        anonymous := kc_tc_proc(procedure, 7) != 0
        if kc_sp_proc(procedure, 0) != 0 || anonymous {
            kc_ir_hash_text(digest, kc_ir_path(kc_ts_proc(procedure, 6, 0)))
        }
        generic := kc_sp_proc(procedure, 4)
        kc_ir_hash_text(digest, kc_call_proc(generic != 0 ? generic : procedure, 3, 0))
        for i in 0..kc_tc_proc(procedure, 6) {
            ir_key_type(digest, kc_tc_parameter(procedure, i, 0), 0)
            mode := ParameterMode(kc_tc_parameter(procedure, i, 1))
            read := mode == ParameterMode.Read && !(native && ir_scalar_read_abi(procedure, i))
            ir_key_text(digest, read ? "read" : mode == ParameterMode.Mutate ? "mut" : "own")
        }
        for i in 0..kc_ca_metadata(procedure, 0, 0) {
            ir_key_type(digest, kc_gc_argument(procedure, i), 0)
        }
        ir_key_type(digest, kc_tc_proc(procedure, 1), 0)
        if anonymous {
            ir_key_position(digest, kc_sp_position(2, procedure), true)
        }
    }

    fun ir_key_parameters(digest, procedure: int) {
        for i in 0..kc_tc_proc(procedure, 6) {
            kc_ir_hash_text(digest, kc_bnd_type_c(kc_tc_parameter(procedure, i, 0)))
            ir_key_text(digest, ir_by_pointer(procedure, i) ? "pointer" : "value")
        }
    }

    fun kc_ir_checked_key(digest, context, procedure, hir: int) {
        kc_ir_hash_text(digest, context)
        ir_key_text(digest, "typed-body")
        kc_ir_hash_text(digest, kc_hg_identity(procedure))
        kc_ir_hash_text(digest, kc_bnd_type_c(kc_tc_proc(procedure, 1)))
        kc_ir_hash_text(digest, hir)
        for target in &scalar_meta.targets {
            callee := target.procedure
            kc_ir_hash_text(digest, kc_gi_c_name(callee))
            kc_ir_hash_text(digest, kc_bnd_type_c(kc_tc_proc(callee, 1)))
            ir_key_parameters(digest, callee)
        }
        ir_key_parameters(digest, procedure)
    }

    fun ir_body_key(digest, context, procedure: int) -> int {
        body := kc_tc_proc(procedure, 17)
        if body == 0 {
            return -1
        }
        file := kc_ts_proc(procedure, 6, 0)
        end := kc_sc_position(3, body)
        if kc_vs_read(4, end, 0) != file {
            return -1
        }
        flags := kc_replay_probe(procedure, digest)
        if flags < 0 {
            return -1
        }
        position := kc_sp_position(2, procedure)
        kc_ir_hash_text(digest, context)
        ir_key_text(digest, "scalar-body-v2")
        kc_ir_hash_text(digest, kc_hg_identity(procedure))
        kc_ir_hash_text(digest, kc_ir_path(file))
        ir_key_position(digest, position, kc_gg_checked_math() || (flags & 1) != 0)
        first := kc_vs_read(4, position, 1) - 1
        if !kc_ir_hash_lines(digest, file, first, kc_vs_read(4, end, 1)) {
            return -1
        }
        return flags
    }
