// A single reader for reflection files, editor messages and documentation.
// Node handles are allocated in the current request's arena. A malformed
// message never becomes a usable prefix, even inside a nested container.
@safe extern fun kc_jv_new(kind, value: int) -> int

@safe extern fun kc_jv_push(container, key, value: int)

@safe extern fun kc_jv_object(node: int) -> bool

struct JvToken {
    value, next: int
}

struct JvFrame {
    node, key: int
    object: bool
}

fun jv_skip(text: &string, pos: int) -> int {
    i := pos
    for i < text.len && (text[i] == ' ' || text[i] == '\t' || text[i] == '\n' || text[i] == '\r') {
        i += 1
    }
    return i
}

fun jv_hex(text: &string, pos: int) -> int {
    if text.len - pos < 4 {
        return -1
    }
    value := 0
    for i in pos..pos + 4 {
        part := hex_digit(text[i])
        if part < 0 {
            return -1
        }
        value = value * 16 + part
    }
    return value
}

fun jv_unicode(out: *string, text: &string, start: int) -> int {
    value := jv_hex(text, start)
    // A NUL cannot be represented losslessly by the native node storage.
    if value <= 0 || (value >= 0xdc00 && value <= 0xdfff) {
        return 0
    }
    pos := start + 4
    if value >= 0xd800 && value <= 0xdbff {
        if text.len - pos < 6 || text[pos] != '\\' || text[pos + 1] != 'u' {
            return 0
        }
        low := jv_hex(text, pos + 2)
        if low < 0xdc00 || low > 0xdfff {
            return 0
        }
        value = 0x10000 + ((value - 0xd800) << 10) + (low - 0xdc00)
        pos += 6
    }
    if value < 0x80 {
        out.push(u8(value))
    } else {
        if value < 0x800 {
            out.push(u8(0xc0 | (value >> 6)))
        } else {
            if value < 0x10000 {
                out.push(u8(0xe0 | (value >> 12)))
            } else {
                out.push(u8(0xf0 | (value >> 18)))
                out.push(u8(0x80 | ((value >> 12) & 63)))
            }
            out.push(u8(0x80 | ((value >> 6) & 63)))
        }
        out.push(u8(0x80 | (value & 63)))
    }
    return pos
}

fun jv_string(text: &string, start: int) -> JvToken {
    i := start + 1
    segment := i
    out: string
    for i < text.len {
        ch := text[i]
        if ch == '"' {
            if segment == start + 1 {
                return JvToken{value: tc_native_text(text[segment..i]), next: i + 1}
            }
            out.push(text[segment..i])
            return JvToken{value: tc_native_text(&out), next: i + 1}
        }
        if ch < 32 {
            break
        }
        if ch != '\\' {
            i += 1
            continue
        }
        out.push(text[segment..i])
        i += 1
        if i == text.len {
            break
        }
        escaped := text[i]
        i += 1
        switch escaped {
        case '"', '\\', '/':
            out.push(escaped)
        case 'n':
            out.push(u8(10))
        case 't':
            out.push(u8(9))
        case 'r':
            out.push(u8(13))
        case 'b':
            out.push(u8(8))
        case 'f':
            out.push(u8(12))
        case 'u':
            i = jv_unicode(*out, text, i)
            if i == 0 {
                return {}
            }
        default:
            return {}
        }
        segment = i
    }
    return {}
}

fun jv_digits(text: &string, start: int) -> int {
    i := start
    for i < text.len && digit(text[i]) {
        i += 1
    }
    return i
}

fun jv_number_end(text: &string, start: int) -> int {
    i := text[start] == '-' ? start + 1 : start
    if i == text.len || !digit(text[i]) {
        return 0
    }
    i = text[i] == '0' ? i + 1 : jv_digits(text, i)
    if i < text.len && text[i] == '.' {
        end := jv_digits(text, i + 1)
        if end == i + 1 {
            return 0
        }
        i = end
    }
    if i < text.len && (text[i] == 'e' || text[i] == 'E') {
        i += 1
        if i < text.len && (text[i] == '+' || text[i] == '-') {
            i += 1
        }
        end := jv_digits(text, i)
        if end == i {
            return 0
        }
        i = end
    }
    return i
}

