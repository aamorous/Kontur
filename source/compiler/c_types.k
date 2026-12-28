fun kc_cp_by_value(type_id: int) -> bool {
    part switch tc_kind(type_id) {
    case TcTypeKind.Struct, TcTypeKind.Tuple, TcTypeKind.Array, TcTypeKind.Option, TcTypeKind.Result,
        TcTypeKind.Union, TcTypeKind.Map, TcTypeKind.Pool, TcTypeKind.View:
        return true
    }
    return false
}

fun cp_body_first(type_id: int) -> bool {
    part switch tc_kind(type_id) {
    case TcTypeKind.Thread, TcTypeKind.Channel, TcTypeKind.Mutex, TcTypeKind.Atomic, TcTypeKind.Future, TcTypeKind.Shared:
        return true
    }
    return kc_cp_by_value(type_id)
}

fun cp_record(output, type_id: int, name: &string) {
    packed := kc_tc_type(type_id, 20) != 0
    if packed {
        cp_put(output, "#if !defined(__XCC)\n#pragma pack(push, 1)\n#endif\n")
    }
    cp_put(output, "struct {name} {{")
    alignment := kc_ce_type(type_id, 0)
    count := kc_tc_type(type_id, 23)
    for index in 0..count {
        field_align := kc_ce_field(type_id, index, 1)
        if index == 0 && field_align == 0 {
            field_align = alignment
        }
        if field_align != 0 {
            cp_put(output, " K_ALIGN({field_align})")
        }
        field_type := cp_type(kc_tc_field(type_id, index, 0))
        cp_put(output, " {field_type} {cp_name(CpName.Field, type_id, index)};")
    }
    if count == 0 && alignment != 0 {
        cp_put(output, " K_ALIGN({alignment})")
    }
    if kc_tc_type(type_id, 26) != 0 {
        cp_put(output, " bool __kontur_live;")
    } else if count == 0 {
        cp_put(output, " char _empty;")
    }
    if packed {
        cp_put(output, " }}\n#if defined(__XCC)\n__attribute__((packed))\n#endif\n;\n#if !defined(__XCC)\n#pragma pack(pop)\n#endif\n")
    } else {
        cp_put(output, " }};\n")
    }
}

fun cp_type_body(output, type_id: int, emitted: *map[int, bool]) {
    if type_id == 0 || !cp_body_first(type_id) || emitted.has(type_id) ||
    kc_tc_type(type_id, 30) != 0 || tc_algebra(type_id) || kc_tc_type(type_id, 5) != 0 {
        return
    }
    emitted[type_id] = true
    element := kc_tc_type(type_id, 1)
    key := kc_tc_type(type_id, 2)
    kind := tc_kind(type_id)
    part switch kind {
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for i in 0..kc_tc_type(type_id, 23) {
            cp_type_body(output, kc_tc_field(type_id, i, 0), *emitted)
        }
    case TcTypeKind.Union:
        for i in 0..kc_tc_type(type_id, 19) {
            cp_type_body(output, kc_tc_item(6, type_id, i), *emitted)
        }
    case TcTypeKind.Result:
        cp_type_body(output, element, *emitted)
        cp_type_body(output, key, *emitted)
    case TcTypeKind.Map:
        cp_type_body(output, key, *emitted)
        cp_type_body(output, element, *emitted)
    case TcTypeKind.Array, TcTypeKind.Option, TcTypeKind.Mutex, TcTypeKind.Shared, TcTypeKind.Pool:
        cp_type_body(output, element, *emitted)
    }
    name := cp_type(type_id)
    part switch kind {
    case TcTypeKind.View:
        cp_put(output, "struct {name} {{ {cp_type(element)} *p; }};\n")
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        cp_record(output, type_id, &name)
    case TcTypeKind.Array:
        // Empty metadata still needs one legal C99 cell.
        length := kc_tc_type(type_id, 8)
        cells := length == 0 ? 1 : length
        cp_put(output, "struct {name} {{ {cp_type(element)} a[{cells}]; }};\n")
    case TcTypeKind.Option:
        cp_put(output, "struct {name} {{ {cp_type(element)} value; bool ok; }};\n")
    case TcTypeKind.Result:
        cp_put(output, "struct {name} {{ bool ok; union {{")
        if element != builtins.void_id {
            cp_put(output, " {cp_type(element)} value;")
        }
        cp_put(output, " {cp_type(key)} error; }} data; }};\n")
    case TcTypeKind.Thread:
        cp_put(output, "struct {name} {{ k_thread_id th; void *frame; bool live; }};\n")
    case TcTypeKind.Channel, TcTypeKind.Future:
        cp_put(output, "struct {name} {{ k_Chan *p; }};\n")
    case TcTypeKind.Mutex, TcTypeKind.Shared:
        reader := kind == TcTypeKind.Mutex && kc_tc_type(type_id, 36) != 0 ? "k_RW rw; " : ""
        cp_put(output, "typedef struct {{ k_Lock l; {reader}{cp_type(element)} value; }} {name}B;\nstruct {name} {{ {name}B *p; }};\n")
    case TcTypeKind.Atomic:
        cp_put(output, "typedef struct {{ int refs; {cp_type(element)} v; }} {name}B;\nstruct {name} {{ {name}B *p; }};\n")
    case TcTypeKind.Pool:
        cp_put(output, "typedef struct {{ {cp_type(element)} value; u32 gen; int32_t next; }} {name}E;\n")
        cp_put(output, "struct {name} {{ {name}E *e; k_int len, used, cap; int32_t free_; u32 salt; }};\n")
    case TcTypeKind.Map:
        cached := tc_kind(key) == TcTypeKind.Int ? "" : " u64 hash;"
        cp_put(output, "typedef struct {{ {cp_type(key)} key; {cp_type(element)} value;{cached} }} {name}E;\n")
        cp_put(output, "struct {name} {{ {name}E *e; k_int len, cap, nslot, ndel; int32_t *slot; k_ArenaS *in; }};\n")
    case TcTypeKind.Union:
        cp_put(output, "struct {name} {{ k_int tag; union {{")
        for index in 0..kc_tc_type(type_id, 19) {
            cp_put(output, " {cp_type(kc_tc_item(6, type_id, index))} v{index};")
        }
        cp_put(output, " }} u; }};\n")
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Union {
        cp_plain_support(output, type_id)
    }
}

