// Layout decisions use the same type identities and byte offsets as
// reflect.fields and C output.
fun sl_base(id: int) -> int {
    item := id
    for kc_tc_type(item, 13) != 0 {
        item = kc_tc_type(item, 13)
    }
    return item
}

fun sl_type(id: int, kind: &string) -> bool {
    item := sl_base(id)
    if tc_kind(item) == TcTypeKind.Float && kc_tc_type(item, 14) == 32 {
        return kind == "float"
    }
    if tc_kind(item) == TcTypeKind.Int && kc_tc_type(item, 14) == 32 {
        return kind == (kc_tc_type(item, 7) != 0 ? "int" : "uint")
    }
    width := kc_tc_type(item, 3)
    if width != 0 {
        component := kc_tc_type(item, 22)
        return (component == builtins.f32_id && kind == "vec{width}") ||
        (component == builtins.i32_id && kind == "ivec{width}")
    }
    matrix := kc_tc_type(item, 4)
    return matrix != 0 && kind == "mat{matrix}"
}

// SPIRV-Cross lists dimensions inside out. Each dimension must be fixed
// before a remaining host array can stand for a single packed vertex input.
fun sl_fixed(array, literal, index, item: int) -> bool {
    return tc_kind(item) == TcTypeKind.Array &&
    kc_tc_type(item, 8) == kc_jv_number(kc_jv_at(array, index), -1) &&
    (literal == 0 || (index < kc_jv_count(literal) && kc_jv_true(kc_jv_at(literal, index))))
}

fun sl_vertex_type(item: int, kind: &string) -> bool {
    if tc_kind(item) != TcTypeKind.Array {
        return sl_type(item, kind)
    }
    width := kc_tc_type(item, 8)
    if width < 1 || width > 4 || kind != (width == 1 ? "float" : "vec{width}") {
        return false
    }
    element := sl_base(kc_tc_type(item, 1))
    bits := kc_tc_type(element, 14)
    return (tc_kind(element) == TcTypeKind.Float && (bits == 16 || bits == 32)) ||
    (tc_kind(element) == TcTypeKind.Int && bits == 8 && kc_tc_type(element, 7) == 0)
}

fun sl_vertex(origin, inputs, record: int) {
    label := tc_name(record)
    count := kc_tc_type(record, 23)
    if inputs == 0 || kc_jv_count(inputs) != count {
        tc_error(origin, (kc_english() ? "embed.shader: vertex {label}: field count differs from shader input count" : "embed.shader: vertex {label}: число полей не совпадает с входами шейдера"))
        return
    }
    names: map[string, int]
    for i in 0..count {
        input := kc_jv_at(inputs, i)
        name := jv_text(input, "name")
        if sh_starts(&name, "k_in_") {
            name = name[5..].clone()
        }
        if names.has(&name) {
            tc_error(origin, (kc_english() ? "embed.shader: vertex {label}: duplicate input {name}" : "embed.shader: vertex {label}: повторяется вход {name}"))
            return
        }
        names[name] = input
    }
    for index in 0..count {
        name := tc_text(15, record, index)
        input := names.get(&name) or 0
        if input == 0 {
            tc_error(origin, (kc_english() ? "embed.shader: vertex {label}: missing input {name}" : "embed.shader: vertex {label}: нет входа {name}"))
            continue
        }
        kind := jv_text(input, "type")
        field := kc_tc_field(record, index, 0)
        item := sl_base(field)
        array := jv_get(input, "array")
        literal := jv_get(input, "array_size_is_literal")
        depth := kc_jv_count(array)
        for depth > 0 {
            if !sl_fixed(array, literal, depth - 1, item) {
                break
            }
            depth -= 1
            item = sl_base(kc_tc_type(item, 1))
        }
        if depth != 0 {
            tc_error(origin, (kc_english() ? "embed.shader: vertex {label}.{name}: shader array dimensions differ from Kontur {tc_name(field)}" : "embed.shader: vertex {label}.{name}: размеры массива входа шейдера не совпадают с Kontur {tc_name(field)}"))
        } else if !sl_vertex_type(item, &kind) {
            tc_error(origin, (kc_english() ? "embed.shader: vertex {label}.{name}: Kontur {tc_name(field)}, shader {kind}" : "embed.shader: vertex {label}.{name}: Kontur {tc_name(field)}, шейдер {kind}"))
        }
    }
}

