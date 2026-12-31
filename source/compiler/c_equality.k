fun cp_plain_equal(type_id: int, left, right: &string) -> string {
    kind := tc_kind(type_id)
    if tc_half(type_id) {
        return "(k_f16_to({left}) == k_f16_to({right}))"
    }
    if kind == TcTypeKind.Handle {
        return "k_handle_eq({left}, {right})"
    }
    if tc_algebra(type_id) {
        return "{cp_type(type_id)}_eq({left}, {right})"
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Union {
        return "keq_{cp_type(type_id)}({left}, {right})"
    }
    return "(({left}) == ({right}))"
}

fun cp_value_equal(type_id: int, left, right: &string) -> string {
    if type_id == builtins.string_id {
        return "k_str_eq(k_String_view({left}), k_String_view({right}))"
    }
    if tc_string(type_id) {
        return "k_str_eq({left}, {right})"
    }
    if kc_tc_type(ti_unview(type_id), 32) != 0 {
        return "kvalue_eq_{cp_type(type_id)}({left}, {right})"
    }
    return cp_plain_equal(type_id, left, right)
}

// Compare only live fields, never struct padding, spare list capacity or
// unused lanes in the last AoSoA block.
fun cp_equality(output, type_id: int) {
    if kc_tc_type(type_id, 32) == 0 {
        return
    }
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    kind := tc_kind(type_id)
    cp_put(output, "static inline K_UNUSED bool kvalue_eq_{name}({name} a, {name} b) {{ (void)a; (void)b;\n")
    switch kind {
    case TcTypeKind.Shared:
        // Only standard handle leases have identity equality.
        cp_put(output, "return a.p == b.p;\n")
    case TcTypeKind.List, TcTypeKind.Array:
        dynamic := kind == TcTypeKind.List
        if dynamic {
            cp_put(output, "if (a.len != b.len) return false;\n")
        }
        length := dynamic ? "a.len" : "{kc_tc_type(type_id, 8)}"
        cp_put(output, "for (k_int i = 0; i < {length}; i++) {{\n")
        if kc_tc_type(type_id, 18) != 0 {
            block := kc_ce_type(type_id, 1)
            for index in 0..kc_tc_type(element, 23) {
                field := cp_name(CpName.Field, element, index)
                access := block != 0 ? "blocks[(u64)i / {block}].{field}[(u64)i % {block}]" : "{field}[i]"
                same := cp_value_equal(kc_tc_field(element, index, 0), "a.{access}", "b.{access}")
                cp_put(output, "if (!({same})) return false;\n")
            }
        } else {
            member := dynamic ? "data" : "a"
            same := cp_value_equal(element, "a.{member}[i]", "b.{member}[i]")
            cp_put(output, "if (!({same})) return false;\n")
        }
        cp_put(output, "}} return true;\n")
    case TcTypeKind.Option:
        same := cp_value_equal(element, "a.value", "b.value")
        cp_put(output, "return a.ok == b.ok && (!a.ok || {same});\n")
    case TcTypeKind.Result:
        value := element == builtins.void_id ? "true" : cp_value_equal(element, "a.data.value", "b.data.value")
        failure := cp_value_equal(kc_tc_type(type_id, 2), "a.data.error", "b.data.error")
        cp_put(output, "return a.ok == b.ok && (a.ok ? {value} : {failure});\n")
    case TcTypeKind.Union:
        cp_put(output, "if (a.tag != b.tag) return false;\nswitch (a.tag) {{ case 0: return true;\n")
        for index in 0..kc_tc_type(type_id, 19) {
            same := cp_value_equal(kc_tc_item(6, type_id, index), "a.u.v{index}", "b.u.v{index}")
            cp_put(output, "case {index + 1}: return {same};\n")
        }
        cp_put(output, "default: return false; }}\n")
    default:
        for index in 0..kc_tc_type(type_id, 23) {
            field := cp_name(CpName.Field, type_id, index)
            same := cp_value_equal(kc_tc_field(type_id, index, 0), "a.{field}", "b.{field}")
            cp_put(output, "if (!({same})) return false;\n")
        }
        cp_put(output, "return true;\n")
    }
    cp_put(output, "}}\n")
}

fun cp_plain_hash(type_id: int, expression: &string) -> string {
    kind := tc_kind(type_id)
    if tc_half(type_id) {
        return "k_hash_f64((double)k_f16_to({expression}))"
    }
    if kind == TcTypeKind.Handle {
        return "k_hash_u64(((u64)({expression}).index << 32) | ({expression}).gen)"
    }
    if (kind == TcTypeKind.Struct || kind == TcTypeKind.Union) && !tc_algebra(type_id) {
        return "khash_{cp_type(type_id)}({expression})"
    }
    if kind == TcTypeKind.Struct {
        hash: string = "0"
        for index in 0..kc_tc_type(type_id, 23) {
            field := tc_text(15, type_id, index)
            part := cp_plain_hash(kc_tc_field(type_id, index, 0), "({expression}).{field}")
            hash = "k_hash_mix({hash}, {part})"
        }
        return hash
    }
    if kind == TcTypeKind.Float {
        return "k_hash_f64((double)({expression}))"
    }
    return "k_hash_u64((u64)({expression}))"
}

fun cp_key_hash(type_id: int, expression: &string) -> string {
    if type_id == builtins.string_id {
        return "k_hash_str(k_String_view({expression}))"
    }
    if kc_tc_type(type_id, 35) != 0 {
        return "kkey_hash_{cp_type(type_id)}({expression})"
    }
    return cp_plain_hash(type_id, expression)
}

fun cp_hash_body(output, type_id: int) {
    if kc_tc_type(type_id, 35) == 0 {
        return
    }
    name := cp_type(type_id)
    kind := tc_kind(type_id)
    element := kc_tc_type(type_id, 1)
    cp_put(output, "static inline K_UNUSED u64 kkey_hash_{name}({name} a) {{ (void)a;\n")
    switch kind {
    case TcTypeKind.Union:
        cp_put(output, "switch (a.tag) {{ case 0: return k_hash_u64(0);\n")
        for index in 0..kc_tc_type(type_id, 19) {
            hash := cp_key_hash(kc_tc_item(6, type_id, index), "a.u.v{index}")
            cp_put(output, "case {index + 1}: return k_hash_mix(k_hash_u64({index + 1}), {hash});\n")
        }
        cp_put(output, "default: return k_hash_u64((u64)a.tag); }}\n")
    case TcTypeKind.Result:
        yes := element == builtins.void_id ? "k_hash_u64(0)" : cp_key_hash(element, "a.data.value")
        no := cp_key_hash(kc_tc_type(type_id, 2), "a.data.error")
        cp_put(output, "return a.ok ? k_hash_mix(k_hash_u64(1), {yes}) : k_hash_mix(k_hash_u64(2), {no});\n")
    case TcTypeKind.Option:
        hash := cp_key_hash(element, "a.value")
        cp_put(output, "return a.ok ? k_hash_mix(k_hash_u64(1), {hash}) : k_hash_u64(0);\n")
    default:
        cp_put(output, "u64 h = 0;\n")
        if kind == TcTypeKind.Array {
            hash := cp_key_hash(element, "a.a[i]")
            cp_put(output, "for (k_int i = 0; i < {kc_tc_type(type_id, 8)}; i++) h = k_hash_mix(h, {hash});\n")
        } else {
            for index in 0..kc_tc_type(type_id, 23) {
                hash := cp_key_hash(kc_tc_field(type_id, index, 0), "a.{cp_name(CpName.Field, type_id, index)}")
                cp_put(output, "h = k_hash_mix(h, {hash});\n")
            }
        }
        cp_put(output, "return h;\n")
    }
    cp_put(output, "}}\n")
}

fun cp_plain_support(output, type_id: int) {
    if tc_algebra(type_id) || !tc_plain_value(type_id) {
        return
    }
    name := cp_type(type_id)
    if tc_kind(type_id) == TcTypeKind.Union {
        cp_put(output, "static inline K_UNUSED bool keq_{name}({name} a, {name} b) {{ if (a.tag != b.tag) return false; switch(a.tag) {{ case 0: return true;")
        for index in 0..kc_tc_type(type_id, 19) {
            same := cp_plain_equal(kc_tc_item(6, type_id, index), "a.u.v{index}", "b.u.v{index}")
            cp_put(output, " case {index + 1}: return {same};")
        }
        cp_put(output, " default: return false; }} }}\n")
        cp_put(output, "static inline K_UNUSED u64 khash_{name}({name} a) {{ switch(a.tag) {{ case 0: return k_hash_u64(0);")
        for index in 0..kc_tc_type(type_id, 19) {
            hash := cp_plain_hash(kc_tc_item(6, type_id, index), "a.u.v{index}")
            cp_put(output, " case {index + 1}: return k_hash_mix(k_hash_u64({index + 1}), {hash});")
        }
        cp_put(output, " default: return k_hash_u64((u64)a.tag); }} }}\n")
        return
    }
    count := kc_tc_type(type_id, 23)
    cp_put(output, "static inline K_UNUSED bool keq_{name}({name} a, {name} b) {{ (void)a; (void)b; return ")
    for index in 0..count {
        if index != 0 {
            cp_put(output, " && ")
        }
        field := cp_name(CpName.Field, type_id, index)
        cp_put(output, cp_plain_equal(kc_tc_field(type_id, index, 0), "a.{field}", "b.{field}"))
    }
    if count == 0 {
        cp_put(output, "true")
    }
    cp_put(output, "; }}\n")
    cp_put(output, "static inline K_UNUSED u64 khash_{name}({name} a) {{\n\t(void)a;\n\tu64 h = 0;\n")
    for index in 0..count {
        hash := cp_plain_hash(kc_tc_field(type_id, index, 0), "a.{cp_name(CpName.Field, type_id, index)}")
        cp_put(output, "\th = k_hash_mix(h, {hash});\n")
    }
    cp_put(output, "\treturn h;\n}}\n")
}

