package builder

import "std:strings"

enum AtomKind {
    Text
    Integer
    Float
    Boolean
    Array
}

struct Atom {
    kind: AtomKind
    text: string
    integer: int
    number: f64
    boolean: bool
}

struct Value {
    atom: Atom
    items: list[Atom]
}

struct Toml {
    source: string
    at, line: int
}

fun toml_error(p: *Toml, why: &string) -> string {
    return "manifest:{p.line + 1}: {why}"
}

fun skip(p: *Toml, lines: bool = false) {
    for p.at < p.source.len {
        c := p.source[p.at]
        if c == ' ' || c == '\t' || c == '\r' || (lines && c == '\n') {
            if c == '\n' {
                p.line += 1
            }
            p.at += 1
        } else if c == '#' {
            for p.at < p.source.len && p.source[p.at] != '\n' {
                p.at += 1
            }
        } else {
            break
        }
    }
}

fun hex_digit(c: u8) -> int {
    if c >= '0' && c <= '9' {
        return int(c - '0')
    }
    if c >= 'a' && c <= 'f' {
        return int(c - 'a') + 10
    }
    if c >= 'A' && c <= 'F' {
        return int(c - 'A') + 10
    }
    return -1
}

fun toml_string(p: *Toml) -> string or string {
    quote := p.source[p.at]
    p.at += 1
    multi := false
    if p.at + 1 < p.source.len && p.source[p.at] == quote && p.source[p.at + 1] == quote {
        multi = true
        p.at += 2
        if p.at < p.source.len && p.source[p.at] == '\r' {
            p.at += 1
        }
        if p.at < p.source.len && p.source[p.at] == '\n' {
            p.at += 1
            p.line += 1
        }
    }
    out: string
    for p.at < p.source.len {
        c := p.source[p.at]
        p.at += 1
        if c == quote {
            if !multi {
                return ok out
            }
            if p.at + 1 < p.source.len && p.source[p.at] == quote && p.source[p.at + 1] == quote {
                p.at += 2
                for p.at < p.source.len && p.source[p.at] == quote {
                    out.push(quote)
                    p.at += 1
                }
                return ok out
            }
            out.push(c)
            continue
        }
        if c == '\n' {
            if !multi {
                return fail toml_error(*p, "newline in a single-line string")
            }
            p.line += 1
        }
        if c < 32 && c != '\t' && c != '\n' && c != '\r' {
            return fail toml_error(*p, "control character in string")
        }
        if c != '\\' || quote == u8(39) {
            out.push(c)
            continue
        }
        if p.at == p.source.len {
            break
        }
        c = p.source[p.at]
        p.at += 1
        if multi && (c == '\n' || c == '\r' || c == ' ' || c == '\t') {
            if c == '\n' {
                p.line += 1
            }
            for p.at < p.source.len && strings.contains(" \t\r\n", p.source[p.at..p.at + 1]) {
                if p.source[p.at] == '\n' {
                    p.line += 1
                }
                p.at += 1
            }
        } else if c == 'n' {
            out.push("\n")
        }
        else if c == 'r' {
            out.push("\r")
        }
        else if c == 't' {
            out.push("\t")
        }
        else if c == 'b' {
            out.push(u8(8))
        }
        else if c == 'f' {
            out.push(u8(12))
        }
        else if c == '"' || c == '\\' {
            out.push(c)
        }
        else if c == 'u' || c == 'U' {
            count := c == 'u' ? 4 : 8
            code := 0
            if p.at + count > p.source.len {
                return fail toml_error(*p, "incomplete Unicode escape")
            }
            for i in 0..count {
                digit := hex_digit(p.source[p.at + i])
                if digit < 0 {
                    return fail toml_error(*p, "invalid Unicode escape")
                }
                code = code * 16 + digit
            }
            if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) {
                return fail toml_error(*p, "invalid Unicode scalar")
            }
            out.push(rune(code))
            p.at += count
        } else {
            return fail toml_error(*p, "unknown string escape")
        }
    }
    return fail toml_error(*p, "unterminated string")
}

fun bare_key(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
}

fun toml_key(p: *Toml) -> string or string {
    key: string
    for {
        skip(*p)
        if p.at == p.source.len {
            return fail toml_error(*p, "expected key")
        }
        part: string
        if p.source[p.at] == '"' || p.source[p.at] == u8(39) {
            part = toml_string(*p)?
        }
        else {
            at := p.at
            for p.at < p.source.len && bare_key(p.source[p.at]) {
                p.at += 1
            }
            part = (p.source[at..p.at]).clone()
        }
        if part == "" || strings.contains(&part, ".") {
            return fail toml_error(*p, "invalid or unsupported key")
        }
        if key != "" {
            key.push(".")
        }
        key.push(part)
        skip(*p)
        if p.at == p.source.len || p.source[p.at] != '.' {
            return ok key
        }
        p.at += 1
    }
}

