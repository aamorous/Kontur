const CpDebugLimit = 100

fun cp_printer(type_id, owner: int) -> string {
    part := ti_part(type_id)
    if owner == 0 {
        return "kdb_{part}"
    }
    return "kfmt_{tr_text(kc_sp_package(owner, 5))}{part}"
}

fun cp_float_value(type_id: int, expr: &string) -> string {
    if tc_half(type_id) {
        return "k_f16_to({expr})"
    }
    return expr.clone()
}

fun cp_field_at(base: &string, arrow: bool, type_id, i: int) -> string {
    operator := arrow ? "->" : "."
    member := "({base}){operator}{cp_name(CpName.Field, type_id, i)}"
    if kc_tc_type(type_id, 30) != 0 {
        ft := kc_tc_field(type_id, i, 0)
        if tc_kind(ft) == TcTypeKind.Array || tc_kind(ft) == TcTypeKind.Procedure {
            return "(*({cp_type(ft)} *)&{member})"
        }
    }
    return member
}

fun cp_collection(type_id: int) -> string, string {
    list_type := tc_kind(type_id) == TcTypeKind.List
    count: string = "x->len"
    if !list_type {
        count = "{kc_tc_type(type_id, 8)}"
    }
    item: string = kc_tc_type(type_id, 18) != 0 ? "_e" : list_type ? "x->data[i]" : "x->a[i]"
    return count, item
}

