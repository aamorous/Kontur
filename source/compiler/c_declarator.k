// The type table has one invalid entry at zero. A declarator can use the
// same typedef as its neighbours without modifying the underlying type.
fun cb_type(p: *CbParser, node: CbType) -> int {
    id := p.types.len
    p.types.push(node)
    return id
}

fun cb_base(p: *CbParser, base: &string) -> int {
    if id := p.base_ids.get(base) {
        return id
    }
    id := cb_type(*p, CbType{kind: CbKind.Base, base: base.clone()})
    p.base_ids[base.clone()] = id
    return id
}

fun cb_integer(p: *CbParser, info: CbInteger) -> int {
    slot := (info.unsigned ? 1 : 0) | (info.signed ? 2 : 0) | (info.character ? 4 : 0) | (info.short ? 8 : 0)
    slot |= info.longs == 0 ? 0 : info.longs == 1 ? 16 : 32
    if p.integer_ids[slot] == 0 {
        node := cb_integer_type(info, p.long64)
        id := cb_type(*p, node)
        p.integer_ids[slot] = id
    }
    return p.integer_ids[slot]
}

fun cb_skip_pair(p: *CbParser, left, right: &string) {
    if !cb_accept(*p, left) {
        return
    }
    depth := 1
    for p.at < p.tokens.len && depth > 0 {
        if cb_word(p) == left {
            depth += 1
        } else if cb_word(p) == right {
            depth -= 1
        }
        p.at += 1
    }
}

fun cb_qualifiers(p: *CbParser) -> bool {
    constant := false
    for cb_kind(p) == CbTokenKind.Word {
        switch cb_word(p) {
        case "__attribute__", "__attribute", "__asm__", "__asm", "asm", "__declspec", "_Alignas", "alignas", "__nonnull":
            p.at += 1
            cb_skip_pair(*p, "(", ")")
            continue
        case "const", "__const", "__const__":
            constant = true
        case "volatile", "__volatile__", "restrict", "__restrict", "__restrict__", "_Nullable", "_Nonnull", "_Null_unspecified":
            p.at += 1
            continue
        case "__extension__", "inline", "__inline", "__inline__", "_Noreturn", "__forceinline", "register", "auto", "_Thread_local", "__thread", "__cdecl", "__stdcall", "__fastcall", "_Atomic":
            p.at += 1
            continue
        default:
            return constant
        }
        p.at += 1
    }
    return constant
}

fun cb_starts_type(p: &CbParser) -> bool {
    if cb_kind(p) != CbTokenKind.Word {
        return false
    }
    name := cb_word(p)
    switch name {
    case "void", "char", "short", "int", "long", "signed", "unsigned", "__signed__", "float", "double", "_Bool", "bool":
        return true
    case "struct", "union", "enum", "const", "volatile", "__extension__", "_Complex", "__int128", "__builtin_va_list", "_Float128", "__float128":
        return true
    }
    return p.typedefs.has(name)
}

struct CbInteger {
    longs: int
    unsigned, signed, character, short: bool
}

fun cb_integer_type(info: CbInteger, long64: bool) -> CbType {
    result := CbType{kind: CbKind.Base}
    if info.character {
        result.base = info.signed && !info.unsigned ? "i8" : "u8"
        if !info.unsigned && !info.signed {
            result.native = "char"
        }
    } else if info.short {
        result.base = info.unsigned ? "u16" : "i16"
    } else if info.longs >= 2 || (info.longs == 1 && long64) {
        result.base = info.unsigned ? "u64" : "i64"
    } else {
        result.base = info.unsigned ? "u32" : "i32"
    }
    if info.longs != 0 {
        prefix := info.unsigned ? "unsigned " : ""
        name := info.longs > 1 ? "long long" : "long"
        result.native = "{prefix}{name}"
    }
    return result
}

// Record IDs stay valid while a nested definition grows the table.
fun cb_record(p: *CbParser, variant, own: bool) -> int {
    _ = cb_qualifiers(*p)
    tag: string
    if cb_kind(p) == CbTokenKind.Word {
        tag = cb_word(p).clone()
        p.at += 1
    }
    index := p.records.len
    if tag.len != 0 {
        key := "{variant}:{tag}"
        if found := p.tags.get(&key) {
            index = found
        } else {
            p.tags[key] = index
        }
    }
    if index == p.records.len {
        p.records.push(CbRecord{tag: tag, variant: variant, own: own})
    }
    _ = cb_qualifiers(*p)
    if cb_accept(*p, "{{") {
        cb_fields(*p, index)
    }
    return cb_type(*p, CbType{kind: CbKind.Record, record: index})
}

