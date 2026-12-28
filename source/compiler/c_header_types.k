@safe extern fun kc_cb_abi(result, identity: int) -> int

@safe extern fun kc_cb_argument(handle, spelling: int)

struct CbOutput {
    binding: int
    alias, text: string
    names: map[string, bool]
    assigned: map[string, string]
    records: map[int, string]
}

fun cb_store(g: &CbOutput, table: int, key, value: &string) {
    kc_bh_put(g.binding, table, tc_native_text(key), tc_native_text(value))
}

fun cb_lower(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' {
        return ch + u8(32)
    }
    return ch
}

fun cb_without_prefix(name, alias: &string) -> int {
    n := alias.len
    if name.len <= n + 1 {
        return 0
    }
    first := name[n]
    next := name[n + 1]
    if !(first == '_' && cb_ident_start(next)) && !(first >= 'A' && first <= 'Z' && ((next >= 'a' && next <= 'z') || digit(next))) {
        return 0
    }
    for i in 0..n {
        if cb_lower(name[i]) != cb_lower(alias[i]) {
            return 0
        }
    }
    return first == '_' ? n + 1 : n
}

// SDL_CreateWindow becomes CreateWindow and vkCreateInstance becomes
// CreateInstance. On collision retain the full C name, then try a suffix.
fun cb_name(g: *CbOutput, raw: &string) -> string {
    if existing := g.assigned.get(raw) {
        return existing.clone()
    }
    name := raw[cb_without_prefix(raw, g.alias)..].clone()
    if header_reserved(&name) {
        name.push(u8('_'))
    }
    if g.names.has(&name) {
        base := raw.clone()
        if header_reserved(raw) {
            base.push(u8('_'))
        }
        name = base.clone()
        i := 2
        for g.names.has(&name) {
            name = "{base}_{i}"
            i += 1
        }
    }
    g.names[name] = true
    g.assigned[raw.clone()] = name.clone()
    return name
}

fun cb_record_native(record: &CbRecord) -> string {
    if record.alias.len != 0 {
        return record.alias.clone()
    }
    if record.tag.len == 0 {
        return ""
    }
    prefix := record.variant ? "union" : "struct"
    return "{prefix} {record.tag}"
}

fun cb_record_id(record: &CbRecord) -> &string {
    if record.alias.len != 0 {
        return record.alias
    }
    return record.tag
}

fun cb_record_name(g: *CbOutput, p: &CbParser, index: int) -> string {
    if existing := g.records.get(index) {
        return existing.clone()
    }
    record := &p.records[index]
    raw := cb_record_id(record)
    if raw.len == 0 {
        return ""
    }
    name := cb_name(*g, raw)
    g.records[index] = name.clone()
    cb_store(g, 0, &name, cb_record_native(record))
    if !record.defined {
        kc_bh_put(g.binding, 2, tc_native_text(&name), 1)
    }
    return name
}

fun cb_spelling(g: *CbOutput, p: &CbParser, id: int, param, by_value: bool, depth: int = 0) -> string {
    if id == 0 || depth > 128 {
        return ""
    }
    t := &p.types[id]
    switch t.kind {
    case CbKind.Base:
        return t.base.clone()
    case CbKind.Enumeration:
        if t.large {
            return "i64"
        }
        return "i32"
    case CbKind.Record:
        record := &p.records[t.record]
        if !record.own || (by_value && !record.defined) || sh_starts(cb_record_id(record), "__") {
            return ""
        }
        return cb_record_name(*g, p, t.record)
    case CbKind.Pointer:
        child := &p.types[t.to]
        if t.to == 0 || child.kind == CbKind.Function {
            return "ptr[void]"
        }
        if param && child.kind == CbKind.Base && child.base == "u8" && child.constant {
            return "cstr"
        }
        inner := cb_spelling(*g, p, t.to, false, false, depth + 1)
        if inner.len == 0 {
            return "ptr[void]"
        }
        return "ptr[{inner}]"
    default:
        return ""
    }
}

