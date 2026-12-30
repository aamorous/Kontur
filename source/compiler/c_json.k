fun cp_json_condition(type_id: int, expr: &string) -> string {
    switch tc_kind(type_id) {
    case TcTypeKind.Bool:
        return expr.clone()
    case TcTypeKind.Str, TcTypeKind.String, TcTypeKind.List, TcTypeKind.Map:
        return "{expr}.len > 0"
    case TcTypeKind.Option:
        return "{expr}.ok"
    case TcTypeKind.Float:
        return "{cp_float_value(type_id, expr)} != 0"
    default:
        return "{expr} != 0"
    }
}

fun cp_json_plain(key: &string) -> bool {
    for ch in &key {
        if ch < 32 || ch == '"' || ch == '\\' {
            return false
        }
    }
    return true
}

fun cp_json_encode(output, type_id: int) {
    part_name := cp_name(CpName.TypePart, type_id)
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    indent := "ind >= 0 ? ind + 1 : -1"
    cp_put(output, "static void kje_{part_name}(k_Text *t, const {name} *x, int ind) {{\n\t(void)ind;\n")
    if ti_is_raw(type_id) {
        cp_put(output, "\tk_json_put_raw(t, k_String_view(x->{cp_name(CpName.Field, type_id, 0)}));\n")
    } else {
        switch tc_kind(type_id) {
        case TcTypeKind.Int:
            if kc_tc_type(type_id, 7) != 0 {
                cp_put(output, "\tk_text_int(t, (i64)*x);\n")
            } else {
                cp_put(output, "\tk_text_uint(t, (u64)*x);\n")
            }
        case TcTypeKind.Float:
            number := cp_float_value(type_id, "*x")
            narrow := kc_tc_type(type_id, 14) <= 32 ? "true" : "false"
            cp_put(output, "\tk_json_put_f64(t, (f64){number}, {narrow});\n")
        case TcTypeKind.Bool:
            cp_put(output, "\tk_text_put(t, *x ? \"true\" : \"false\", *x ? 4 : 5);\n")
        case TcTypeKind.String:
            cp_put(output, "\tk_json_put_str(t, k_String_view(*x));\n")
        case TcTypeKind.Str:
            cp_put(output, "\tk_json_put_str(t, *x);\n")
        case TcTypeKind.Enum:
            cp_put(output, "\tk_json_put_str(t, kE_{name}_name(*x));\n")
        case TcTypeKind.Set:
            cp_put(output, "\tk_text_put(t, \"[\", 1);\n\tbool first = true;\n\tfor (int i = 0; i < {kc_tc_type(element, 11)}; i++) {{\n\t\tif (!((*x >> i) & 1)) continue;\n\t\tif (!first) k_text_put(t, \",\", 1);\n\t\tfirst = false;\n\t\tk_json_put_str(t, kE_{cp_type(element)}_names[i]);\n\t}}\n\tk_text_put(t, \"]\", 1);\n")
        case TcTypeKind.Struct:
            cp_put(output, "\tk_text_put(t, \"{{\", 1);\n\tbool first = true;\n\t(void)first;\n")
            for i in 0..kc_tc_type(type_id, 23) {
                if tc_json_skip(type_id, i) {
                    continue
                }
                ft := kc_tc_field(type_id, i, 0)
                expr := "x->{cp_name(CpName.Field, type_id, i)}"
                condition: string = "1"
                if kc_tc_field(type_id, i, 3) != 0 {
                    condition = cp_json_condition(ft, &expr)
                }
                cp_put(output, "\tif ({condition}) {{\n\t\tif (!first) k_text_put(t, \",\", 1);\n\t\tfirst = false;\n")
                key := tc_text(20, type_id, i)
                if cp_json_plain(&key) {
                    n := key.len + 3
                    cp_put(output, "\t\tk_json_nl(t, {indent});\n\t\tk_text_put(t, \"\\\"{cp_escape(&key)}\\\": \", ind >= 0 ? {n + 1} : {n});\n")
                } else {
                    cp_put(output, "\t\tk_json_nl(t, {indent});\n\t\tk_json_put_str(t, K_STR(\"{cp_escape(tc_text(20, type_id, i))}\"));\n\t\tk_text_put(t, ind >= 0 ? \": \" : \":\", ind >= 0 ? 2 : 1);\n")
                }
                cp_put(output, "\t\tkje_{cp_name(CpName.TypePart, ft)}(t, &{expr}, {indent});\n\t}}\n")
            }
            cp_put(output, "\tif (!first) k_json_nl(t, ind);\n")
            cp_put(output, "\tk_text_put(t, \"}}\", 1);\n")
        case TcTypeKind.List, TcTypeKind.Array:
            n, item := cp_collection(type_id)
            cp_put(output, "\tk_text_put(t, \"[\", 1);\n\tfor (k_int i = 0; i < {n}; i++) {{\n\t\tif (i > 0) k_text_put(t, \",\", 1);\n")
            if kc_tc_type(type_id, 18) != 0 {
                cp_put(output, "\t\t{cp_type(element)} _e = {name}_load_(x, i);\n")
            }
            cp_put(output, "\t\tk_json_nl(t, {indent});\n\t\tkje_{cp_name(CpName.TypePart, element)}(t, &{item}, {indent});\n\t}}\n")
            cp_put(output, "\tif ({n} > 0) k_json_nl(t, ind);\n\tk_text_put(t, \"]\", 1);\n")
        case TcTypeKind.Map:
            cp_put(output, "\tk_text_put(t, \"{{\", 1);\n\tfor (k_int i = 0; i < x->len; i++) {{\n\t\tif (i > 0) k_text_put(t, \",\", 1);\n")
            cp_put(output, "\t\tk_json_nl(t, {indent});\n\t\tk_json_put_str(t, k_String_view(x->e[i].key));\n\t\tk_text_put(t, ind >= 0 ? \": \" : \":\", ind >= 0 ? 2 : 1);\n")
            cp_put(output, "\t\tkje_{cp_name(CpName.TypePart, element)}(t, &x->e[i].value, {indent});\n\t}}\n\tif (x->len > 0) k_json_nl(t, ind);\n\tk_text_put(t, \"}}\", 1);\n")
        case TcTypeKind.Option:
            cp_put(output, "\tif (!x->ok) k_text_put(t, \"null\", 4);\n\telse kje_{cp_name(CpName.TypePart, element)}(t, &x->value, ind);\n")
        default:
        }
    }
    cp_put(output, "}}\n")
    cp_put(output, "static K_UNUSED k_String kjenc_{part_name}(const {name} *x, bool pretty) {{\n\tk_Text t = {{0}};\n\tkje_{part_name}(&t, x, pretty ? 0 : -1);\n\treturn k_json_text_string(&t);\n}}\n")
}

