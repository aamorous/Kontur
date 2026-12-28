// Detach boxes of the same type before dropping the parent. The generated
// loop then walks long chains without a native call frame per cell.
fun cp_steal_boxes(type_id, target: int, path: &string, depth: int) -> string {
    if depth > 8 || kc_tc_type(type_id, 12) == 0 {
        return ""
    }
    code: string
    element := kc_tc_type(type_id, 1)
    switch tc_kind(type_id) {
    case TcTypeKind.Box:
        if type_id == target {
            code.push("\t\tif (({path}).p) {{\n\t\t\tif (n == cap) todo = k_ptrs_grow(todo, one, n, &cap);\n\t\t\ttodo[n++] = ({path}).p;\n\t\t\t({path}).p = 0;\n\t\t}}\n")
        }
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        if kc_tc_type(type_id, 27) == 0 {
            for index in 0..kc_tc_type(type_id, 23) {
                field := cp_name(CpName.Field, type_id, index)
                code.push(cp_steal_boxes(kc_tc_field(type_id, index, 0), target, "({path}).{field}", depth + 1))
            }
        }
    case TcTypeKind.Option:
        inner := cp_steal_boxes(element, target, "({path}).value", depth + 1)
        if inner.len > 0 {
            code.push("\t\tif (({path}).ok) {{\n{inner}\t\t}}\n")
        }
    case TcTypeKind.Result:
        yes := element == builtins.void_id ? "" : cp_steal_boxes(element, target, "({path}).data.value", depth + 1)
        no := cp_steal_boxes(kc_tc_type(type_id, 2), target, "({path}).data.error", depth + 1)
        if yes.len > 0 || no.len > 0 {
            code.push("\t\tif (({path}).ok) {{\n{yes}\t\t}} else {{\n{no}\t\t}}\n")
        }
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            inner := cp_steal_boxes(kc_tc_item(6, type_id, index), target, "({path}).u.v{index}", depth + 1)
            if inner.len == 0 {
                continue
            }
            if code.len == 0 {
                code.push("\t\tswitch (({path}).tag) {{\n")
            }
            code.push("\t\tcase {index + 1}:\n{inner}\t\tbreak;\n")
        }
        if code.len != 0 {
            code.push("\t\t}}\n")
        }
    case TcTypeKind.Array:
        counter := "i{depth}"
        inner := cp_steal_boxes(element, target, "({path}).a[{counter}]", depth + 1)
        if inner.len != 0 {
            code.push("\t\tfor (int {counter} = 0; {counter} < {kc_tc_type(type_id, 8)}; {counter}++) {{\n{inner}\t\t}}\n")
        }
    default:
    }
    return code
}

fun cp_box_support(output, type_id: int) {
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    item := cp_type(element)
    cp_put(output, "static {name} {name}_new({item} v) {{\n\t{name} b = {{({item} *)k_alloc(sizeof({item}))}};\n\t*b.p = v;\n\treturn b;\n}}\n")
    cp_put(output, "static {item} *{name}_at({name} b, const char *where) {{\n\tif (!b.p) k_panic(where, \"box пуст: в нём ещё ничего не лежит (b = box(...))\");\n\treturn b.p;\n}}\n")
    cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (!x->p) return;\n")
    steal := cp_steal_boxes(element, type_id, "(*p)", 0)
    if steal.len > 0 {
        cp_put(output, "\tvoid *one[16], **todo = one;\n\tk_int n = 0, cap = 16;\n\ttodo[n++] = x->p;\n\tx->p = 0;\n")
        cp_put(output, "\twhile (n > 0) {{\n\t\t{item} *p = ({item} *)todo[--n];\n{steal}\t\t{cp_drop(element)}(p);\n\t\tfree(p);\n\t}}\n")
        cp_put(output, "\tif (todo != one) free(todo);\n}}\n")
    } else {
        if kc_tc_type(element, 12) != 0 {
            cp_put(output, "\t{cp_drop(element)}(x->p);\n")
        }
        cp_put(output, "\tfree(x->p);\n\tx->p = 0;\n}}\n")
    }
    clone := cp_clone(element, "(*x.p)")
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\tif (!x.p) return x;\n\treturn {name}_new({clone});\n}}\n")
}