fun cp_print_value(output, type_id, owner: int) {
    name := cp_type(type_id)
    kind := tc_kind(type_id)
    matrix := kc_tc_type(type_id, 4)
    element := kc_tc_type(type_id, 1)
    cp_put(output, "static void {cp_printer(type_id, owner)}(k_Text *t, {name} const *x) {{\n")
    if kc_tc_type(type_id, 3) != 0 {
        cp_put(output, "\tk_text_{name[2..]}(t, *x);\n")
    } else if matrix != 0 {
        cp_put(output, "\tk_text_mat{matrix}(t, *x);\n")
    } else if kc_tc_type(type_id, 6) != 0 {
        cp_put(output, "\tk_text_quat(t, *x);\n")
    } else if type_id == builtins.rune_id {
        cp_put(output, "\tk_text_put(t, \"'\", 1);\n\tk_text_rune(t, *x);\n\tk_text_put(t, \"'\", 1);\n")
    } else {
        switch kind {
        case TcTypeKind.Int:
            if kc_tc_type(type_id, 7) != 0 {
                cp_put(output, "\tk_text_int(t, (i64)*x);\n")
            } else {
                cp_put(output, "\tk_text_uint(t, (u64)*x);\n")
            }
        case TcTypeKind.Float:
            if kc_tc_type(type_id, 14) <= 32 {
                number := cp_float_value(type_id, "*x")
                cp_put(output, "\tk_text_float32(t, {number});\n")
            } else {
                cp_put(output, "\tk_text_float(t, (f64)*x);\n")
            }
        case TcTypeKind.Bool:
            cp_put(output, "\tk_text_bool(t, *x);\n")
        case TcTypeKind.String:
            cp_put(output, "\tk_debug_str(t, k_String_view(*x));\n")
        case TcTypeKind.Str:
            cp_put(output, "\tk_debug_str(t, *x);\n")
        case TcTypeKind.Error:
            cp_put(output, "\tif (!x->set) {{\n\t\tk_text_put(t, \"nil\", 3);\n\t\treturn;\n\t}}\n\tk_text_put(t, \"err(\", 4);\n\tk_debug_str(t, k_String_view(x->msg));\n\tk_text_put(t, \")\", 1);\n")
        case TcTypeKind.Enum:
            cp_put(output, "\tk_text_str(t, kE_{name}_name(*x));\n")
        case TcTypeKind.Set:
            cp_put(output, "\tk_text_set(t, *x, kE_{cp_type(element)}_names, {kc_tc_type(element, 11)});\n")
        case TcTypeKind.Handle:
            cp_put(output, "\tk_text_handle(t, *x);\n")
        case TcTypeKind.Struct, TcTypeKind.Tuple:
            if kind == TcTypeKind.Struct {
                cp_put(output, "\tk_text_str(t, K_STR(\"{cp_escape(tc_text(3, type_id))}{{\"));\n")
            } else {
                cp_put(output, "\tk_text_put(t, \"(\", 1);\n")
            }
            visible := 0
            for i in 0..kc_tc_type(type_id, 23) {
                if !kc_typecheck_seen(kc_tc_type(type_id, 24), kc_tc_field(type_id, i, 1) != 0, owner) {
                    continue
                }
                if visible > 0 {
                    cp_put(output, "\tk_text_put(t, \", \", 2);\n")
                }
                visible += 1
                if kind == TcTypeKind.Struct {
                    cp_put(output, "\tk_text_str(t, K_STR(\"{cp_escape(tc_text(15, type_id, i))}: \"));\n")
                }
                ft := kc_tc_field(type_id, i, 0)
                value := cp_field_at("x", true, type_id, i)
                // Packed fields can require an aligned copy before taking an address.
                if kc_tc_type(type_id, 20) != 0 && kc_tc_type(ft, 21) > 1 {
                    cp_put(output, "\t{cp_type(ft)} field{i} = {value};\n")
                    value = "field{i}"
                }
                cp_put(output, "\t{cp_printer(ft, owner)}(t, &{value});\n")
            }
            if visible == 0 {
                cp_put(output, "\t(void)x;\n")
            }
            end := kind == TcTypeKind.Struct ? "}}" : ")"
            cp_put(output, "\tk_text_put(t, \"{end}\", 1);\n")
        case TcTypeKind.List, TcTypeKind.Array:
            n, item := cp_collection(type_id)
            cp_put(output, "\tk_text_put(t, \"[\", 1);\n\tfor (k_int i = 0; i < {n}; i++) {{\n")
            if owner == 0 {
                cp_put(output, "\t\tif (i == {CpDebugLimit}) {{\n\t\t\tk_text_put(t, \", ... ещё \", 13);\n\t\t\tk_text_int(t, {n} - i);\n\t\t\tbreak;\n\t\t}}\n")
            }
            if kc_tc_type(type_id, 18) != 0 {
                cp_put(output, "\t\t{cp_type(element)} _e = {name}_load_(x, i);\n")
            }
            cp_put(output, "\t\tif (i > 0) k_text_put(t, \", \", 2);\n\t\t{cp_printer(element, owner)}(t, &{item});\n\t}}\n\tk_text_put(t, \"]\", 1);\n")
        case TcTypeKind.Map:
            cp_put(output, "\tk_text_put(t, \"{{\", 1);\n\tfor (k_int i = 0; i < x->len; i++) {{\n")
            if owner == 0 {
                cp_put(output, "\t\tif (i == {CpDebugLimit}) {{\n\t\t\tk_text_put(t, \", ... ещё \", 13);\n\t\t\tk_text_int(t, x->len - i);\n\t\t\tbreak;\n\t\t}}\n")
            }
            cp_put(output, "\t\tif (i > 0) k_text_put(t, \", \", 2);\n\t\t{cp_printer(kc_tc_type(type_id, 2), owner)}(t, &x->e[i].key);\n\t\tk_text_put(t, \": \", 2);\n\t\t{cp_printer(element, owner)}(t, &x->e[i].value);\n\t}}\n\tk_text_put(t, \"}}\", 1);\n")
        case TcTypeKind.Option:
            cp_put(output, "\tif (!x->ok) k_text_put(t, \"none\", 4);\n\telse {cp_printer(element, owner)}(t, &x->value);\n")
        case TcTypeKind.Result:
            cp_put(output, "\tif (x->ok) {{\n\t\tk_text_put(t, \"ok(\", 3);\n")
            if element != builtins.void_id {
                cp_put(output, "\t\t{cp_printer(element, owner)}(t, &x->data.value);\n")
            }
            cp_put(output, "\t}} else {{\n\t\tk_text_put(t, \"fail(\", 5);\n\t\t{cp_printer(kc_tc_type(type_id, 2), owner)}(t, &x->data.error);\n\t}}\n\tk_text_put(t, \")\", 1);\n")
        case TcTypeKind.View:
            cp_put(output, "\tif (!x->p) k_text_put(t, \"none\", 4);\n\telse {cp_printer(element, owner)}(t, x->p);\n")
        case TcTypeKind.Box:
            cp_put(output, "\tif (!x->p) k_text_str(t, K_STR(\"box(пусто)\"));\n\telse {cp_printer(element, owner)}(t, x->p);\n")
        case TcTypeKind.Shared:
            cp_put(output, "\tif (!x->p) k_text_str(t, K_STR(\"shared(не создан)\"));\n\telse {cp_printer(element, owner)}(t, &x->p->value);\n")
        case TcTypeKind.Union:
            cp_put(output, "\tswitch (x->tag) {{\n\tcase 0: k_text_put(t, \"nil\", 3); break;\n")
            for i in 0..kc_tc_type(type_id, 19) {
                cp_put(output, "\tcase {i + 1}: {cp_printer(kc_tc_item(6, type_id, i), owner)}(t, &x->u.v{i}); break;\n")
            }
            cp_put(output, "\t}}\n")
        case TcTypeKind.Pointer:
            if owner != 0 {
                cp_put(output, "\t(void)x;\n\tk_text_put(t, \"<ptr>\", 5);\n")
            } else {
                cp_put(output, "\tchar b[40];\n\tint n = snprintf(b, sizeof b, \"ptr(%p)\", (const void *)*x);\n\tk_text_put(t, b, (size_t)n);\n")
            }
        case TcTypeKind.Pool:
            cp_put(output, "\tk_text_str(t, K_STR(\"{cp_escape(tc_text(3, type_id))}(\"));\n\tk_text_int(t, x->len);\n\tk_text_put(t, \")\", 1);\n")
        case TcTypeKind.Atomic:
            cp_put(output, "\tif (!x->p) {{\n\t\tk_text_str(t, K_STR(\"atomic(не создан)\"));\n\t\treturn;\n\t}}\n\t{cp_type(element)} v = {name}_load(*x, \"debug\");\n\tk_text_str(t, K_STR(\"atomic(\"));\n\t{cp_printer(element, owner)}(t, &v);\n\tk_text_put(t, \")\", 1);\n")
        default:
            cp_put(output, "\t(void)x;\n\tk_text_str(t, K_STR(\"{cp_escape(tc_text(3, type_id))}\"));\n")
        }
    }
    cp_put(output, "}}\n")
}

fun cp_printers(output: int) {
    for printer in &tc_printers {
        type_id := printer.type_id
        cp_put(output, "static void {cp_printer(type_id, printer.owner)}(k_Text *t, {cp_type(type_id)} const *x);\n")
    }
    for printer in &tc_printers {
        cp_print_value(output, printer.type_id, printer.owner)
    }
}