fun cb_enum(p: *CbParser, own: bool) -> int {
    _ = cb_qualifiers(*p)
    if cb_kind(p) == CbTokenKind.Word {
        p.at += 1
    }
    if cb_accept(*p, ":") {
        for p.at < p.tokens.len && cb_word(p) != "{{" && cb_word(p) != ";" {
            p.at += 1
        }
    }
    large := false
    if cb_accept(*p, "{{") {
        large = cb_enumerators(*p, own)
    }
    return cb_type(*p, CbType{kind: CbKind.Enumeration, large: large})
}

struct CbSpec {
    node: int
    alias: bool
}

fun cb_enter(p: *CbParser) -> bool {
    if p.depth >= 128 {
        p.excessive = true
        p.at = p.tokens.len
        return false
    }
    p.depth += 1
    return true
}

fun cb_specifiers(p: *CbParser) -> CbSpec {
    if !cb_enter(*p) {
        return CbSpec{}
    }
    defer {
        p.depth -= 1
    }
    result: CbSpec
    constant := false
    integer := false
    info: CbInteger
    for {
        if cb_qualifiers(*p) {
            constant = true
        }
        if cb_kind(p) != CbTokenKind.Word {
            break
        }
        // Once a complete specifier is known the next name is a declarator.
        if result.node != 0 {
            break
        }
        switch cb_word(p) {
        case "typedef":
            result.alias = true
        case "extern", "static":
            p.at += 1
            continue
        case "_Static_assert", "static_assert":
            return CbSpec{}
        case "unsigned":
            info.unsigned = true
            integer = true
        case "signed", "__signed__", "__signed":
            info.signed = true
            integer = true
        case "long":
            info.longs += 1
            integer = true
        case "short":
            info.short = true
            integer = true
        case "char":
            info.character = true
            integer = true
        case "int":
            integer = true
        case "void":
            result.node = cb_base(*p, "void")
        case "float":
            result.node = cb_base(*p, "f32")
        case "double":
            result.node = cb_base(*p, info.longs > 0 ? "" : "f64")
        case "_Bool", "bool":
            result.node = cb_base(*p, "bool")
        case "_Complex", "__int128", "_Float128", "__float128", "__builtin_va_list", "__typeof__", "typeof", "__typeof":
            p.at += 1
            cb_skip_pair(*p, "(", ")")
            result.node = cb_base(*p, "")
            continue
        case "struct", "union":
            variant := cb_word(p) == "union"
            own := cb_own(p)
            p.at += 1
            result.node = cb_record(*p, variant, own)
            continue
        case "enum":
            own := cb_own(p)
            p.at += 1
            result.node = cb_enum(*p, own)
            continue
        default:
            if integer {
                break
            }
            id := p.typedefs.get(cb_word(p)) or 0
            if id == 0 {
                break
            }
            result.node = id
        }
        p.at += 1
    }
    if result.node == 0 && integer {
        result.node = cb_integer(*p, info)
    }
    if result.node != 0 && constant && !p.types[result.node].constant {
        if id := p.const_ids.get(result.node) {
            result.node = id
        } else {
            node := p.types[result.node].clone()
            node.constant = true
            id := cb_type(*p, node)
            p.const_ids[result.node] = id
            result.node = id
        }
    }
    return result
}

fun cb_skip_value(p: *CbParser, end: &string) {
    for p.at < p.tokens.len && cb_word(p) != "," && cb_word(p) != end {
        switch cb_word(p) {
        case "(":
            cb_skip_pair(*p, "(", ")")
        case "{{":
            cb_skip_pair(*p, "{{", "}}")
        case "[":
            cb_skip_pair(*p, "[", "]")
        default:
            p.at += 1
        }
    }
}

fun cb_skip_declaration(p: *CbParser, inside: bool) {
    for p.at < p.tokens.len {
        if cb_accept(*p, ";") || (inside && cb_word(p) == "}}") {
            return
        }
        switch cb_word(p) {
        case "(":
            cb_skip_pair(*p, "(", ")")
        case "{{":
            cb_skip_pair(*p, "{{", "}}")
        default:
            p.at += 1
        }
    }
}