fun sl_struct(origin, types, block, record: int, label: &string, depth: int) {
    if depth > 32 {
        tc_error(origin, (kc_english() ? "embed.shader: struct {label} nested too deeply" : "embed.shader: слишком глубокая структура {label}"))
        return
    }
    members := jv_get(block, "members")
    if members == 0 || kc_jv_count(members) != kc_tc_type(record, 23) {
        tc_error(origin, (kc_english() ? "embed.shader: {label}: struct field count differs from the shader" : "embed.shader: {label}: число полей структуры не совпадает с шейдером"))
        return
    }
    cursor := 0
    for i in 0..kc_jv_count(members) {
        field := tc_text(15, record, i)
        path := "{label}.{field}"
        member := kc_jv_at(members, i)
        name := jv_text(member, "name")
        kind := jv_text(member, "type")
        info := ce_member(record, i, cursor)
        cursor = ce_after(&info)
        expected := jv_int(member, "offset", -1)
        if name != field || info.offset != expected {
            tc_error(origin, (kc_english() ? "embed.shader: {path}: field or offset mismatch. Kontur {field} @{info.offset}, shader {name} @{expected} (std140)" : "embed.shader: {path}: поле/offset не совпадает: Kontur {field} @{info.offset}, шейдер {name} @{expected} (std140)"))
        }
        item := sl_base(kc_tc_field(record, i, 0))
        array := jv_get(member, "array")
        if kc_jv_count(array) != 0 {
            literal := jv_get(member, "array_size_is_literal")
            if kc_jv_count(array) != 1 || !sl_fixed(array, literal, 0, item) {
                tc_error(origin, (kc_english() ? "embed.shader: {path}: array length differs from std140" : "embed.shader: {path}: длина массива не совпадает с std140"))
                continue
            }
            stride := jv_int(member, "array_stride", -1)
            item = sl_base(kc_tc_type(item, 1))
            size := ce_layout(item).size
            if size != stride {
                tc_error(origin, (kc_english() ? "embed.shader: {path}: Kontur array stride {size}, std140 stride {stride}" : "embed.shader: {path}: шаг массива Kontur {size}, std140 {stride}"))
            }
        } else if tc_kind(item) == TcTypeKind.Array {
            tc_error(origin, (kc_english() ? "embed.shader: {path}: shader expects a non-array value" : "embed.shader: {path}: шейдер ожидает не массив"))
            continue
        }
        nested := jv_get(types, &kind)
        if nested != 0 {
            if tc_kind(item) != TcTypeKind.Struct || tc_algebra(item) {
                tc_error(origin, (kc_english() ? "embed.shader: {path}: expected a nested struct" : "embed.shader: {path}: нужна вложенная структура"))
            } else {
                sl_struct(origin, types, nested, item, &path, depth + 1)
            }
        } else if !sl_type(item, &kind) {
            tc_error(origin, (kc_english() ? "embed.shader: {path}: Kontur {tc_name(item)}, shader {kind}" : "embed.shader: {path}: Kontur {tc_name(item)}, шейдер {kind}"))
        }
        width := kc_tc_type(item, 4)
        if width != 0 && (jv_int(member, "matrix_stride") != width * 4 || kc_jv_true(jv_get(member, "row_major"))) {
            tc_error(origin, (kc_english() ? "embed.shader: {path}: matrix stride or major order differs from the Kontur layout" : "embed.shader: {path}: matrix stride/major не совпадает с раскладкой Kontur"))
        }
    }
}

fun sl_block(origin, root, item: int, key: &string) {
    blocks := jv_get(root, key)
    if kc_jv_count(blocks) != 1 {
        tc_error(origin, (kc_english() ? "embed.shader: {tc_name(item)}: expected exactly one {key} block" : "embed.shader: {tc_name(item)}: ожидается ровно один блок {key}"))
        return
    }
    entry := kc_jv_at(blocks, 0)
    if kc_jv_count(jv_get(entry, "array")) != 0 {
        tc_error(origin, (kc_english() ? "embed.shader: {tc_name(item)}: an array of {key} blocks cannot match a single struct" : "embed.shader: {tc_name(item)}: массив блоков {key} не соответствует одной структуре"))
        return
    }
    types := jv_get(root, "types")
    block := jv_get(types, jv_text(entry, "type"))
    sl_struct(origin, types, block, item, key, 0)
    bytes := jv_get(entry, "block_size")
    if bytes != 0 || key == "ubos" {
        expected := kc_jv_number(bytes, -1)
        if key == "ubos" && expected > 0 {
            expected = ce_align(expected, 16)
        }
        size := ce_layout(item).size
        if size != expected || size == 2147483647 {
            tc_error(origin, (kc_english() ? "embed.shader: {tc_name(item)}: Kontur size {size}, std140 size {expected}" : "embed.shader: {tc_name(item)}: размер Kontur {size}, std140 {expected}"))
        }
    }
}

fun sl_layout(origin, root, vertex, settings, push: int) {
    if root == 0 {
        tc_error(origin, (kc_english() ? "embed.shader: invalid SPIR-V interface description" : "embed.shader: некорректное описание интерфейса SPIR-V"))
        return
    }
    if vertex != 0 {
        sl_vertex(origin, jv_get(root, "inputs"), vertex)
    }
    if settings != 0 {
        sl_block(origin, root, settings, "ubos")
    }
    if push != 0 {
        sl_block(origin, root, push, "push_constants")
    }
}

fun sl_program(origin, project, program: int, layout: &EbOptions) {
    has_settings, has_push := false, false
    for part in 0..3 {
        name := sh_text(program, 3, part + 1)
        if name.len == 0 {
            continue
        }
        block := sh_block(project, &name)
        if block == 0 {
            continue
        }
        root := sh_read(block, 2, 6)
        if root == 0 {
            tc_error(origin, (kc_english() ? "embed.program: {name}: invalid SPIR-V interface description" : "embed.program: {name}: некорректное описание интерфейса SPIR-V"))
            return
        }
        ub := kc_jv_count(jv_get(root, "ubos")) != 0
        pc := kc_jv_count(jv_get(root, "push_constants")) != 0
        has_settings = has_settings || ub
        has_push = has_push || pc
        settings := part == 1 && layout.fragment != 0 ? layout.fragment : layout.settings
        sl_layout(origin, root, part == 0 ? layout.vertex : 0, ub ? settings : 0, pc ? layout.push : 0)
        if part == 1 && layout.fragment != 0 && !ub {
            tc_error(origin, "embed.program: fragment_uniform specified but fragment stage has no UBO")
        }
    }
    if layout.settings != 0 && !has_settings {
        tc_error(origin, "embed.program: uniform specified but program has no UBO")
    }
    if layout.push != 0 && !has_push {
        tc_error(origin, "embed.program: push specified but program has no push constants")
    }
    if sh_text(program, 3, 3).len != 0 && (layout.vertex != 0 || layout.fragment != 0) {
        tc_error(origin, "embed.program: compute program has no vertex/fragment layout")
    }
}
