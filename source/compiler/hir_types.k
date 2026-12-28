    // Scalar lowering accepts only representations the SSA C emitter knows
    // how to pass, copy and drop. Other signatures use structured MIR.
    fun hir_integer(t: int) -> SsaType {
        if t == 0 || t == builtins.int_id || tc_kind(t) != TcTypeKind.Int || kc_tc_type(t, 13) != 0 {
            return Ssa_No_Type
        }
        if ssa_primitive_ids.len == 0 {
            ssa_begin_types()
        }
        value := ssa_semantic_type(t, 0)
        return ssa_fixed(value) ? value : Ssa_No_Type
    }

    fun hir_value(t: int) -> SsaType {
        if t == 0 || kc_tc_type(t, 12) != 0 {
            return Ssa_No_Type
        }
        if t == builtins.f32_id {
            return Ssa_F32
        }
        if t == builtins.f64_id {
            return Ssa_F64
        }
        scalar := hg_scalar(t)
        if scalar != Ssa_No_Type {
            return scalar
        }
        kind := tc_kind(t)
        if kind == TcTypeKind.Int {
            return hir_integer(t)
        }
        if kind == TcTypeKind.Option || kind == TcTypeKind.Result {
            elem := cg_elem(t)
            payload := hg_scalar(elem)
            if kind == TcTypeKind.Option {
                return payload != Ssa_No_Type ? ssa_intern_tagged(payload, Ssa_No_Type) : Ssa_No_Type
            }
            error_type := hg_scalar(kc_tc_type(t, 2))
            if (payload != Ssa_No_Type || elem == builtins.void_id) && error_type != Ssa_No_Type {
                return ssa_intern_tagged(payload, error_type)
            }
        }
        return Ssa_No_Type
    }

    fun hir_collection(t: int) -> SsaType {
        array := tc_kind(t) == TcTypeKind.Array
        if !array && tc_kind(t) != TcTypeKind.List || kc_tc_type(t, 18) != 0 || kc_tc_type(t, 5) != 0 ||
        kc_tc_type(t, 3) != 0 || kc_tc_type(t, 4) != 0 || kc_tc_type(t, 13) != 0 || kc_tc_type(t, 9) != 0 {
            return Ssa_No_Type
        }
        elem := cg_elem(t)
        if array {
            fixed := hir_integer(elem)
            if fixed != Ssa_No_Type {
                return SsaType(int(Ssa_I8_Array) + int(fixed) - int(Ssa_I8))
            }
            if elem == builtins.f32_id {
                return Ssa_F32_Array
            }
            if elem == builtins.f64_id {
                return Ssa_F64_Array
            }
        }
        if elem == builtins.int_id {
            return array ? Ssa_Int_Array : Ssa_Int_List
        }
        if elem == builtins.bool_id {
            return array ? Ssa_Bool_Array : Ssa_Bool_List
        }
        return Ssa_No_Type
    }

    fun hir_return(t: int) -> SsaType {
        if tc_kind(t) == TcTypeKind.List && kc_tc_type(t, 12) != 0 && kc_tc_type(t, 17) == 0 {
            return hir_collection(t)
        }
        return hir_value(t)
    }

    fun hir_parameter(t: int, mode: ParameterMode) -> SsaType {
        value := hir_value(t)
        if value != Ssa_No_Type {
            if mode == ParameterMode.Mutate {
                return ssa_reference(value)
            }
            return value
        }
        return mode == ParameterMode.Own ? Ssa_No_Type : hir_collection(t)
    }

    fun hir_parameter_at(procedure, index: int) -> SsaType =
    hir_parameter(kc_tc_parameter(procedure, index, 0), ParameterMode(kc_tc_parameter(procedure, index, 1)))

    fun hir_signature(procedure: int) -> bool {
        result := kc_tc_proc(procedure, 1)
        count := kc_tc_proc(procedure, 6)
        if !kc_ir_hint_attributes(procedure) || kc_tc_proc(procedure, 17) == 0 ||
        result != builtins.void_id && hir_return(result) == Ssa_No_Type || kc_tc_proc(procedure, 5) != 0 ||
        kc_ts_proc(procedure, 5, 0) != 0 || kc_cv_proc(procedure, 1) != 0 || kc_tc_proc(procedure, 7) != 0 ||
        kc_tc_proc(procedure, 0) != 0 || count >= 256 {
            return false
        }
        for i in 0..count {
            t := hir_parameter_at(procedure, i)
            if t == Ssa_No_Type || kc_ts_proc(procedure, 8, i) != 0 || kc_tc_parameter(procedure, i, 2) != 0 {
                return false
            }
            // Read references must have a matching address at the ABI boundary.
            if ssa_read_reference(t) && !kc_cp_indirect(procedure, i) {
                return false
            }
        }
        return true
    }

    fun hir_address_type(t: SsaType) -> bool {
        return ssa_map(t) || ssa_channel(t) || verify_element(t) != Ssa_No_Type || verify_pointee(t) != Ssa_No_Type
    }

    fun hir_uses_runtime(node: SsaNode) -> bool {
        if node.schedule || verify_option(node.type) || ssa_result(node.type) || verify_list(node.type) {
            return true
        }
        switch node.op {
        case SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem, SsaOp.Map_Empty, SsaOp.List_Empty, SsaOp.List_Make,
            SsaOp.Move, SsaOp.Clone, SsaOp.Channel_Empty, SsaOp.Channel_New, SsaOp.Channel_Clone,
            SsaOp.Channel_Take, SsaOp.Task_Start, SsaOp.Text_Empty, SsaOp.Text_Static, SsaOp.Record_Local,
            SsaOp.Record_Take, SsaOp.Tagged_Make, SsaOp.Tagged_Take, SsaOp.Tagged_Move,
            SsaOp.List_Push, SsaOp.List_Reserve, SsaOp.List_Clear, SsaOp.List_Hint:
            return true
        default:
            return false
        }
    }

