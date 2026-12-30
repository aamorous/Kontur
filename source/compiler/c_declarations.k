fun cp_enum(output, type_id: int) {
    name := cp_type(type_id)
    base := kc_ce_type(type_id, 2)
    count := kc_tc_type(type_id, 11)
    if base != 0 {
        cp_put(output, "typedef {cp_type(base)} {name};\n")
        for i in 0..count {
            variant := cp_name(CpName.Variant, type_id, i)
            cp_put(output, "#define {variant} {cp_name(CpName.EnumNumber, type_id, i)}\n")
        }
    } else {
        cp_put(output, "typedef enum {{")
        for i in 0..count {
            if i != 0 {
                cp_put(output, ",")
            }
            variant := cp_name(CpName.Variant, type_id, i)
            cp_put(output, " {variant} = {kc_tc_item(7, type_id, i)}")
        }
        cp_put(output, " }} {name};\n")
    }
    cp_put(output, "static K_UNUSED const k_str kE_{name}_names[] = {{")
    for i in 0..count {
        if i != 0 {
            cp_put(output, ", ")
        }
        cp_put(output, "K_STR_INIT(\"{cp_name(CpName.VariantName, type_id, i)}\")")
    }
    cp_put(output, "}};\nstatic K_UNUSED const {name} kE_{name}_values[] = {{")
    for i in 0..count {
        if i != 0 {
            cp_put(output, ", ")
        }
        cp_put(output, cp_name(CpName.EnumNumber, type_id, i))
    }
    cp_put(output, "}};\n")
    if kc_tc_type(type_id, 33) != 0 {
        cp_put(output, "static inline K_UNUSED int kE_{name}_index(int64_t v) {{\n\tswitch (v) {{\n")
        for i in 0..count {
            cp_put(output, "\tcase {cp_name(CpName.SignedNumber, type_id, i)}: return {i};\n")
        }
        cp_put(output, "\t}}\n\treturn -1;\n}}\n")
        cp_put(output, "static inline K_UNUSED k_str kE_{name}_name({name} v) {{\n\tint i = kE_{name}_index((int64_t)v);\n\tif (i >= 0) return kE_{name}_names[i];\n\treturn K_STR(\"?\");\n}}\n")
        label := cp_name(CpName.Escaped, tc_native_text(tc_name(type_id)))
        // Signed negatives and the upper half of u64 have identical bits.
        // Resolve their sign before matching the declared variant numbers.
        mismatch := cg_signed(type_id) ? "is_unsigned" : "!is_unsigned"
        cp_put(output, "static inline K_UNUSED {name} kE_{name}_check(int64_t v, bool is_unsigned, const char *where) {{\n\tif ((v < 0 && {mismatch}) || kE_{name}_index(v) < 0) k_enum_panic(where, v, -1, \"{label}\", is_unsigned);\n\treturn ({name})v;\n}}\n")
    } else {
        cp_put(output, "static inline K_UNUSED k_str kE_{name}_name({name} v) {{\n\tif ((unsigned)v < {count}) return kE_{name}_names[v];\n\treturn K_STR(\"?\");\n}}\n")
    }
}

fun cp_callback_type(output, type_id: int) {
    count := kc_tc_proc(kc_tc_type(type_id, 15), 6)
    cp_put(output, "typedef {cp_callback_result(type_id)} (*{cp_type(type_id)})(")
    if count == 0 {
        cp_put(output, "void")
    }
    for index in 0..count {
        if index != 0 {
            cp_put(output, ", ")
        }
        cp_put(output, cp_callback_parameter(type_id, index))
    }
    cp_put(output, ");\n")
}

fun cp_pointer_fields(output, type_id: int) {
    kind := tc_kind(type_id)
    if kind != TcTypeKind.List && kind != TcTypeKind.Box {
        return
    }
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    if kind == TcTypeKind.Box {
        cp_put(output, "struct {name} {{ {cp_type(element)} *p; }};\n")
    } else if kc_ce_type(type_id, 1) != 0 {
        cp_put(output, "typedef struct {name}_Block {name}_Block;\nstruct {name} {{ {name}_Block *blocks; k_int len, cap; }};\n")
    } else if kc_tc_type(type_id, 18) != 0 {
        cp_put(output, "struct {name} {{")
        for index in 0..kc_tc_type(element, 23) {
            column := cp_type(kc_tc_field(element, index, 0))
            cp_put(output, " {column} *{cp_name(CpName.Field, element, index)};")
        }
        cp_put(output, " k_int len, cap; }};\n")
    } else {
        cp_put(output, "struct {name} {{ {cp_type(element)} *data; k_int len, cap; k_ArenaS *in; }};\n")
    }
}

fun cp_tiles(output, type_id: int) {
    tile := kc_ce_type(type_id, 1)
    if tile == 0 {
        return
    }
    element := kc_tc_type(type_id, 1)
    cp_put(output, "struct {cp_type(type_id)}_Block {{")
    for index in 0..kc_tc_type(element, 23) {
        column := cp_type(kc_tc_field(element, index, 0))
        cp_put(output, " {column} {cp_name(CpName.Field, element, index)}[{tile}];")
    }
    cp_put(output, " }};\n")
}