fun cp_json_decode(output, type_id: int) {
    name := cp_type(type_id)
    part_name := cp_name(CpName.TypePart, type_id)
    element := kc_tc_type(type_id, 1)
    kind := tc_kind(type_id)
    raw := ti_is_raw(type_id)
    nested := !raw && (kind == TcTypeKind.Struct || kind == TcTypeKind.List || kind == TcTypeKind.Array || kind == TcTypeKind.Map)
    if nested {
        cp_put(output, "static bool kjd_{part_name}_(k_Json *j, {name} *x);\nstatic bool kjd_{part_name}(k_Json *j, {name} *x) {{\n\tif (++j->depth > 512) {{\n\t\tk_json_fail(j, \"слишком глубокая вложенность\");\n\t\treturn false;\n\t}}\n\tbool r = kjd_{part_name}_(j, x);\n\tj->depth--;\n\treturn r;\n}}\nstatic bool kjd_{part_name}_(k_Json *j, {name} *x) {{\n")
    } else {
        cp_put(output, "static bool kjd_{part_name}(k_Json *j, {name} *x) {{\n")
    }
    if raw {
        cp_put(output, "\treturn k_json_read_raw(j, &x->{cp_name(CpName.Field, type_id, 0)});\n")
    } else {
        bits := kc_tc_type(type_id, 14)
        switch kind {
        case TcTypeKind.Int:
            width := bits == 8 || bits == 16 || bits == 32 ? bits : 64
            if kc_tc_type(type_id, 7) != 0 {
                lower := "INT{width}_MIN"
                upper := "INT{width}_MAX"
                cp_put(output, "\ti64 v;\n\tif (!k_json_i64(j, &v, {lower}, {upper})) return false;\n\t*x = ({name})v;\n\treturn true;\n")
            } else {
                unsigned_limit := "UINT{width}_MAX"
                cp_put(output, "\tu64 v;\n\tif (!k_json_u64(j, &v, {unsigned_limit})) return false;\n\t*x = ({name})v;\n\treturn true;\n")
            }
        case TcTypeKind.Float:
            cp_put(output, "\tf64 v;\n\tif (!k_json_f64(j, &v)) return false;\n")
            if bits <= 32 {
                // Check both sides of the intermediate f32 rounding step.
                // JSON null is NaN, which must bypass the range check.
                overflow := tc_half(type_id) ? "v >= 65520.0 || v <= -65520.0 || (f32)v >= 65520.0f || (f32)v <= -65520.0f" : "v >= 3.4028235677973366e38 || v <= -3.4028235677973366e38"
                cp_put(output, "\tif (v == v && ({overflow})) {{ k_json_fail(j, \"число больше, чем помещается в f{bits}\"); return false; }}\n")
            }
            if tc_half(type_id) {
                cp_put(output, "\t*x = k_f16_from((f32)v);\n\treturn true;\n")
            } else {
                cp_put(output, "\t*x = ({name})v;\n\treturn true;\n")
            }
        case TcTypeKind.Bool:
            cp_put(output, "\treturn k_json_bool(j, x);\n")
        case TcTypeKind.String:
            cp_put(output, "\treturn k_json_string(j, x);\n")
        case TcTypeKind.Set:
            cp_put(output, "\tif (!k_json_expect(j, '[')) return false;\n\t*x = 0;\n\tif (k_json_is(j, ']')) return true;\n\tfor (;;) {{\n\t\tk_String s = {{0}};\n\t\tk_json_ws(j);\n\t\tconst u8 *at = j->p;\n\t\tif (!k_json_key(j, &s)) return false;\n\t\tint found = -1;\n")
            cp_put(output, "\t\tfor (int i = 0; i < {kc_tc_type(element, 11)}; i++) if (k_str_eq(k_String_view(s), kE_{cp_type(element)}_names[i])) found = i;\n\t\tk_String_drop(&s);\n")
            cp_put(output, "\t\tif (found < 0) {{\n\t\t\tj->p = at;\n\t\t\tk_json_fail(j, \"у {cp_escape(tc_text(3, element))} нет такого значения\");\n\t\t\treturn false;\n\t\t}}\n\t\t*x |= (u64)1 << found;\n\t\tif (k_json_is(j, ',')) continue;\n\t\treturn k_json_expect(j, ']');\n\t}}\n")
        case TcTypeKind.Enum:
            names: string
            for i in 0..kc_tc_type(type_id, 11) {
                if i != 0 {
                    names.push(", ")
                }
                names.push(tc_text(7, type_id, i))
            }
            cp_put(output, "\tk_String s = {{0}};\n\tk_json_ws(j);\n\tconst u8 *at = j->p;\n\tif (!k_json_key(j, &s)) return false;\n")
            cp_put(output, "\tfor (int i = 0; i < {kc_tc_type(type_id, 11)}; i++) {{\n\t\tif (k_str_eq(k_String_view(s), kE_{name}_names[i])) {{\n\t\t\t*x = kE_{name}_values[i];\n\t\t\tk_String_drop(&s);\n\t\t\treturn true;\n\t\t}}\n\t}}\n")
            cp_put(output, "\tk_String_drop(&s);\n\tj->p = at;\n\tk_json_fail(j, \"у {cp_escape(tc_text(3, type_id))} нет такого значения (есть {cp_escape(&names)})\");\n\treturn false;\n")
        case TcTypeKind.Struct:
            cp_put(output, "\tif (!k_json_expect(j, '{{')) return false;\n")
            if kc_tc_type(type_id, 26) != 0 {
                cp_put(output, "\tx->__kontur_live = true;\n")
            }
            cp_put(output, "\tif (k_json_is(j, '}}')) return true;\n\tfor (;;) {{\n")
            cp_put(output, "\t\tk_String key = {{0}};\n\t\tif (!k_json_key(j, &key) || !k_json_expect(j, ':')) {{\n\t\t\tk_String_drop(&key);\n\t\t\treturn false;\n\t\t}}\n\t\tk_str kv = k_String_view(key);\n\t\tbool ok;\n\t\t")
            for i in 0..kc_tc_type(type_id, 23) {
                if tc_json_skip(type_id, i) {
                    continue
                }
                ft := kc_tc_field(type_id, i, 0)
                owner_index := kc_tc_field(type_id, i, 2)
                if owner_index != 0 && ft == builtins.text_view {
                    cp_put(output, "if (k_str_eq(kv, K_STR(\"{cp_escape(tc_text(20, type_id, i))}\"))) {{ k_String value = {{0}}; ok = k_json_key(j, &value); if (ok) x->{cp_name(CpName.Field, type_id, i)} = k_arena_str(k_arena_get(&x->{cp_name(CpName.Field, type_id, owner_index - 1)}), k_String_view(value)); k_String_drop(&value); }}\n\t\telse ")
                } else if owner_index != 0 && (tc_kind(ft) == TcTypeKind.List || tc_kind(ft) == TcTypeKind.Map) {
                    cp_put(output, "if (k_str_eq(kv, K_STR(\"{cp_escape(tc_text(20, type_id, i))}\"))) {{ if (!x->{cp_name(CpName.Field, type_id, i)}.cap) x->{cp_name(CpName.Field, type_id, i)}.in = k_arena_get(&x->{cp_name(CpName.Field, type_id, owner_index - 1)}); ok = kjd_{cp_name(CpName.TypePart, ft)}(j, &x->{cp_name(CpName.Field, type_id, i)}); }}\n\t\telse ")
                } else {
                    cp_put(output, "if (k_str_eq(kv, K_STR(\"{cp_escape(tc_text(20, type_id, i))}\"))) ok = kjd_{cp_name(CpName.TypePart, ft)}(j, &x->{cp_name(CpName.Field, type_id, i)});\n\t\telse ")
                }
            }
            cp_put(output, "ok = k_json_skip(j);\n\t\tk_String_drop(&key);\n\t\tif (!ok) return false;\n\t\tif (k_json_is(j, ',')) continue;\n\t\treturn k_json_expect(j, '}}');\n\t}}\n")
        case TcTypeKind.List:
            cp_put(output, "\tif (!k_json_expect(j, '[')) return false;\n\t{name}_clear(x);\n\tif (k_json_is(j, ']')) return true;\n\tfor (;;) {{\n")
            cp_put(output, "\t\t{cp_type(element)} v = {cp_default(element, false)};\n\t\tif (!kjd_{cp_name(CpName.TypePart, element)}(j, &v)) {{\n")
            if kc_tc_type(element, 12) != 0 {
                cp_put(output, "\t\t\t{cp_drop(element)}(&v);\n")
            }
            cp_put(output, "\t\t\treturn false;\n\t\t}}\n\t\t{name}_push(x, v);\n\t\tif (k_json_is(j, ',')) continue;\n\t\treturn k_json_expect(j, ']');\n\t}}\n")
        case TcTypeKind.Array:
            cp_put(output, "\tif (!k_json_expect(j, '[')) return false;\n\tif (k_json_is(j, ']')) return true;\n\tfor (k_int n = 0;; n++) {{\n")
            cp_put(output, "\t\tif (n >= {kc_tc_type(type_id, 8)}) {{\n\t\t\tk_json_fail(j, \"в массиве больше {kc_tc_type(type_id, 8)} элементов\");\n\t\t\treturn false;\n\t\t}}\n")
            cp_put(output, "\t\tif (!kjd_{cp_name(CpName.TypePart, element)}(j, &x->a[n])) return false;\n\t\tif (k_json_is(j, ',')) continue;\n\t\treturn k_json_expect(j, ']');\n\t}}\n")
        case TcTypeKind.Map:
            cp_put(output, "\tif (!k_json_expect(j, '{{')) return false;\n\t{name}_clear(x);\n\tif (k_json_is(j, '}}')) return true;\n\tfor (;;) {{\n")
            cp_put(output, "\t\tk_String key = {{0}};\n\t\t{cp_type(element)} v = {cp_default(element, false)};\n\t\tif (!k_json_key(j, &key) || !k_json_expect(j, ':') || !kjd_{cp_name(CpName.TypePart, element)}(j, &v)) {{\n\t\t\tk_String_drop(&key);\n")
            if kc_tc_type(element, 12) != 0 {
                cp_put(output, "\t\t\t{cp_drop(element)}(&v);\n")
            }
            cp_put(output, "\t\t\treturn false;\n\t\t}}\n\t\t{name}_put(x, k_String_view(key), v);\n\t\tk_String_drop(&key);\n\t\tif (k_json_is(j, ',')) continue;\n\t\treturn k_json_expect(j, '}}');\n\t}}\n")
        case TcTypeKind.Option:
            cp_put(output, "\tif (k_json_null(j)) {{\n")
            if kc_tc_type(element, 12) != 0 {
                cp_put(output, "\t\tif (x->ok) {cp_drop(element)}(&x->value);\n")
            }
            cp_put(output, "\t\tmemset(x, 0, sizeof *x);\n\t\treturn true;\n\t}}\n\tif (!x->ok) {{\n\t\tmemset(x, 0, sizeof *x);\n\t\tx->ok = true;\n\t\tx->value = {cp_default(element, false)};\n\t}}\n\treturn kjd_{cp_name(CpName.TypePart, element)}(j, &x->value);\n")
        default:
            cp_put(output, "\t(void)x;\n\treturn false;\n")
        }
    }
    cp_put(output, "}}\n")
    cp_put(output, "static K_UNUSED k_Error kjdec_{part_name}(k_str s, {name} *x) {{\n\tk_Json j;\n\tmemset(&j, 0, sizeof j);\n\tj.s = j.p = s.ptr;\n\tj.end = s.ptr + s.len;\n\tbool ok = kjd_{part_name}(&j, x);\n\treturn k_json_done(&j, ok);\n}}\n")
}

fun cp_json(output: int) {
    for type_id in &json_encode.types {
        cp_put(output, "static void kje_{cp_name(CpName.TypePart, type_id)}(k_Text *t, const {cp_type(type_id)} *x, int ind);\n")
    }
    for type_id in &json_decode.types {
        cp_put(output, "static bool kjd_{cp_name(CpName.TypePart, type_id)}(k_Json *j, {cp_type(type_id)} *x);\n")
    }
    for type_id in &json_encode.types {
        cp_json_encode(output, type_id)
    }
    for type_id in &json_decode.types {
        cp_json_decode(output, type_id)
    }
}

