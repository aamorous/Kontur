// Reflection IDs and field names are local to a stage. Compare the shapes
// and byte layout directly, with one memoized result per pair of record types.
struct SlPair {
    a, b: int
}

struct SlBinding {
    root, node, category: int
}

fun sl_shape(left, right: int) -> bool {
    a := jv_get(left, "array")
    b := jv_get(right, "array")
    if kc_jv_count(a) != kc_jv_count(b) {
        return false
    }
    al := jv_get(left, "array_size_is_literal")
    bl := jv_get(right, "array_size_is_literal")
    for i in 0..kc_jv_count(a) {
        if kc_jv_number(kc_jv_at(a, i), -1) != kc_jv_number(kc_jv_at(b, i), -2) {
            return false
        }
        // Equal numeric IDs of specialization constants from two modules
        // are not evidence that the array dimensions are equal.
        if (al != 0 && (i >= kc_jv_count(al) || !kc_jv_true(kc_jv_at(al, i)))) ||
        (bl != 0 && (i >= kc_jv_count(bl) || !kc_jv_true(kc_jv_at(bl, i)))) {
            return false
        }
    }
    return true
}

fun sl_equal(types_a, types_b, a, b, depth: int, matches: *map[SlPair, bool]) -> bool {
    if depth > 32 || !sl_shape(a, b) {
        return false
    }
    if jv_int(a, "array_stride") != jv_int(b, "array_stride") ||
    jv_int(a, "matrix_stride") != jv_int(b, "matrix_stride") ||
    kc_jv_true(jv_get(a, "row_major")) != kc_jv_true(jv_get(b, "row_major")) {
        return false
    }
    left := jv_text(a, "type")
    right := jv_text(b, "type")
    fields_a := jv_get(jv_get(types_a, &left), "members")
    fields_b := jv_get(jv_get(types_b, &right), "members")
    if fields_a == 0 || fields_b == 0 {
        return fields_a == fields_b && left.len != 0 && left == right
    }
    if kc_jv_count(fields_a) != kc_jv_count(fields_b) {
        return false
    }
    pair := SlPair{a: fields_a, b: fields_b}
    if matches.has(pair) {
        return true
    }
    for index in 0..kc_jv_count(fields_a) {
        x := kc_jv_at(fields_a, index)
        y := kc_jv_at(fields_b, index)
        if jv_int(x, "offset") != jv_int(y, "offset") ||
        !sl_equal(types_a, types_b, x, y, depth + 1, *matches) {
            return false
        }
    }
    matches[pair] = true
    return true
}

fun sl_same(a, b: SlBinding, matches: *map[SlPair, bool]) -> bool {
    if a.category != b.category || jv_int(a.node, "block_size") != jv_int(b.node, "block_size") ||
    jv_int(a.node, "component") != jv_int(b.node, "component") || jv_text(a.node, "format") != jv_text(b.node, "format") {
        return false
    }
    return sl_equal(jv_get(a.root, "types"), jv_get(b.root, "types"), a.node, b.node, 0, *matches)
}

fun sl_issue(project, program: int, message: &string) -> bool {
    name := sh_text(program, 3, 0)
    sh_issue(project, sh_read(program, 3, 4), sh_read(program, 3, 5), "Program {name}: {message}")
    return false
}

fun sl_pair(project, program, vertex, fragment: int) -> bool {
    v := sh_read(vertex, 2, 6)
    f := sh_read(fragment, 2, 6)
    if v == 0 || f == 0 {
        return sl_issue(project, program, "Invalid shader reflection JSON")
    }
    matches: map[SlPair, bool]
    outputs := jv_get(v, "outputs")
    inputs := jv_get(f, "inputs")
    varying: map[SlPair, int]
    for i in 0..kc_jv_count(outputs) {
        item := kc_jv_at(outputs, i)
        location := jv_int(item, "location", -1)
        if location >= 0 {
            component := jv_int(item, "component")
            varying[SlPair{a: location, b: component}] = item
        }
    }
    for i in 0..kc_jv_count(inputs) {
        input := kc_jv_at(inputs, i)
        location := jv_int(input, "location", -1)
        if location < 0 {
            continue
        }
        component := jv_int(input, "component")
        output := varying.get(SlPair{a: location, b: component}) or 0
        if output == 0 || !sl_same(SlBinding{root: v, node: output}, SlBinding{root: f, node: input}, *matches) {
            name := jv_text(input, "name")
            return sl_issue(project, program, "vertex output / fragment input mismatch at location {location} ({name})")
        }
    }
    bindings: map[SlPair, SlBinding]
    categories: list[string] = {"ubos", "ssbos", "separate_images", "separate_samplers", "textures", "images"}
    for side in 0..2 {
        root := side == 0 ? v : f
        for index, kind in &categories {
            resources := jv_get(root, kind)
            for i in 0..kc_jv_count(resources) {
                item := kc_jv_at(resources, i)
                set_id := jv_int(item, "set")
                binding := jv_int(item, "binding")
                key := SlPair{a: set_id, b: binding}
                current := SlBinding{root: root, node: item, category: index}
                if previous := bindings.get(key) {
                    if !sl_same(previous, current, *matches) {
                        name := jv_text(item, "name")
                        return sl_issue(project, program, "incompatible resource types/layouts at set:binding {set_id}:{binding} ({name})")
                    }
                } else {
                    bindings[key] = current
                }
            }
        }
    }
    vp := jv_get(v, "push_constants")
    fp := jv_get(f, "push_constants")
    if kc_jv_count(vp) != 0 && kc_jv_count(fp) != 0 &&
    !sl_same(SlBinding{root: v, node: kc_jv_at(vp, 0)}, SlBinding{root: f, node: kc_jv_at(fp, 0)}, *matches) {
        return sl_issue(project, program, "incompatible push constant layouts")
    }
    return true
}