fun jv_scalar(text: &string, start: int) -> JvToken {
    if text[start] == '"' {
        token := jv_string(text, start)
        if token.next != 0 {
            return JvToken{value: kc_jv_new('s', token.value), next: token.next}
        }
        return {}
    }
    if text[start] == 't' && sh_starts(text[start..], "true") {
        return JvToken{value: kc_jv_new('b', 1), next: start + 4}
    }
    if text[start] == 'f' && sh_starts(text[start..], "false") {
        return JvToken{value: kc_jv_new('b', 0), next: start + 5}
    }
    if text[start] == 'n' && sh_starts(text[start..], "null") {
        return JvToken{value: kc_jv_new('z', 0), next: start + 4}
    }
    end := jv_number_end(text, start)
    if end == 0 {
        return {}
    }
    return JvToken{value: kc_jv_new('n', tc_native_text(text[start..end])), next: end}
}

// Iterative descent. The number of open containers never consumes the C stack.
fun jv_parse(text: &string) -> int {
    stack: list[JvFrame]
    pos := jv_skip(text, 0)
    want_key := false
    for pos < text.len {
        if want_key {
            if text[pos] != '"' {
                return 0
            }
            key := jv_string(text, pos)
            if key.next == 0 {
                return 0
            }
            pos = jv_skip(text, key.next)
            if pos == text.len || text[pos] != ':' {
                return 0
            }
            stack[stack.len - 1].key = key.value
            pos = jv_skip(text, pos + 1)
            if pos == text.len {
                return 0
            }
        }
        value := 0
        if text[pos] == '{' || text[pos] == '[' {
            object := text[pos] == '{'
            value = kc_jv_new(object ? 'o' : 'a', 0)
            pos = jv_skip(text, pos + 1)
            if pos == text.len || stack.len >= 256 {
                return 0
            }
            if text[pos] != (object ? '}' : ']') {
                stack.push(JvFrame{node: value, object: object})
                want_key = object
                continue
            }
            pos += 1
        } else {
            token := jv_scalar(text, pos)
            if token.value == 0 {
                return 0
            }
            value = token.value
            pos = token.next
        }
        for {
            pos = jv_skip(text, pos)
            if stack.len == 0 {
                return pos == text.len ? value : 0
            }
            if pos == text.len {
                return 0
            }
            frame := stack[stack.len - 1]
            kc_jv_push(frame.node, frame.key, value)
            if text[pos] == ',' {
                pos = jv_skip(text, pos + 1)
                want_key = frame.object
                break
            }
            if text[pos] != (frame.object ? '}' : ']') {
                return 0
            }
            pos += 1
            value = frame.node
            _ = stack.pop()
        }
    }
    return 0
}

export fun kc_json_parse(pointer: int) -> int {
    if pointer == 0 {
        return 0
    }
    text := tr_text(pointer)
    if !sh_utf8(pointer, text.len) {
        return 0
    }
    return jv_parse(&text)
}

fun kc_jv_parse(text: int) -> int {
    node := kc_json_parse(text)
    return kc_jv_object(node) ? node : 0
}

@safe extern fun kc_jv_get(value, key: int) -> int

@safe extern fun kc_jv_count(value: int) -> int

@safe extern fun kc_jv_at(value, index: int) -> int

@safe extern fun kc_jv_text(value: int) -> int

@safe extern fun kc_jv_number(value, missing: int) -> int

@safe extern fun kc_jv_true(value: int) -> bool

fun jv_get(value: int, key: &string) -> int = kc_jv_get(value, sh_store(key))

fun jv_text(value: int, key: &string) -> string = tr_text(kc_jv_text(jv_get(value, key)))

fun jv_int(value: int, key: &string, missing: int = 0) -> int = kc_jv_number(jv_get(value, key), missing)

fun jv_encoded(out: *string, value: int) {
    hex := "0123456789abcdef"
    out.push("\\u")
    for index in 0..4 {
        out.push(hex[(value >> (12 - index * 4)) & 15])
    }
}