fun cp_assert_layout(output, type_id, index: int) {
    if !tc_constant_layout(type_id) {
        return
    }
    layout := ce_layout(type_id)
    if layout.size < 2147483647 {
        name := cp_type(type_id)
        cp_put(output, "typedef char __kontur_layout_{index}[(sizeof({name}) == {layout.size} && offsetof(struct {{ char c; {name} v; }}, v) == {layout.align}) ? 1 : -1];\n")
    }
}

fun cp_union_access(output, type_id: int) {
    name := cp_type(type_id)
    count := kc_tc_type(type_id, 19)
    owning := kc_tc_type(type_id, 12) != 0
    if owning {
        cp_put(output, "static void {cp_name(CpName.Drop, type_id)}({name} *x);\n")
    }
    cp_put(output, "static inline K_UNUSED void *{name}_ref({name} *p, k_int variant) {{ if (p->tag != variant + 1) return NULL; switch(variant) {{")
    for index in 0..count {
        cp_put(output, "case {index}: return &p->u.v{index};")
    }
    cp_put(output, "default: return NULL;}} }}\n")
    for index in 0..count {
        opt := ti_existing_option(kc_tc_item(6, type_id, index))
        if opt == 0 {
            continue
        }
        payload := cp_type(opt)
        cp_put(output, "static inline K_UNUSED {payload} {name}_get{index}({name} *p) {{ {payload} r = {{0}}; if (p->tag == {index + 1}) {{ r.ok = true; r.value = p->u.v{index}; }} return r; }}\n")
        cp_put(output, "static inline K_UNUSED {payload} {name}_take{index}({name} *p, {name} replacement) {{ {payload} r = {name}_get{index}(p); if (r.ok) *p = replacement;")
        if owning {
            cp_put(output, " else {cp_name(CpName.Drop, type_id)}(&replacement);")
        }
        cp_put(output, " return r; }}\n")
    }
}

fun cp_enum_parse(output, type_id, element: int) {
    name, tag := cp_type(type_id), cp_type(element)
    signed := kc_tc_type(element, 7) != 0
    for mode in 0..3 {
        suffix := mode == 0 ? "s" : mode == 1 ? "i" : "u"
        input := mode == 0 ? "k_str" : mode == 1 ? "i64" : "u64"
        cp_put(output, "static inline K_UNUSED {name} kE_{tag}_parse_{suffix}({input} x) {{")
        for index in 0..kc_tc_type(element, 11) {
            number := cp_name(CpName.EnumNumber, element, index)
            if mode == 0 {
                cp_put(output, "if (k_str_eq(x, kE_{tag}_names[{index}])) return ({name}){{.value = {number}, .ok = true}};")
            } else if mode == 1 || !signed || kc_tc_item(7, element, index) >= 0 {
                guard := mode == 1 && !signed ? "x >= 0 && " : ""
                cp_put(output, "if ({guard}x == ({input}){number}) return ({name}){{.value = {number}, .ok = true}};")
            }
        }
        cp_put(output, "return ({name}){{0}};}}\n")
    }
}

fun cp_types(output: int) {
    for index in 0..cp_count(CpTable.Enums) {
        cp_enum(output, cp_item(CpTable.Enums, index))
    }
    count := cp_count(CpTable.Types)
    for index in 0..count {
        if kc_tc_type(cp_item(CpTable.Types, index), 5) != 0 {
            cp_include(output, "runtime/simd.h", false)
            break
        }
    }
    for index in 0..count {
        type_id := cp_item(CpTable.Types, index)
        if kc_tc_type(type_id, 30) == 0 && kc_tc_type(type_id, 5) == 0 {
            name := cp_type(type_id)
            cp_put(output, "typedef struct {name} {name};\n")
        }
    }
    for index in 0..cp_count(CpTable.Signatures) {
        cp_callback_type(output, cp_item(CpTable.Signatures, index))
    }
    // Pointer-only declarations break recursive type dependencies. Emit
    // by-value dependencies next and verify the target C compiler's layout.
    for index in 0..count {
        cp_pointer_fields(output, cp_item(CpTable.Types, index))
    }
    emitted: map[int, bool]
    for index in 0..count {
        cp_type_body(output, cp_item(CpTable.Types, index), *emitted)
    }
    for index in 0..count {
        cp_tiles(output, cp_item(CpTable.Types, index))
    }
    for index in 0..count {
        cp_assert_layout(output, cp_item(CpTable.Types, index), index)
    }
    for index in 0..count {
        type_id := cp_item(CpTable.Types, index)
        if kc_tc_type(type_id, 32) != 0 {
            name := cp_type(type_id)
            cp_put(output, "static inline K_UNUSED bool kvalue_eq_{name}({name} a, {name} b);\n")
        }
        if kc_tc_type(type_id, 35) != 0 {
            name := cp_type(type_id)
            cp_put(output, "static inline K_UNUSED u64 kkey_hash_{name}({name} a);\n")
        }
    }
    for index in 0..count {
        cp_equality(output, cp_item(CpTable.Types, index))
    }
    for index in 0..count {
        cp_hash_body(output, cp_item(CpTable.Types, index))
    }
    for index in 0..count {
        type_id := cp_item(CpTable.Types, index)
        if tc_kind(type_id) == TcTypeKind.Union {
            cp_union_access(output, type_id)
        }
        if tc_kind(type_id) == TcTypeKind.Option && tc_kind(kc_tc_type(type_id, 1)) == TcTypeKind.Enum {
            cp_enum_parse(output, type_id, kc_tc_type(type_id, 1))
        }
    }
}