fun cb_fields(p: *CbParser, index: int) {
    fields: list[CbField]
    for p.at < p.tokens.len && cb_word(p) != "}}" {
        if cb_accept(*p, ";") {
            continue
        }
        base := cb_specifiers(*p).node
        if base == 0 {
            cb_skip_declaration(*p, true)
            continue
        }
        if cb_word(p) == ";" && p.types[base].kind == CbKind.Record {
            nested := p.types[base].record
            if p.records[nested].tag.len == 0 {
                for field in &p.records[nested].fields {
                    fields.push(field.clone())
                }
                p.at += 1
                continue
            }
        }
        for {
            field := cb_declarator(*p, base)
            if cb_accept(*p, ":") {
                field.bits = true
                for p.at < p.tokens.len && cb_word(p) != "," && cb_word(p) != ";" && cb_word(p) != "}}" {
                    p.at += 1
                }
            }
            _ = cb_qualifiers(*p)
            if field.name.len > 0 {
                fields.push(field)
            }
            if !cb_accept(*p, ",") {
                break
            }
        }
        cb_skip_declaration(*p, true)
    }
    p.records[index].defined = cb_accept(*p, "}}")
    p.records[index].fields = fields
}

fun cb_enumerators(p: *CbParser, own: bool) -> bool {
    next := 0
    large := false
    known := true
    for p.at < p.tokens.len && !cb_accept(*p, "}}") {
        if cb_kind(p) != CbTokenKind.Word {
            p.at += 1
            continue
        }
        name := cb_word(p).clone()
        p.at += 1
        _ = cb_qualifiers(*p)
        if cb_accept(*p, "=") {
            first := p.at
            cb_skip_value(*p, "}}")
            last := p.at
            value := cb_eval(*p, first, last)
            known = value.bits != 0
            next = value.value
        }
        if known {
            big := next > 2147483647 || next < -2147483648
            large = large || big
            p.member_ids[name] = p.members.len
            p.members.push(CbEnumerator{name: name, value: next, large: big, own: own})
            next +%= 1
        }
        _ = cb_accept(*p, ",")
    }
    return large
}

fun cb_parameters(p: *CbParser) -> int {
    function := CbType{kind: CbKind.Function}
    p.at += 1
    for p.at < p.tokens.len && cb_word(p) != ")" {
        if cb_accept(*p, "...") {
            function.variadic = true
            continue
        }
        base := cb_specifiers(*p).node
        if base == 0 {
            base = cb_base(*p, "")
        }
        param := cb_declarator(*p, base)
        _ = cb_qualifiers(*p)
        node := param.node
        if p.types[node].kind == CbKind.Array {
            element := p.types[node].to
            node = cb_type(*p, CbType{kind: CbKind.Pointer, to: element})
        } else if p.types[node].kind == CbKind.Function {
            node = cb_type(*p, CbType{kind: CbKind.Pointer, to: node})
        }
        if !(p.types[node].kind == CbKind.Base && p.types[node].base == "void" && param.name.len == 0 && cb_word(p) == ")" && function.parameters.len == 0) {
            function.parameters.push(node)
            function.names.push(param.name.take())
        }
        if !cb_accept(*p, ",") {
            break
        }
    }
    _ = cb_accept(*p, ")")
    return cb_type(*p, function)
}

// Read suffixes left to right, then attach their common base. Neither a
// long pointer chain nor a multidimensional array consumes the call stack.
fun cb_suffixes(p: *CbParser, base: int) -> int {
    first := 0
    previous := 0
    for p.at < p.tokens.len {
        node := 0
        if cb_word(p) == "[" {
            begin := p.at + 1
            cb_skip_pair(*p, "[", "]")
            last := p.at - 1
            size := cb_eval(*p, begin, last)
            length := size.bits != 0 && size.value > 0 && size.value <= (1 << 24) ? size.value : 0
            node = cb_type(*p, CbType{kind: CbKind.Array, length: length})
        } else if cb_word(p) == "(" {
            node = cb_parameters(*p)
        } else {
            break
        }
        if first == 0 {
            first = node
        } else {
            p.types[previous].to = node
        }
        previous = node
    }
    if previous == 0 {
        return base
    }
    p.types[previous].to = base
    return first
}

