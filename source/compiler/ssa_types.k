when build.os != "web" {
    // IR type ids are open. Keep primitive numbers in sync with the C99
    // bootstrap reader and validate every compound against this module.
    distinct SsaType: int

    const Ssa_No_Type: SsaType = 0
    const Ssa_Int: SsaType = 1
    const Ssa_Bool: SsaType = 2
    const Ssa_Int_Array: SsaType = 3
    const Ssa_Bool_Array: SsaType = 4
    const Ssa_Int_List: SsaType = 5
    const Ssa_Bool_List: SsaType = 6
    const Ssa_Int_Ref: SsaType = 7
    const Ssa_Bool_Ref: SsaType = 8
    const Ssa_Option_Int: SsaType = 9
    const Ssa_Option_Bool: SsaType = 10
    const Ssa_Result_Void_Int: SsaType = 11
    const Ssa_Result_Void_Bool: SsaType = 12
    const Ssa_Result_Int_Int: SsaType = 13
    const Ssa_Result_Int_Bool: SsaType = 14
    const Ssa_Result_Bool_Int: SsaType = 15
    const Ssa_Result_Bool_Bool: SsaType = 16
    const Ssa_Give_State: SsaType = 17
    const Ssa_F32: SsaType = 18
    const Ssa_F64: SsaType = 19
    const Ssa_F32_Ref: SsaType = 20
    const Ssa_F32_Array: SsaType = 21
    const Ssa_F32_List: SsaType = 22
    const Ssa_F64_Ref: SsaType = 23
    const Ssa_F64_Array: SsaType = 24
    const Ssa_F64_List: SsaType = 25
    const Ssa_Text_View: SsaType = 26
    const Ssa_Text: SsaType = 27
    const Ssa_I8: SsaType = 28
    const Ssa_I16: SsaType = 29
    const Ssa_I32: SsaType = 30
    const Ssa_I64: SsaType = 31
    const Ssa_U8: SsaType = 32
    const Ssa_U16: SsaType = 33
    const Ssa_U32: SsaType = 34
    const Ssa_U64: SsaType = 35
    const Ssa_Rune: SsaType = 36
    const Ssa_I8_Ref: SsaType = 37
    const Ssa_I16_Ref: SsaType = 38
    const Ssa_I32_Ref: SsaType = 39
    const Ssa_I64_Ref: SsaType = 40
    const Ssa_U8_Ref: SsaType = 41
    const Ssa_U16_Ref: SsaType = 42
    const Ssa_U32_Ref: SsaType = 43
    const Ssa_U64_Ref: SsaType = 44
    const Ssa_Rune_Ref: SsaType = 45
    const Ssa_I8_Array: SsaType = 46
    const Ssa_I16_Array: SsaType = 47
    const Ssa_I32_Array: SsaType = 48
    const Ssa_I64_Array: SsaType = 49
    const Ssa_U8_Array: SsaType = 50
    const Ssa_U16_Array: SsaType = 51
    const Ssa_U32_Array: SsaType = 52
    const Ssa_U64_Array: SsaType = 53
    const Ssa_Rune_Array: SsaType = 54
    const Ssa_I8_List: SsaType = 55
    const Ssa_I16_List: SsaType = 56
    const Ssa_I32_List: SsaType = 57
    const Ssa_I64_List: SsaType = 58
    const Ssa_U8_List: SsaType = 59
    const Ssa_U16_List: SsaType = 60
    const Ssa_U32_List: SsaType = 61
    const Ssa_U64_List: SsaType = 62
    const Ssa_Rune_List: SsaType = 63
    const Ssa_F16: SsaType = 64
    const Ssa_F16_Ref: SsaType = 65
    const Ssa_F16_Array: SsaType = 66
    const Ssa_F16_List: SsaType = 67
    const Ssa_F32x4: SsaType = 68
    const Ssa_F64x2: SsaType = 69
    const Ssa_I32x4: SsaType = 70
    const Ssa_U32x4: SsaType = 71
    const Ssa_U64x2: SsaType = 72
    const Ssa_F32x4_Ref: SsaType = 73
    const Ssa_F64x2_Ref: SsaType = 74
    const Ssa_I32x4_Ref: SsaType = 75
    const Ssa_U32x4_Ref: SsaType = 76
    const Ssa_U64x2_Ref: SsaType = 77
    const Ssa_F32x4_Array: SsaType = 78
    const Ssa_F64x2_Array: SsaType = 79
    const Ssa_I32x4_Array: SsaType = 80
    const Ssa_U32x4_Array: SsaType = 81
    const Ssa_U64x2_Array: SsaType = 82
    const Ssa_F32x4_List: SsaType = 83
    const Ssa_F64x2_List: SsaType = 84
    const Ssa_I32x4_List: SsaType = 85
    const Ssa_U32x4_List: SsaType = 86
    const Ssa_U64x2_List: SsaType = 87
    const Ssa_Type_Count: SsaType = 88

    // Primitive ids are fixed. Compound ids refer to a module-local table.
    // Only the structural spelling is serialized, never a compiler pointer or
    // the order in which independent declarations were visited.
    enum SsaShape {
        Optional,
        Result,
        Record,
        Record_Memory,
        Reference,
        Read_Reference,
        Array,
        List,
        Map,
        Owned_Record,
        Owned_Tagged,
        Procedure,
        Channel_View,
        Channel_Owner,
        Task_Owner
    }

    struct SsaAggregate {
        shape: SsaShape
        payload, error_type: SsaType
        slots: int
        native, first, count: int
    }

    ssa_aggregates: list[SsaAggregate]
    ssa_fields: list[SsaType]
    ssa_record_ids: map[int, SsaType]
    ssa_memory_record_ids: map[int, SsaType]
    ssa_owned_record_ids: map[int, SsaType]
    ssa_owned_tagged_ids: map[int, SsaType]
    ssa_procedure_ids: map[int, SsaType]
    ssa_channel_ids: map[int, SsaType]
    ssa_channel_owner_ids: map[int, SsaType]
    ssa_task_ids: map[int, SsaType]
    ssa_reference_ids: map[int, SsaType]
    ssa_collection_ids: map[int, SsaType]
    ssa_map_ids: map[int, SsaType]
    ssa_tagged_ids: map[int, int]
    ssa_primitive_ids: map[int, SsaType]

    fun ssa_begin_types() {
        ssa_aggregates.clear()
        ssa_fields.clear()
        ssa_record_ids.clear()
        ssa_memory_record_ids.clear()
        ssa_owned_record_ids.clear()
        ssa_owned_tagged_ids.clear()
        ssa_procedure_ids.clear()
        ssa_channel_ids.clear()
        ssa_channel_owner_ids.clear()
        ssa_task_ids.clear()
        ssa_reference_ids.clear()
        ssa_collection_ids.clear()
        ssa_map_ids.clear()
        ssa_tagged_ids.clear()
        ssa_primitive_ids.clear()
        ssa_primitive_ids[builtins.bool_id] = Ssa_Bool
        ssa_primitive_ids[builtins.int_id] = Ssa_Int
        ssa_primitive_ids[builtins.f32_id] = Ssa_F32
        ssa_primitive_ids[builtins.f64_id] = Ssa_F64
        ssa_primitive_ids[builtins.rune_id] = Ssa_Rune
        ssa_primitive_ids[builtins.u8_id] = Ssa_U8
        ssa_primitive_ids[builtins.f16_id] = Ssa_F16
        ssa_primitive_ids[builtins.i64_id] = Ssa_I64
        ssa_primitive_ids[builtins.u64_id] = Ssa_U64
        ssa_primitive_ids[builtins.i32_id] = Ssa_I32
        ssa_primitive_ids[builtins.u32_id] = Ssa_U32
    }

    fun kc_ssa_valid_type(id: int) -> bool {
        limit := int(Ssa_Type_Count)
        return id >= 0 && (id < limit || (id > limit && id <= limit + ssa_aggregates.len))
    }

    fun ssa_aggregate(t: SsaType) -> SsaAggregate = ssa_aggregates[int(t) - int(Ssa_Type_Count) - 1]

    // Each tag or primitive uses one private 64-bit bridge slot. A packet
    // requires two. An absent field has no storage and no read in the bridge.
    fun ssa_slots(t: SsaType) -> int {
        if int(t) > int(Ssa_Type_Count) {
            return ssa_aggregate(t).slots
        }
        if verify_option(t) {
            return 2
        }
        if ssa_result(t) {
            return verify_payload(t) == Ssa_No_Type ? 2 : 3
        }
        return t == Ssa_No_Type ? 0 : ssa_packet(t) ? 2 : 1
    }

    fun ssa_intern_tagged(payload, error_type: SsaType) -> SsaType {
        if int(payload) <= int(Ssa_Bool) && int(error_type) <= int(Ssa_Bool) {
            if error_type == Ssa_No_Type {
                return payload == Ssa_Int ? Ssa_Option_Int : Ssa_Option_Bool
            }
            return SsaType(int(Ssa_Result_Void_Int) + int(payload) * 2 + int(error_type) - 1)
        }
        key := int(payload) * 1048576 + int(error_type)
        if existing := ssa_tagged_ids.get(key) {
            return SsaType(existing)
        }
        slots := 1 + ssa_slots(payload) + ssa_slots(error_type)
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 || slots > 256 {
            return Ssa_No_Type
        }
        shape := error_type == Ssa_No_Type ? SsaShape.Optional : SsaShape.Result
        ssa_aggregates.push(SsaAggregate{shape: shape, payload: payload, error_type: error_type, slots: slots})
        ssa_tagged_ids[key] = id
        return SsaType(id)
    }

    fun ssa_record(t: SsaType) -> bool = int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Record

    // A memory record names caller-owned storage. It is never an SSA value;
    // unsupported owning members remain inaccessible rather than being copied.
    fun ssa_memory_record(t: SsaType) -> bool = int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Record_Memory

    fun ssa_record_storage(t: SsaType) -> bool = ssa_record(t) || ssa_memory_record(t)

    fun ssa_owned_tagged(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Owned_Tagged

    fun ssa_owned_record(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Owned_Record

    // Admit only fields with a zero initial value and structural cleanup.
    // Other owned fields keep their native constructor and destructor.
    fun ssa_local_record(t: SsaType, depth: int = 0) -> bool {
        if !ssa_memory_record(t) || depth > 24 {
            return false
        }
        for i in 0..ssa_aggregate(t).count {
            child := ssa_field(t, i)
            if ssa_numeric(child) || child == Ssa_Bool || child == Ssa_Text || ssa_packet(child) || ssa_plain_record(child) {
                continue
            }
            if verify_list(child) {
                element := verify_element(child)
                if ssa_numeric(element) || element == Ssa_Bool {
                    continue
                }
            }
            if !ssa_local_record(child, depth + 1) {
                return false
            }
        }
        return true
    }

    fun ssa_field(t: SsaType, index: int) -> SsaType {
        if !ssa_record_storage(t) {
            return Ssa_No_Type
        }
        record := ssa_aggregate(t)
        if index < 0 || index >= record.count {
            return Ssa_No_Type
        }
        return ssa_fields[record.first + index]
    }

    // Intern by nominal identity. Two equally laid out records are still
    // different Kontur types. Resolve the children before appending a single
    // contiguous member range so a nested declaration cannot split its parent.

    fun ssa_intern_record(native, depth: int) -> SsaType {
        if existing := ssa_record_ids.get(native) {
            return existing
        }
        count := kc_tc_type(native, 23)
        if count <= 0 || count > 128 || kc_tc_type(native, 3) != 0 || kc_tc_type(native, 4) != 0 ||
        kc_tc_type(native, 5) != 0 || kc_tc_type(native, 6) != 0 || kc_tc_type(native, 10) != 0 ||
        kc_tc_type(native, 17) != 0 || kc_tc_type(native, 18) != 0 || kc_tc_type(native, 20) != 0 ||
        kc_tc_type(native, 26) != 0 || kc_tc_type(native, 27) != 0 || kc_tc_type(native, 30) != 0 {
            return Ssa_No_Type
        }
        members: list[SsaType]
        slots := 0
        for index in 0..count {
            if kc_tc_field(native, index, 2) != 0 {
                return Ssa_No_Type
            }
            child := ssa_semantic_type(kc_tc_field(native, index, 0), depth + 1)
            slots += ssa_slots(child)
            if child == Ssa_No_Type || slots > 256 {
                return Ssa_No_Type
            }
            members.push(child)
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 {
            return Ssa_No_Type
        }
        record := SsaAggregate{shape: SsaShape.Record, native: native, slots: slots, first: ssa_fields.len, count: count}
        for t in &members {
            ssa_fields.push(t)
        }
        ssa_aggregates.push(record)
        ssa_record_ids[native] = SsaType(id)
        return SsaType(id)
    }

    fun ssa_list_field(native, depth: int) -> SsaType {
        if tc_kind(native) != TcTypeKind.List || kc_tc_type(native, 12) == 0 ||
        kc_tc_type(native, 13) != 0 || kc_tc_type(native, 17) != 0 || kc_tc_type(native, 18) != 0 {
            return Ssa_No_Type
        }
        item := ssa_semantic_type(kc_tc_type(native, 1), depth + 1)
        if ssa_fixed(item) {
            return SsaType(int(Ssa_I8_List) + int(item) - int(Ssa_I8))
        }
        switch item {
        case Ssa_Int:
            return Ssa_Int_List
        case Ssa_Bool:
            return Ssa_Bool_List
        case Ssa_F16:
            return Ssa_F16_List
        case Ssa_F32:
            return Ssa_F32_List
        case Ssa_F64:
            return Ssa_F64_List
        default:
            return Ssa_No_Type
        }
    }

    // Only the native ABI boundary asks for this storage type. Semantic value
    // lowering still rejects ownership, tagged unions and unsupported fields.
    fun ssa_intern_memory_record(native, depth: int) -> SsaType {
        if native == 0 || depth > 24 || tc_kind(native) != TcTypeKind.Struct {
            return Ssa_No_Type
        }
        plain := ssa_semantic_type(native, depth)
        if ssa_plain_record(plain) {
            return plain
        }
        if existing := ssa_memory_record_ids.get(native) {
            return existing
        }
        count := kc_tc_type(native, 23)
        if count <= 0 || count > 128 || kc_tc_type(native, 3) != 0 || kc_tc_type(native, 4) != 0 ||
        kc_tc_type(native, 5) != 0 || kc_tc_type(native, 6) != 0 || kc_tc_type(native, 10) != 0 ||
        kc_tc_type(native, 17) != 0 || kc_tc_type(native, 18) != 0 || kc_tc_type(native, 20) != 0 ||
        kc_tc_type(native, 26) != 0 || kc_tc_type(native, 27) != 0 || kc_tc_type(native, 30) != 0 {
            return Ssa_No_Type
        }
        members: list[SsaType]
        for index in 0..count {
            child_native := kc_tc_field(native, index, 0)
            child := ssa_semantic_type(child_native, depth + 1)
            if child_native == builtins.string_id {
                child = Ssa_Text
            } else if tc_kind(child_native) == TcTypeKind.List {
                child = ssa_list_field(child_native, depth + 1)
            }
            if !verify_list(child) && !ssa_numeric(child) && child != Ssa_Bool && child != Ssa_Text && !ssa_packet(child) && !ssa_plain_record(child) {
                child = ssa_intern_memory_record(child_native, depth + 1)
            }
            if kc_tc_field(native, index, 2) != 0 {
                child = Ssa_No_Type
            }
            members.push(child)
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 {
            return Ssa_No_Type
        }
        record := SsaAggregate{shape: SsaShape.Record_Memory, native: native, first: ssa_fields.len, count: count}
        for t in &members {
            ssa_fields.push(t)
        }
        ssa_aggregates.push(record)
        ssa_memory_record_ids[native] = SsaType(id)
        return SsaType(id)
    }

    fun kc_ssa_owned_record_type(native: int) -> int {
        if ssa_primitive_ids.len == 0 {
            ssa_begin_types()
        }
        storage := ssa_intern_memory_record(native, 0)
        if !ssa_local_record(storage) {
            return 0
        }
        if existing := ssa_owned_record_ids.get(int(storage)) {
            return int(existing)
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 {
            return 0
        }
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Owned_Record, payload: storage})
        ssa_owned_record_ids[int(storage)] = SsaType(id)
        return id
    }

    fun ssa_tagged_member(native, depth: int) -> SsaType {
        if native == builtins.string_id {
            return Ssa_Text
        }
        kind := tc_kind(native)
        if kind == TcTypeKind.List {
            return ssa_list_field(native, depth)
        }
        if kind == TcTypeKind.Map {
            return SsaType(kc_ssa_map(native))
        }
        if kc_tc_type(native, 12) != 0 {
            if kind == TcTypeKind.Struct {
                return SsaType(kc_ssa_owned_record_type(native))
            }
            return ssa_intern_owned_tagged(native, depth)
        }
        scalar := ssa_semantic_type(native, depth)
        return scalar == Ssa_Bool || ssa_numeric(scalar) ? scalar : Ssa_No_Type
    }

    // The MIR type describes the active variant and its ownership. The
    // native handle is used only by the backend to build the ABI bridge.
    fun ssa_intern_owned_tagged(native, depth: int) -> SsaType {
        if native == 0 || depth > 24 || kc_tc_type(native, 12) == 0 ||
        kc_tc_type(native, 13) != 0 || kc_tc_type(native, 17) != 0 {
            return Ssa_No_Type
        }
        kind := tc_kind(native)
        if kind != TcTypeKind.Option && kind != TcTypeKind.Result {
            return Ssa_No_Type
        }
        if existing := ssa_owned_tagged_ids.get(native) {
            return existing
        }
        child := kc_tc_type(native, 1)
        payload := ssa_tagged_member(child, depth + 1)
        if payload == Ssa_No_Type && (kind != TcTypeKind.Result || child != builtins.void_id) {
            return Ssa_No_Type
        }
        error_type := Ssa_No_Type
        if kind == TcTypeKind.Result {
            error_type = ssa_tagged_member(kc_tc_type(native, 2), depth + 1)
            if error_type == Ssa_No_Type {
                return Ssa_No_Type
            }
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 || (!ssa_owned_type(payload) && !ssa_owned_type(error_type)) {
            return Ssa_No_Type
        }
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Owned_Tagged, payload: payload, error_type: error_type, native: native})
        ssa_owned_tagged_ids[native] = SsaType(id)
        return SsaType(id)
    }

    fun ssa_task(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Task_Owner

    fun ssa_channel_view(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Channel_View

    fun ssa_channel_owner(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Channel_Owner

    fun ssa_channel(t: SsaType) -> bool = ssa_channel_view(t) || ssa_channel_owner(t)

    fun ssa_procedure(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Procedure

    fun ssa_procedure_argument(t: SsaType, index: int) -> SsaType {
        entry := ssa_aggregate(t)
        return ssa_fields[entry.first + index]
    }

    fun ssa_intern_procedure(native: int) -> SsaType {
        if kc_tc_type(native, 10) != 0 {
            return Ssa_No_Type
        }
        if existing := ssa_procedure_ids.get(native) {
            return existing
        }
        signature := kc_tc_type(native, 15)
        if signature == 0 {
            return Ssa_No_Type
        }
        result_native := kc_tc_proc(signature, 1)
        result := ssa_primitive_ids.get(result_native) or Ssa_No_Type
        if result != Ssa_Int && result != Ssa_Bool && result_native != builtins.void_id {
            return Ssa_No_Type
        }
        parameters: list[SsaType]
        for i in 0..kc_tc_proc(signature, 6) {
            argument := ssa_primitive_ids.get(kc_tc_parameter(signature, i, 0)) or Ssa_No_Type
            if (argument != Ssa_Int && argument != Ssa_Bool) ||
            kc_tc_parameter(signature, i, 1) == int(ParameterMode.Mutate) || kc_tc_parameter(signature, i, 2) != 0 {
                return Ssa_No_Type
            }
            parameters.push(argument)
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 {
            return Ssa_No_Type
        }
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Procedure, payload: result, native: native,
            first: ssa_fields.len, count: parameters.len})
        for argument in &parameters {
            ssa_fields.push(argument)
        }
        ssa_procedure_ids[native] = SsaType(id)
        return SsaType(id)
    }

    fun ssa_semantic_type(native, depth: int) -> SsaType {
        if native == 0 || depth > 24 {
            return Ssa_No_Type
        }
        if primitive := ssa_primitive_ids.get(native) {
            return primitive
        }
        if kc_tc_type(native, 12) != 0 || kc_tc_type(native, 13) != 0 {
            return Ssa_No_Type
        }
        kind := tc_kind(native)
        if kind == TcTypeKind.Procedure {
            return depth == 0 ? ssa_intern_procedure(native) : Ssa_No_Type
        }
        if kind == TcTypeKind.Int {
            bits := kc_tc_type(native, 14)
            width := bits == 8 ? 0 : bits == 16 ? 1 : bits == 32 ? 2 : bits == 64 ? 3 : -1
            if width >= 0 {
                base := kc_tc_type(native, 7) != 0 ? Ssa_I8 : Ssa_U8
                return SsaType(int(base) + width)
            }
        }
        if kc_tc_type(native, 5) != 0 {
            lane := ssa_primitive_ids.get(kc_tc_type(native, 1)) or Ssa_No_Type
            count := kc_tc_type(native, 8)
            for packet in & {Ssa_F32x4, Ssa_F64x2, Ssa_I32x4, Ssa_U32x4, Ssa_U64x2} {
                if count == ssa_lanes(packet) && lane == ssa_lane(packet) {
                    return packet
                }
            }
        }
        if kind == TcTypeKind.Struct {
            return ssa_intern_record(native, depth)
        }
        if kind == TcTypeKind.Result || kind == TcTypeKind.Option {
            child := kc_tc_type(native, 1)
            payload := ssa_semantic_type(child, depth + 1)
            if payload == Ssa_No_Type && (kind != TcTypeKind.Result || child != builtins.void_id) {
                return Ssa_No_Type
            }
            error_type := Ssa_No_Type
            if kind == TcTypeKind.Result {
                error_type = ssa_semantic_type(kc_tc_type(native, 2), depth + 1)
                if error_type == Ssa_No_Type {
                    return Ssa_No_Type
                }
            }
            return ssa_intern_tagged(payload, error_type)
        }
        return Ssa_No_Type
    }

    // The native storage of an optional or result contains inactive fields.
    // A simple memory load may not inspect them. Keep those reference types
    // out of the addressable subset until they have branch-aware loads.
    fun ssa_plain_record(t: SsaType) -> bool {
        if !ssa_record(t) {
            return false
        }
        for i in 0..ssa_aggregate(t).count {
            member := ssa_field(t, i)
            if !ssa_numeric(member) && member != Ssa_Bool && !ssa_packet(member) && !ssa_plain_record(member) {
                return false
            }
        }
        return true
    }

    fun ssa_read_reference(t: SsaType) -> bool =
    int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Read_Reference

    fun ssa_reference(t: SsaType, readonly: bool = false) -> SsaType {
        if readonly {
            if !ssa_numeric(t) && t != Ssa_Bool && t != Ssa_Text && !ssa_packet(t) &&
            !ssa_plain_record(t) && !ssa_memory_record(t) && !verify_list(t) {
                return Ssa_No_Type
            }
            key := -int(t)
            if existing := ssa_reference_ids.get(key) {
                return existing
            }
            id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
            if id >= 1048576 {
                return Ssa_No_Type
            }
            ssa_aggregates.push(SsaAggregate{shape: SsaShape.Read_Reference, payload: t})
            ssa_reference_ids[key] = SsaType(id)
            return SsaType(id)
        }
        if ssa_fixed(t) {
            return SsaType(int(Ssa_I8_Ref) + int(t) - int(Ssa_I8))
        }
        if ssa_packet(t) {
            return SsaType(int(Ssa_F32x4_Ref) + int(t) - int(Ssa_F32x4))
        }
        switch t {
        case Ssa_Bool:
            return Ssa_Bool_Ref
        case Ssa_Int:
            return Ssa_Int_Ref
        case Ssa_F16:
            return Ssa_F16_Ref
        case Ssa_F32:
            return Ssa_F32_Ref
        case Ssa_F64:
            return Ssa_F64_Ref
        }
        if existing := ssa_reference_ids.get(int(t)) {
            return existing
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 || (!ssa_plain_record(t) && !ssa_memory_record(t) && t != Ssa_Text && !verify_list(t)) {
            return Ssa_No_Type
        }
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Reference, payload: t})
        ssa_reference_ids[int(t)] = SsaType(id)
        return SsaType(id)
    }

    // A list and a fixed array use the same element operations, but only
    // the former owns a descriptor. Array extents belong to the place.
    fun ssa_map(t: SsaType) -> bool = int(t) > int(Ssa_Type_Count) && ssa_aggregate(t).shape == SsaShape.Map

    fun ssa_map_key(t: SsaType) -> SsaType = ssa_map(t) ? ssa_aggregate(t).error_type : Ssa_No_Type

    fun kc_ssa_map(native: int) -> int {
        if ssa_primitive_ids.len == 0 {
            ssa_begin_types()
        }
        if existing := ssa_map_ids.get(native) {
            return int(existing)
        }
        if tc_kind(native) != TcTypeKind.Map || kc_tc_type(native, 13) != 0 {
            return 0
        }
        key_native := kc_tc_type(native, 2)
        key := key_native == builtins.string_id ? Ssa_Text_View : ssa_semantic_type(key_native, 0)
        item := ssa_semantic_type(kc_tc_type(native, 1), 0)
        key64 := key == Ssa_Int || key == Ssa_I64 || key == Ssa_U64
        item64 := item == Ssa_Int || item == Ssa_I64 || item == Ssa_U64
        if (!key64 && key != Ssa_Text_View) || (!item64 && item != Ssa_Bool) {
            return 0
        }
        id := int(Ssa_Type_Count) + ssa_aggregates.len + 1
        if id >= 1048576 {
            return 0
        }
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Map, native: native, payload: item, error_type: key})
        ssa_map_ids[native] = SsaType(id)
        return id
    }

    fun ssa_packet(t: SsaType) -> bool = int(t) >= int(Ssa_F32x4) && int(t) <= int(Ssa_U64x2)

    fun ssa_lane(t: SsaType) -> SsaType {
        switch t {
        case Ssa_F32x4:
            return Ssa_F32
        case Ssa_F64x2:
            return Ssa_F64
        case Ssa_I32x4:
            return Ssa_I32
        case Ssa_U32x4:
            return Ssa_U32
        case Ssa_U64x2:
            return Ssa_U64
        }
        return Ssa_No_Type
    }

    fun ssa_lanes(t: SsaType) -> int = (t == Ssa_F64x2 || t == Ssa_U64x2) ? 2 : 4

    fun ssa_mask(t: SsaType) -> SsaType = ssa_lanes(t) == 2 ? Ssa_U64x2 : Ssa_U32x4

    fun ssa_fixed(t: SsaType) -> bool = int(t) >= int(Ssa_I8) && int(t) <= int(Ssa_Rune)

    fun ssa_integer(t: SsaType) -> bool = t == Ssa_Int || ssa_fixed(t)

    fun ssa_unsigned(t: SsaType) -> bool = int(t) >= int(Ssa_U8) && int(t) <= int(Ssa_U64)

    fun ssa_bits(t: SsaType) -> int {
        switch t {
        case Ssa_F32x4, Ssa_F64x2, Ssa_I32x4, Ssa_U32x4, Ssa_U64x2:
            return 128
        case Ssa_I8, Ssa_U8:
            return 8
        case Ssa_I16, Ssa_U16, Ssa_F16:
            return 16
        case Ssa_I32, Ssa_U32, Ssa_Rune, Ssa_F32:
            return 32
        }
        return 64
    }

    fun ssa_float(t: SsaType) -> bool = t == Ssa_F32 || t == Ssa_F64