fun cb_function_pointer(p: &CbParser, node: int) -> int {
    t := &p.types[node]
    return t.kind == CbKind.Pointer && t.to != 0 && p.types[t.to].kind == CbKind.Function ? t.to : 0
}

// A callback's C prototype must distinguish plain char and long and
// preserve the qualifiers of each pointed-to type.
fun cb_native_type(p: &CbParser, id: int) -> string {
    node := id
    pointers: list[int]
    for node != 0 && p.types[node].kind == CbKind.Pointer {
        pointers.push(node)
        node = p.types[node].to
    }
    if node == 0 {
        return ""
    }
    t := &p.types[node]
    text: string
    needed := false
    if t.kind == CbKind.Base {
        if t.native.len != 0 {
            text = t.native.clone()
            needed = true
        } else {
            text = t.base.clone()
        }
    } else if t.kind == CbKind.Record {
        text = cb_record_native(&p.records[t.record])
    }
    if text.len == 0 {
        return ""
    }
    for pointers.len > 0 {
        if p.types[node].constant {
            text.push(" const")
            needed = true
        }
        text.push(" *")
        node = pointers.pop() or break
    }
    if needed {
        return text
    }
    return ""
}

fun cb_callback(g: &CbOutput, p: &CbParser, key: &string, id: int) {
    signature := &p.types[id]
    if signature.kind != CbKind.Function || signature.to == 0 {
        return
    }
    result := cb_native_type(p, signature.to)
    params: list[string]
    needed := result.len != 0
    for node in &signature.parameters {
        text := cb_native_type(p, node)
        needed = needed || text.len != 0
        params.push(text)
    }
    if !needed {
        return
    }
    joined := cg_join(&params, ",")
    handle := kc_cb_abi(tc_native_text(&result), tc_native_text("{result}({joined})"))
    for param in &params {
        kc_cb_argument(handle, tc_native_text(param))
    }
    kc_bh_put(g.binding, 0, tc_native_text("#callback:{key}"), handle)
}

fun cb_prototype(g: *CbOutput, p: &CbParser, id: int, depth: int = 0) -> string {
    signature := &p.types[id]
    if signature.variadic || depth > 128 {
        return ""
    }
    params: list[string]
    for node in &signature.parameters {
        nested := cb_function_pointer(p, node)
        if nested != 0 {
            text := cb_prototype(*g, p, nested, depth + 1)
            if text.len == 0 {
                return ""
            }
            params.push("({text})")
        } else {
            text := cb_spelling(*g, p, node, false, true)
            if text.len == 0 {
                return ""
            }
            params.push(text)
        }
    }
    text := "fun({cg_join(&params)})"
    if p.types[signature.to].base != "void" {
        nested := cb_function_pointer(p, signature.to)
        result: string
        if nested != 0 {
            result = cb_prototype(*g, p, nested, depth + 1)
        } else {
            result = cb_spelling(*g, p, signature.to, false, true)
        }
        if result.len == 0 {
            return ""
        }
        text.push(" -> {result}")
    }
    return text
}

fun cb_field_type(g: *CbOutput, p: &CbParser, id: int) -> string {
    callback := cb_function_pointer(p, id)
    if callback != 0 {
        return cb_prototype(*g, p, callback)
    }
    if p.types[id].kind != CbKind.Array {
        return cb_spelling(*g, p, id, false, true)
    }
    node := id
    dims: string
    for p.types[node].kind == CbKind.Array {
        if p.types[node].length <= 0 {
            return ""
        }
        dims.push("[{p.types[node].length}]")
        node = p.types[node].to
    }
    if cb_function_pointer(p, node) != 0 {
        return ""
    }
    element := cb_spelling(*g, p, node, false, true)
    if element.len == 0 {
        return ""
    }
    if p.types[node].kind == CbKind.Pointer {
        return "({element}){dims}"
    }
    return "{element}{dims}"
}