fun cb_declarator(p: *CbParser, initial: int) -> CbField {
    if !cb_enter(*p) {
        return CbField{node: initial}
    }
    defer {
        p.depth -= 1
    }
    base := initial
    _ = cb_qualifiers(*p)
    for cb_word(p) == "*" || cb_word(p) == "^" {
        p.at += 1
        constant := cb_qualifiers(*p)
        base = cb_type(*p, CbType{kind: CbKind.Pointer, to: base, constant: constant})
    }
    if cb_accept(*p, "(") {
        if cb_word(p) != ")" && cb_word(p) != "..." && !cb_starts_type(p) {
            // For (*f)(int), plug the signature into the fresh pointer
            // chain. No type belonging to a previous typedef is changed.
            hole := cb_type(*p, CbType{kind: CbKind.Hole})
            field := cb_declarator(*p, hole)
            _ = cb_accept(*p, ")")
            outer := cb_suffixes(*p, base)
            if field.node == hole {
                field.node = outer
            } else {
                current := field.node
                for current != 0 && p.types[current].to != hole {
                    current = p.types[current].to
                }
                if current != 0 {
                    p.types[current].to = outer
                }
            }
            return field
        }
        p.at -= 1
    }
    name: string
    if cb_kind(p) == CbTokenKind.Word && !cb_starts_type(p) {
        name = cb_word(p).clone()
        p.at += 1
    }
    _ = cb_qualifiers(*p)
    node := cb_suffixes(*p, base)
    return CbField{name: name, node: node}
}

fun cb_standard(p: *CbParser, word: &string, node: int) -> int {
    if p.types[node].kind != CbKind.Base || p.types[node].base.len == 0 {
        return node
    }
    i := 0
    for i < word.len && word[i] == '_' {
        i += 1
    }
    switch word[i..] {
    case "int8_t":
        return cb_base(*p, "i8")
    case "uint8_t":
        return cb_base(*p, "u8")
    case "int16_t":
        return cb_base(*p, "i16")
    case "uint16_t":
        return cb_base(*p, "u16")
    case "int32_t":
        return cb_base(*p, "i32")
    case "uint32_t":
        return cb_base(*p, "u32")
    case "int64_t", "int_least64_t", "int_fast64_t", "intmax_t":
        return cb_base(*p, "i64")
    case "uint64_t", "uint_least64_t", "uint_fast64_t", "uintmax_t":
        return cb_base(*p, "u64")
    case "size_t", "uintptr_t":
        return cb_base(*p, tc_text(14, 0) == "wasm32" ? "u32" : "u64")
    case "ptrdiff_t", "intptr_t":
        return cb_base(*p, tc_text(14, 0) == "wasm32" ? "i32" : "i64")
    }
    return node
}

fun cb_note(p: *CbParser, field: &CbField, alias, own: bool) {
    name := &field.name
    node := field.node
    if alias {
        node = cb_standard(*p, name, node)
        if !p.typedefs.has(name) {
            p.typedefs[name.clone()] = node
            inner := p.types[node].to
            if p.types[node].kind == CbKind.Pointer && inner != 0 && p.types[inner].kind == CbKind.Function {
                p.callbacks.push(CbItem{name: name.clone(), node: inner, own: own})
            }
        }
        if p.types[node].kind == CbKind.Record {
            record := p.types[node].record
            if p.records[record].alias.len == 0 {
                p.records[record].alias = name.clone()
            }
        }
        return
    }
    cb_symbols[name.clone()] = true
    if p.types[node].kind == CbKind.Function {
        if !p.function_ids.has(name) {
            p.function_ids[name.clone()] = p.functions.len
            p.functions.push(CbItem{name: name.clone(), node: node, own: own})
        }
    } else if !p.variable_ids.has(name) {
        p.variable_ids[name.clone()] = p.variables.len
        p.variables.push(CbItem{name: name.clone(), node: node, own: own})
    }
}

fun cb_declaration(p: *CbParser) {
    own := cb_own(p)
    spec := cb_specifiers(*p)
    if spec.node == 0 {
        cb_skip_declaration(*p, false)
        return
    }
    for {
        field := cb_declarator(*p, spec.node)
        _ = cb_qualifiers(*p)
        if field.name.len > 0 {
            cb_note(*p, &field, spec.alias, own)
        }
        if cb_word(p) == "{{" {
            cb_skip_pair(*p, "{{", "}}")
            return
        }
        if cb_accept(*p, "=") {
            cb_skip_value(*p, ";")
        }
        if !cb_accept(*p, ",") {
            break
        }
    }
    cb_skip_declaration(*p, false)
}