fun numeric(text: &string) -> Atom or string {
    plain := strings.replace(text, "_", "")
    if strings.starts(text, "_") || strings.ends(text, "_") || strings.contains(text, "__") {
        return fail "invalid numeric separators"
    }
    for i in 0..text.len {
        if text[i] == '_' && (i == 0 || i + 1 == text.len || hex_digit(text[i - 1]) < 0 || hex_digit(text[i + 1]) < 0) {
            return fail "invalid numeric separators"
        }
    }
    if strings.starts(&plain, "0x") || strings.starts(&plain, "0o") || strings.starts(&plain, "0b") {
        base := plain[1] == 'x' ? 16 : plain[1] == 'o' ? 8 : 2
        n := 0
        if plain.len <= 2 {
            return fail "missing integer digits"
        }
        for i in 2..plain.len {
            digit := hex_digit(plain[i])
            if digit < 0 || digit >= base || n > (9223372036854775807 - digit) / base {
                return fail "invalid or oversized integer"
            }
            n = n * base + digit
        }
        return ok {kind: AtomKind.Integer, integer: n, number: f64(n)}
    }
    digits := (plain).clone()
    if strings.starts(&digits, "+") || strings.starts(&digits, "-") {
        digits = (digits[1..digits.len]).clone()
    }
    if digits.len > 1 && digits[0] == '0' && digits[1] >= '0' && digits[1] <= '9' {
        return fail "leading zero in number"
    }
    if strings.contains(&plain, ".") || strings.contains(&plain, "e") || strings.contains(&plain, "E") || digits == "inf" || digits == "nan" {
        if digits != "inf" && digits != "nan" {
            at := 0
            for at < digits.len && digits[at] >= '0' && digits[at] <= '9' {
                at += 1
            }
            if at == 0 {
                return fail "a float needs an integer part"
            }
            if at < digits.len && digits[at] == '.' {
                at += 1
                first := at
                for at < digits.len && digits[at] >= '0' && digits[at] <= '9' {
                    at += 1
                }
                if first == at {
                    return fail "a float needs digits after the decimal point"
                }
            }
            if at < digits.len && (digits[at] == 'e' || digits[at] == 'E') {
                at += 1
                if at < digits.len && (digits[at] == '-' || digits[at] == '+') {
                    at += 1
                }
                first := at
                for at < digits.len && digits[at] >= '0' && digits[at] <= '9' {
                    at += 1
                }
                if first == at {
                    return fail "missing exponent digits"
                }
            }
            if at != digits.len {
                return fail "invalid float"
            }
        }
        n := strings.parse_float(&plain)?
        return ok {kind: AtomKind.Float, number: n}
    }
    n := strings.parse_int(&plain)?
    return ok {kind: AtomKind.Integer, integer: n, number: f64(n)}
}

fun toml_atom(p: *Toml) -> Atom or string {
    skip(*p)
    if p.at >= p.source.len {
        return fail toml_error(*p, "missing value")
    }
    if p.source[p.at] == '"' || p.source[p.at] == u8(39) {
        text := toml_string(*p)?
        return ok {kind: AtomKind.Text, text: text}
    }
    at := p.at
    for p.at < p.source.len && !strings.contains(" \t\r\n#,]", p.source[p.at..p.at + 1]) {
        p.at += 1
    }
    text := p.source[at..p.at]
    if text == "true" || text == "false" {
        return ok {kind: AtomKind.Boolean, boolean: text == "true"}
    }
    switch result_value in numeric(text) {
    case fail:
        e := result_value

        return fail toml_error(*p, "invalid value «{text}»: {e}")

    case ok:
        value := result_value

        return ok value
    }
}

fun parse_toml(source: &string) -> map[string, Value] or string {
    out: map[string, Value]
    tables, dotted: map[string, bool]
    table: string
    p: Toml = {source: (source).clone()}
    for {
        skip(*p, true)
        if p.at == source.len {
            return ok out
        }
        if source[p.at] == '[' {
            p.at += 1
            table = toml_key(*p)?
            if p.at >= source.len || source[p.at] != ']' {
                return fail toml_error(*p, "expected ]")
            }
            p.at += 1
            if table != "profile" && table != "project" && table != "game" && table != "window" && table != "renderers" && table != "optimize" && table != "assets" && table != "android" && table != "apple" && table != "defines" && table != "assets.atlas" && table != "stores" && table != "server" && table != "commands" && table != "audio" && table != "network" && table != "resources" && table != "effects" {
                return fail toml_error(*p, "unknown manifest table [{table}]")
            }
            if tables.has(table) || dotted.has(table) {
                return fail toml_error(*p, "duplicate table [{table}]")
            }
            tables[table] = true
        } else {
            key := toml_key(*p)?
            if table == "" && strings.contains(&key, ".") {
                parts := strings.split(&key, ".")
                dotted[parts[0]] = true
            }
            if table != "" {
                key = "{table}.{key}"
            }
            if out.has(key) {
                return fail toml_error(*p, "duplicate key {key}")
            }
            if p.at >= source.len || source[p.at] != '=' {
                return fail toml_error(*p, "expected =")
            }
            p.at += 1
            skip(*p)
            value: Value
            if p.at < source.len && source[p.at] == '[' {
                value.atom.kind = AtomKind.Array
                p.at += 1
                for {
                    skip(*p, true)
                    if p.at >= source.len {
                        return fail toml_error(*p, "unterminated array")
                    }
                    if source[p.at] == ']' {
                        p.at += 1
                        break
                    }
                    atom := toml_atom(*p)?
                    value.items.push(atom)
                    skip(*p, true)
                    if p.at < source.len && source[p.at] == ',' {
                        p.at += 1
                        continue
                    }
                    if p.at >= source.len || source[p.at] != ']' {
                        return fail toml_error(*p, "expected comma or ]")
                    }
                }
            } else {
                value.atom = toml_atom(*p)?
            }
            out[key] = value
        }
        skip(*p)
        if p.at < source.len && source[p.at] != '\n' {
            return fail toml_error(*p, "unexpected characters after value")
        }
    }
}