// JSON sent to the editor uses UTF-8. Generated catalogs and shader output
// use ASCII escapes, including both UTF-16 halves of a supplementary rune.
fun jv_quote(text: &string, ascii: bool = true) -> string {
    out: string
    out.reserve(text.len + 2)
    out.push(u8('"'))
    start, i := 0, 0
    for i < text.len {
        ch := int(text[i])
        if ch >= 32 && ch < 127 && ch != '"' && ch != '\\' {
            i += 1
            continue
        }
        if ch >= 127 {
            width := ch == 127 ? 1 : cp_utf8_width(text, i, ch)
            if !ascii && width != 0 {
                i += width
                continue
            }
            out.push(text[start..i])
            if width == 0 {
                jv_encoded(*out, 0xfffd)
                i += 1
            } else {
                code := ch & (width == 1 ? 127 : width == 2 ? 31 : width == 3 ? 15 : 7)
                for index in 1..width {
                    code = (code << 6) | (int(text[i + index]) & 63)
                }
                if code >= 0x10000 {
                    jv_encoded(*out, 0xd800 + ((code - 0x10000) >> 10))
                    jv_encoded(*out, 0xdc00 + ((code - 0x10000) & 1023))
                } else {
                    jv_encoded(*out, code)
                }
                i += width
            }
            start = i
            continue
        }
        out.push(text[start..i])
        if ch == '"' || ch == '\\' {
            out.push(u8('\\'))
            out.push(u8(ch))
        } else if ch == 10 {
            out.push("\\n")
        } else if ch == 13 {
            out.push("\\r")
        } else if ch == 9 {
            out.push("\\t")
        } else if ascii && ch == 8 {
            out.push("\\b")
        } else if ascii && ch == 12 {
            out.push("\\f")
        } else {
            jv_encoded(*out, ch)
        }
        i += 1
        start = i
    }
    out.push(text[start..])
    out.push(u8('"'))
    return out
}

// The framing reader supplies exactly one document at a time.
fun kc_verify_json_input() {
    escaped := "{{\"value\":\"\\u0411\\uD83D\\uDE00\\n\",\"set\":[{{}},true,null,-2.25e+10],\"n\":42}}"
    root := kc_jv_parse(sh_store(&escaped))
    assert(root != 0 && jv_text(root, "value") == "Б😀\n")
    assert(jv_int(root, "n") == 42 && jv_int(root, "absent", -1) == -1)
    quoted := jv_quote("Б😀\n")
    assert(quoted == "\"\\u0411\\ud83d\\ude00\\n\"")
    assert(jv_quote("Б😀\n", false) == "\"Б😀\\n\"")
    assert(tr_text(jv_string(&quoted, 0).value) == "Б😀\n")
    values := jv_get(root, "set")
    assert(kc_jv_count(values) == 4 && kc_jv_true(kc_jv_at(values, 1)))
    assert(kc_jv_object(kc_jv_at(values, 0)))
    for bad in & {
        "", " ", "[", "[1", "[,1]", "[1,]", "[1 2]", "[1}}", "{{", "{{:1}}", "{{\"x\":}}", "{{\"x\" 1}}",
        "{{\"x\":1,}}", "{{\"x\":1 \"x\":2}}", "{{}}junk", "{{}}{{}}", "0.", "01", "-01", "1e+", "+2", "1E9999",
        "\"bad\nstring\"", "\"\\", "\"\\b", "\"\\q\"", "\"\\u\"", "\"\\u123", "\"\\uxxyy\"", "\"\\u0000\"",
        "\"\\udc00\"", "\"\\udc00\\ud800\"", "\"\\ud800\"", "\"\\ud800\\u0041\""
    } {
        assert(jv_parse(bad) == 0)
    }
    nested: string
    for i in 0..256 {
        _ = i
        nested.push(u8('['))
    }
    for i in 0..256 {
        _ = i
        nested.push(u8(']'))
    }
    assert(jv_parse(&nested) != 0)
    assert(jv_parse("[{nested}]") == 0)
}
