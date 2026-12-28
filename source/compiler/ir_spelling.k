    fun ir_spelling(t: SsaType) -> string {
        switch t {
        case Ssa_No_Type:
            return "void"
        case Ssa_Int:
            return "int"
        case Ssa_Bool:
            return "bool"
        case Ssa_Give_State:
            return "schedule.state"
        case Ssa_F32:
            return "f32"
        case Ssa_F64:
            return "f64"
        case Ssa_Text_View:
            return "&string"
        case Ssa_Text:
            return "string"
        case Ssa_I8:
            return "i8"
        case Ssa_I16:
            return "i16"
        case Ssa_I32:
            return "i32"
        case Ssa_I64:
            return "i64"
        case Ssa_U8:
            return "u8"
        case Ssa_U16:
            return "u16"
        case Ssa_U32:
            return "u32"
        case Ssa_U64:
            return "u64"
        case Ssa_Rune:
            return "rune"
        case Ssa_F16:
            return "f16"
        case Ssa_F32x4:
            return "simd f32[4]"
        case Ssa_F64x2:
            return "simd f64[2]"
        case Ssa_I32x4:
            return "simd i32[4]"
        case Ssa_U32x4:
            return "simd u32[4]"
        case Ssa_U64x2:
            return "simd u64[2]"
        }
        if ssa_channel(t) {
            prefix := ssa_channel_owner(t) ? "" : "view "
            return "{prefix}chan[{ir_spelling(verify_payload(t))}]"
        }
        if ssa_task(t) {
            return "task[{ir_spelling(verify_payload(t))}]"
        }
        if ssa_procedure(t) {
            signature: string = "fun("
            for i in 0..ssa_aggregate(t).count {
                if i != 0 {
                    signature.push(",")
                }
                signature.push(ir_spelling(ssa_procedure_argument(t, i)))
            }
            return "{signature}) -> {ir_spelling(verify_payload(t))}"
        }
        if ssa_map(t) {
            key := ssa_map_key(t)
            name := key == Ssa_Text_View ? "string" : ir_spelling(key)
            return "map[{name},{ir_spelling(verify_payload(t))}]"
        }
        element := verify_element(t)
        if element != Ssa_No_Type {
            kind := verify_list(t) ? "list" : "array"
            return "{kind}[{ir_spelling(element)}]"
        }
        pointee := verify_pointee(t)
        if pointee != Ssa_No_Type {
            prefix := ssa_owned_record(t) || ssa_owned_tagged(t) ? "owned " : ssa_read_reference(t) ? "view &" : "&"
            return "{prefix}{ir_spelling(pointee)}"
        }
        if ssa_record_storage(t) {
            native := ssa_aggregate(t).native
            kind := ssa_memory_record(t) ? "storage.record" : "record"
            return "{kind}[{tc_name(native)}@{tr_text(kc_hg_type_id(native))}]"
        }
        payload := ir_spelling(verify_payload(t))
        error_type := verify_error(t)
        if error_type != Ssa_No_Type {
            return "result[{payload},{ir_spelling(error_type)}]"
        }
        return "optional[{payload}]"
    }