fun cp_record_support(output, type_id: int) {
    name := cp_type(type_id)
    resource := kc_tc_type(type_id, 27)
    if resource != 0 {
        pointer := cp_name(CpName.Field, type_id)
        escaped := cp_name(CpName.Escaped, tc_native_text(tc_name(type_id)))
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->{pointer}) {cp_name(CpName.Procedure, resource)}(x->{pointer});\n\tx->{pointer} = 0;\n}}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{\n\tk_panic(\"clone\", \"{escaped} не копируется\");\n\treturn x;\n}}\n")
        return
    }
    destructor := kc_tc_type(type_id, 26)
    consumes := destructor != 0 && kc_tc_parameter(destructor, 0, 1) == int(ParameterMode.Own)
    if destructor != 0 {
        indirect := consumes ? "" : " *"
        cp_put(output, "static void {name}_drop_fields({name} *x);\n")
        cp_put(output, "static void {cp_name(CpName.Procedure, destructor)}({name}{indirect});\n")
        // Even a zero-valued resource gets exactly one call to the user drop.
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (!x->__kontur_live) {{ {name}_drop_fields(x); return; }}\n\tx->__kontur_live = false;\n")
        if consumes {
            cp_put(output, "\t{name} v = *x;\n\t*x = ({name}){{0}};\n\t{cp_name(CpName.Procedure, destructor)}(v);\n}}\n")
        } else {
            cp_put(output, "\t{cp_name(CpName.Procedure, destructor)}(x);\n\t{name}_drop_fields(x);\n}}\n")
        }
        cp_put(output, "static void {name}_drop_fields({name} *x) {{\n\tx->__kontur_live = false;\n")
    } else {
        cp_put(output, "static void {name}_drop({name} *x) {{\n")
    }
    count := kc_tc_type(type_id, 23)
    for offset in 0..count {
        index := count - 1 - offset
        field_type := kc_tc_field(type_id, index, 0)
        if kc_tc_type(field_type, 12) == 0 {
            continue
        }
        field := cp_name(CpName.Field, type_id, index)
        if kc_tc_type(type_id, 20) != 0 {
            // A packed field may lack the required pointer alignment.
            cp_put(output, "\t{{ {cp_type(field_type)} v = x->{field}; {cp_drop(field_type)}(&v); x->{field} = v; }}\n")
        } else {
            cp_put(output, "\t{cp_drop(field_type)}(&x->{field});\n")
        }
    }
    if destructor != 0 {
        cp_put(output, "\t(void)x;\n")
    }
    cp_put(output, "}}\n")
    if consumes {
        cp_put(output, "static void {name}_drop_value({name} value) {{ {name}_drop(&value); }}\n")
    }
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = x;\n")
    for index in 0..count {
        field_type := kc_tc_field(type_id, index, 0)
        field := cp_name(CpName.Field, type_id, index)
        owner := kc_tc_field(type_id, index, 2)
        owner_field := owner != 0 ? cp_name(CpName.Field, type_id, owner - 1) : ""
        if owner != 0 && field_type == builtins.text_view {
            cp_put(output, "\tr.{field} = k_arena_str(k_arena_get(&r.{owner_field}), x.{field});\n")
        } else if owner != 0 && tc_kind(field_type) == TcTypeKind.Map {
            cp_put(output, "\tr.{field} = {cp_type(field_type)}_clone_in(x.{field}, k_arena_get(&r.{owner_field}));\n")
        } else if owner != 0 && tc_kind(field_type) == TcTypeKind.List {
            clone := cp_clone(kc_tc_type(field_type, 1), "x.{field}.data[i]")
            cp_put(output, "\tr.{field} = ({cp_type(field_type)}){{0}};\n\tr.{field}.in = k_arena_get(&r.{owner_field});\n\t{cp_type(field_type)}_reserve(&r.{field}, x.{field}.len, \"clone\");\n")
            cp_put(output, "\tfor (k_int i = 0; i < x.{field}.len; i++) {cp_type(field_type)}_push(&r.{field}, {clone});\n")
        } else if kc_tc_type(field_type, 12) != 0 {
            clone := cp_clone(field_type, "x.{field}")
            cp_put(output, "\tr.{field} = {clone};\n")
        }
    }
    cp_put(output, "\treturn r;\n}}\n")
}

fun cp_result_support(output, type_id: int) {
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    key := kc_tc_type(type_id, 2)
    has_value := element != builtins.void_id && kc_tc_type(element, 12) != 0
    has_error := kc_tc_type(key, 12) != 0
    cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->ok) {{\n")
    if has_value {
        cp_put(output, "\t\t{cp_drop(element)}(&x->data.value);\n")
    }
    cp_put(output, "\t}} else {{\n")
    if has_error {
        cp_put(output, "\t\t{cp_drop(key)}(&x->data.error);\n")
    }
    cp_put(output, "\t}}\n\t*x = ({name}){{0}};\n}}\n")
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = x;\n\tif (x.ok) {{\n")
    if has_value {
        clone := cp_clone(element, "x.data.value")
        cp_put(output, "\t\tr.data.value = {clone};\n")
    }
    cp_put(output, "\t}} else {{\n")
    if has_error {
        clone := cp_clone(key, "x.data.error")
        cp_put(output, "\t\tr.data.error = {clone};\n")
    }
    cp_put(output, "\t}}\n\treturn r;\n}}\n")
    if element == builtins.void_id && key == builtins.string_id {
        cp_put(output, "static inline K_UNUSED {name} {name}_from_native(k_Error e) {{\n\tif (e.set) return ({name}){{.ok = false, .data.error = e.msg}};\n\tk_Error_drop(&e);\n\treturn ({name}){{.ok = true}};\n}}\n")
    }
}

