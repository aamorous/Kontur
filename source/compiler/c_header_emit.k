fun cb_emit_record(g: *CbOutput, p: &CbParser, index: int) {
    record := &p.records[index]
    if !record.own || sh_starts(cb_record_id(record), "__") {
        return
    }
    name := cb_record_name(*g, p, index)
    if name.len == 0 {
        return
    }
    if !record.defined {
        g.text.push((kc_english() ? "struct {name} {{}}    // opaque C type. Use ptr[{name}] only\n" : "struct {name} {{}}    // только ptr[{name}]: что внутри, C не показывает\n"))
        return
    }
    g.text.push("struct {name} {{\n")
    seen: map[string, bool]
    for field in &record.fields {
        spelling: string
        if !field.bits {
            spelling = cb_field_type(*g, p, field.node)
        }
        if spelling.len == 0 || seen.has(field.name) {
            reason := field.bits ? (kc_english() ? "bit fields are not accessible" : "битовое поле — не достать") : p.types[field.node].kind == CbKind.Array ? (kc_english() ? "C arrays of unknown length or function arrays are not accessible" : "массив C (без известной длины или из функций) — не достать") : (kc_english() ? "no corresponding Kontur type" : "такого типа в Kontur нет")
            g.text.push("    // {field.name}: {reason}\n")
            continue
        }
        seen[field.name.clone()] = true
        key := field.name.clone()
        if header_reserved(&key) {
            key.push(u8('_'))
            cb_store(g, 1, "{name}.{key}", field.name)
        }
        callback := cb_function_pointer(p, field.node)
        if callback != 0 {
            cb_callback(g, p, "{name}.{key}", callback)
        }
        g.text.push("    {key}: {spelling}\n")
    }
    g.text.push("}}\n")
}

fun cb_emit_variable(g: *CbOutput, raw, type_name: &string, constant: bool) {
    name := cb_name(*g, raw)
    cb_store(g, 0, &name, raw)
    if constant {
        kc_bh_put(g.binding, 0, tc_native_text("#const:{name}"), 1)
    }
    g.text.push("{name}: {type_name}\n")
}

fun cb_emit_values(g: *CbOutput, p: &CbParser, path: &string) {
    for v in &p.variables {
        if !v.own || sh_starts(v.name, "__") {
            continue
        }
        text := cb_field_type(*g, p, v.node)
        if text.len != 0 {
            node := v.node
            for p.types[node].kind == CbKind.Array {
                node = p.types[node].to
            }
            cb_emit_variable(*g, v.name, &text, p.types[node].constant)
        }
    }
    // On some platforms these lvalues are exposed through macros.
    if path_leaf(path) == "stdio.h" {
        for stream in & {"stdin", "stdout", "stderr"} {
            if !p.variable_ids.has(stream) {
                cb_emit_variable(*g, stream, "ptr[void]", true)
            }
        }
    }
    if path_leaf(path) == "errno.h" && !p.variable_ids.has("errno") {
        cb_emit_variable(*g, "errno", "i32", false)
    }
    for callback in &p.callbacks {
        if !callback.own || sh_starts(callback.name, "__") {
            continue
        }
        text := cb_prototype(*g, p, callback.node)
        if text.len != 0 {
            name := cb_name(*g, callback.name)
            cb_callback(g, p, &name, callback.node)
            g.text.push("type {name} {text}\n")
        }
    }
}

fun cb_emit_function(g: *CbOutput, p: &CbParser, item: &CbItem) {
    if !item.own || sh_starts(item.name, "__") {
        return
    }
    t := &p.types[item.node]
    problem, output: string
    params: list[string]
    names: map[string, bool]
    if t.variadic {
        problem = (kc_english() ? "variable argument count" : "переменное число аргументов").clone()
    }
    for i, node in &t.parameters {
        if problem.len != 0 {
            break
        }
        callback := cb_function_pointer(p, node)
        text: string
        if callback != 0 {
            text = cb_prototype(*g, p, callback)
        } else {
            text = cb_spelling(*g, p, node, true, true)
        }
        if text.len == 0 {
            problem = (kc_english() ? "unsupported parameter type in Kontur" : "параметр такого типа, какого в Kontur нет").clone()
            break
        }
        raw := &t.names[i]
        begin := 0
        for begin + 1 < raw.len && raw[begin] == '_' {
            begin += 1
        }
        label := raw[begin..].clone()
        if label.len == 0 || header_reserved(&label) || names.has(&label) || !cb_ident_start(label[0]) {
            label = "a{i}"
        }
        for names.has(&label) {
            label.push(u8('_'))
        }
        names[label] = true
        params.push("{label}: {text}")
    }
    if problem.len == 0 && p.types[t.to].base != "void" {
        result := cb_spelling(*g, p, t.to, false, true)
        if result.len == 0 {
            problem = (kc_english() ? "unsupported return type in Kontur" : "результат такого типа, какого в Kontur нет").clone()
        } else {
            output = " -> {result}"
        }
    }
    name := cb_name(*g, item.name)
    if problem.len > 0 {
        g.text.push((kc_english() ? "// {item.name}: unavailable — {problem}\n" : "// {item.name}: нет — {problem}\n"))
        cb_store(g, 3, &name, "{item.name}: {problem}")
        return
    }
    cb_store(g, 0, &name, item.name)
    for i, node in &t.parameters {
        callback := cb_function_pointer(p, node)
        if callback != 0 {
            cb_callback(g, p, "{name}.{i}", callback)
        }
    }
    g.text.push("extern fun {name}({cg_join(&params)}){output}\n")
}

fun cb_declarations(g: *CbOutput, p: &CbParser, path: &string) {
    g.text.push((kc_english() ? "// {path} as seen by Kontur (generated by kontur bind \"{path}\" {g.alias})\npackage {g.alias}\n\n" : "// {path}, как его видит Kontur (сделано из заголовка: kontur bind \"{path}\" {g.alias})\npackage {g.alias}\n\n"))
    for i in 0..p.records.len {
        cb_emit_record(*g, p, i)
    }
    g.text.push(u8(10))
    cb_emit_values(*g, p, path)
    g.text.push(u8(10))
    for item in &p.functions {
        cb_emit_function(*g, p, item)
    }
    g.text.push(u8(10))
    for item in &p.members {
        if item.own && !sh_starts(item.name, "__") {
            name := cb_name(*g, item.name)
            spelling := item.large ? "i64" : "i32"
            g.text.push("const {name}: {spelling} = {item.value}\n")
        }
    }
}
