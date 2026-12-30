@safe extern fun kc_cb_real(input: int) -> int

fun cb_string_byte(out: *string, code: int) {
    switch code {
    case 10:
        out.push("\\n")
    case 9:
        out.push("\\t")
    case 34, 92:
        out.push(u8(92))
        out.push(u8(code))
    case 123, 125:
        // C strings are data, including braces that would start Kontur
        // interpolation. Percent signs pass through unchanged.
        out.push(u8(code))
        out.push(u8(code))
    default:
        if code < 32 || code == 127 {
            hex := "0123456789ABCDEF"
            out.push("\\x")
            out.push(hex[code >> 4])
            out.push(hex[code & 15])
        } else {
            out.push(u8(code))
        }
    }
}

fun cb_strings(p: &CbParser, first, last: int) -> string {
    out: string
    out.push(u8('"'))
    found := false
    for i in first..last {
        text := cb_text(p, i)
        if text == "(" || text == ")" {
            continue
        }
        if p.tokens[i].kind != CbTokenKind.Text || text.len < 2 || text[0] != '"' || text[text.len - 1] != '"' {
            return ""
        }
        found = true
        j := 1
        for j < text.len - 1 {
            part := cb_escape(text, j)
            if part.end == 0 || part.end > text.len - 1 {
                return ""
            }
            cb_string_byte(*out, part.code)
            j = part.end
        }
    }
    if !found {
        return ""
    }
    out.push(u8('"'))
    return out
}

fun cb_real(p: &CbParser, first, last: int) -> string {
    i := first
    for i < last && cb_text(p, i) == "(" {
        i += 1
    }
    negative := i < last && cb_text(p, i) == "-"
    if negative {
        i += 1
    }
    end := last
    for end > i && cb_text(p, end - 1) == ")" {
        end -= 1
    }
    if end != i + 1 || p.tokens[i].kind != CbTokenKind.Number {
        return ""
    }
    spelling := cb_text(p, i)
    size := spelling.len
    suffix := spelling[size - 1]
    if suffix == 'f' || suffix == 'F' || suffix == 'l' || suffix == 'L' {
        size -= 1
    }
    digits := tr_text(kc_cb_real(tc_native_text(spelling[..size])))
    if digits.len == 0 {
        return ""
    }
    if !kb_contains(&digits, ".") && !kb_contains(&digits, "e") {
        digits.push(".0")
    }
    if negative {
        return "-{digits}"
    }
    return digits
}

fun cb_define(g: *CbOutput, p: *CbParser, index, first, last: int) {
    if index < 0 || index >= p.defines.len || first >= last {
        return
    }
    raw := p.defines[index].clone()
    if g.assigned.has(&raw) || p.member_ids.has(&raw) || p.function_ids.has(&raw) || p.typedefs.has(&raw) {
        return
    }
    number := cb_eval(*p, first, last)
    if number.bits != 0 {
        if !number.unsigned && number.value == -9223372036854775808 {
            return
        }
        name := cb_name(*g, &raw)
        width := number.bits == 64 ? 64 : 32
        if number.unsigned {
            value := number.value as u64
            g.text.push("const {name}: u{width} = {value}\n")
        } else {
            g.text.push("const {name}: i{width} = {number.value}\n")
        }
        return
    }
    text := cb_strings(p, first, last)
    if text.len > 0 {
        name := cb_name(*g, &raw)
        g.text.push("const {name} = {text}\n")
        return
    }
    real := cb_real(p, first, last)
    if real.len > 0 {
        name := cb_name(*g, &raw)
        g.text.push("const {name}: f64 = {real}\n")
    }
}

fun cb_probe_index(word: &string) -> int {
    if word.len <= 10 || !sh_starts(word, "__k_probe_") {
        return -1
    }
    index := 0
    for i in 10..word.len {
        if !digit(word[i]) || index > 214748364 {
            return -1
        }
        index = index * 10 + int(word[i]) - int('0')
    }
    return index
}

// Ask the same target preprocessor to expand object-like definitions. A
// header without eligible definitions never starts a second process.
fun cb_macros(g: *CbOutput, p: *CbParser, paths: *CbPaths, include: &string) {
    if p.defines.len == 0 {
        return
    }
    text := include.clone()
    for i, name in &p.defines {
        text.push("\n__k_probe_{i} = {name} ;\n")
    }
    pre := cb_preprocess(&text, false)
    if pre.source == 0 {
        return
    }
    cb_lex(*p, *paths, tr_text(pre.source), true)
    i := 0
    for i + 1 < p.tokens.len {
        if p.tokens[i].kind == CbTokenKind.Word && cb_text(p, i + 1) == "=" {
            index := cb_probe_index(cb_text(p, i))
            if index >= 0 {
                first := i + 2
                i = first
                for i < p.tokens.len && cb_text(p, i) != ";" {
                    i += 1
                }
                cb_define(*g, *p, index, first, i)
            }
        }
        i += 1
    }
}

fun cb_source(binding, header: int, local: bool) -> HeaderTranslation {
    path := tr_text(header)
    include := header_include(&path, local)
    pre := cb_preprocess(&include, true)
    if pre.source == 0 {
        return pre
    }
    paths := CbPaths{want: cb_path(&path, false), tracking: kc_path_tracking()}
    if local {
        paths.file = paths.want.clone()
    }
    p := CbParser{long64: tc_text(13, 0) != "windows" && tc_text(14, 0) != "wasm32"}
    p.types.push(CbType{})
    cb_lex(*p, *paths, tr_text(pre.source))
    for p.at < p.tokens.len {
        before := p.at
        cb_declaration(*p)
        if p.excessive {
            return HeaderTranslation{problem: tc_native_text((kc_english() ? "C declaration nested too deeply" : "слишком глубокое объявление C"))}
        }
        if p.at == before {
            p.at += 1
        }
    }
    g := CbOutput{binding: binding, alias: tc_text(10, binding)}
    cb_declarations(*g, &p, &path)
    cb_macros(*g, *p, *paths, &include)
    return HeaderTranslation{source: tc_native_text(&g.text)}
}
