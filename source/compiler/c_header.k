// Token spans point into the preprocessor output for one pass. Declarations
// retain only type indices and the names needed after the buffer is replaced.
enum CbTokenKind {
    End,
    Word,
    Number,
    Text,
    Character,
    Punctuation
}

struct CbToken {
    first, last: u32
    kind: CbTokenKind
    own: bool
}

enum CbKind {
    Base,
    Pointer,
    Array,
    Function,
    Record,
    Enumeration,
    Hole
}

struct CbType {
    kind: CbKind
    base, native: string
    to, record, length: int
    constant, variadic, large: bool
    parameters: list[int]
    names: list[string]
}

struct CbField {
    name: string
    node: int
    bits: bool
}

struct CbRecord {
    tag, alias: string
    variant, defined, own: bool
    fields: list[CbField]
}

struct CbItem {
    name: string
    node: int
    own: bool
}

struct CbEnumerator {
    name: string
    value: int
    large, own: bool
}

struct CbParser {
    source: string
    tokens: list[CbToken]
    at, depth: int
    long64, excessive: bool
    // Primitive spellings have no declarator-specific links. Sharing them
    // keeps one copy per header and preserves plain char / long in callbacks.
    integer_ids: int[64]
    base_ids: map[string, int]
    const_ids: map[int, int]
    types: list[CbType]
    typedefs: map[string, int]
    records: list[CbRecord]
    tags: map[string, int]
    functions, variables, callbacks: list[CbItem]
    function_ids, variable_ids: map[string, int]
    members: list[CbEnumerator]
    member_ids: map[string, int]
    defines: list[string]
}

cb_symbols: map[string, bool]

struct CbPaths {
    want, file, directory: string
    bits: map[string, bool]
    tracking: bool
}

// Clang emits the bytes of non-ASCII names as fixed-width octal escapes.
// Unquote the compiler's spelling before matching a local header or watching
// its dependencies. A doubled backslash represents one literal path byte.
fun pp_octal(c: u8) -> bool = c >= '0' && c <= '7'

fun cb_path(text: &string, escaped: bool) -> string {
    i := 0
    for i < text.len && text[i] != '\\' {
        i += 1
    }
    if i == text.len {
        return text.clone()
    }
    windows := kc_sp_host_windows()
    result := text[..i].clone()
    for i < text.len {
        ch := text[i]
        i += 1
        if escaped && ch == '\\' && i < text.len {
            if text[i] == '\\' || text[i] == '"' {
                ch = text[i]
                i += 1
            } else if i + 2 < text.len && text[i] >= '0' && text[i] <= '3' && pp_octal(text[i + 1]) && pp_octal(text[i + 2]) {
                value := (int(text[i]) - 48) * 64 + (int(text[i + 1]) - 48) * 8 + int(text[i + 2]) - 48
                if value == 0 {
                    return ""
                }
                ch = u8(value)
                i += 3
            }
        }
        result.push(windows && ch == '\\' ? u8('/') : ch)
    }
    return result
}

struct PpMarker {
    file: string
    end: int
}

// Accept both a compiler line marker (# 12 "file" 1) and GLSL #line.
fun pp_marker(line: &string, start: int) -> PpMarker {
    i := start
    if sh_starts(line[i..], "line") {
        i += 4
        if i >= line.len || !sh_space(line[i]) {
            return PpMarker{}
        }
        for i < line.len && sh_space(line[i]) {
            i += 1
        }
    }
    number := i
    for i < line.len && digit(line[i]) {
        i += 1
    }
    if i == number {
        return PpMarker{}
    }
    for i < line.len && sh_space(line[i]) {
        i += 1
    }
    if i >= line.len || line[i] != '"' {
        return PpMarker{}
    }
    i += 1
    first := i
    for i < line.len && line[i] != '"' {
        if line[i] == '\\' && i + 1 < line.len {
            i += 1
        }
        i += 1
    }
    if i == line.len {
        return PpMarker{}
    }
    return PpMarker{file: cb_path(line[first..i], true), end: i + 1}
}

@safe extern fun kc_path_tracking() -> bool

fun pp_watch(file: &string) {
    if file.len > 0 && file[0] != '<' {
        name := tc_native_text(file)
        if kc_path_kind(name) == 1 {
            kc_path_watch(name)
        }
    }
}

// A failed preprocessing pass can still name dependencies needed to recover
// when the next edit fixes an included file. This also handles shader output.
fun pp_dependencies(body: int) {
    if body == 0 || !kc_path_tracking() {
        return
    }
    text := tr_text(body)
    i := 0
    for i < text.len {
        for i < text.len && sh_space(text[i]) {
            i += 1
        }
        first := i
        for i < text.len && text[i] != '\n' {
            i += 1
        }
        if first < i && text[first] == '#' {
            first += 1
            for first < i && sh_space(text[first]) {
                first += 1
            }
            if first < i {
                item := pp_marker(&text[first..i], 0)
                pp_watch(item.file)
            }
        }
    }
}

fun cb_slash(text: &string) -> int {
    for i in 0..text.len {
        if text[i] == '/' {
            return i
        }
    }
    return -1
}

fun cb_own_file(paths: *CbPaths, file: &string) -> bool {
    want := &paths.want
    slash := cb_slash(want)
    matches := file == want || (file.len > want.len && file[file.len - want.len - 1] == '/' && path_suffix(file, want))
    if paths.directory.len == 0 && paths.file.len == 0 {
        if !matches {
            return false
        }
        if slash >= 0 {
            // A public umbrella header such as SDL3/SDL.h exports its directory.
            paths.directory = file[..file.len - want.len + slash + 1].clone()
        } else if want == "windows.h" {
            paths.directory = file[..file.len - want.len].clone()
        } else {
            paths.file = file.clone()
        }
    }
    if paths.file.len > 0 {
        return file == paths.file || (slash < 0 && matches)
    }
    return paths.directory.len > 0 && sh_starts(file, paths.directory)
}

fun cb_ident_start(ch: u8) -> bool = ch == '$' || (ch < 128 && letter(ch))

fun cb_ident(ch: u8) -> bool = cb_ident_start(ch) || digit(ch)

fun cb_directive(p: *CbParser, paths: *CbPaths, line: &string, own: bool) -> bool {
    i := 1
    for i < line.len && sh_space(line[i]) {
        i += 1
    }
    if i == line.len {
        return own
    }
    marker := digit(line[i])
    if marker || sh_starts(line[i..], "line") {
        item := pp_marker(line, i)
        if item.end == 0 {
            return own
        }
        i = item.end - 1
        file := item.file.take()
        if paths.tracking {
            pp_watch(&file)
        }
        // glibc exports declarations from private bits/ files included by
        // the requested header. Other nested headers stay private.
        if marker && own && sh_starts(line[i + 1..], " 1") && (i + 3 == line.len || line[i + 3] == ' ') && kb_contains(&file, "/bits/") {
            paths.bits[file] = true
        }
        return cb_own_file(*paths, &file) || (marker && paths.bits.has(&file))
    }
    if sh_starts(line[i..], "define ") {
        i += 7
        for i < line.len && sh_space(line[i]) {
            i += 1
        }
        first := i
        for i < line.len && cb_ident(line[i]) {
            i += 1
        }
        if i > first {
            name := &line[first..i]
            cb_symbols[name.clone()] = true
            if own && i < line.len && line[i] != '(' && !sh_starts(name, "__") {
                for i < line.len && sh_space(line[i]) {
                    i += 1
                }
                if i < line.len {
                    p.defines.push(name.clone())
                }
            }
        }
    }
    return own
}

fun cb_punctuation(s: &string) -> int {
    if s.len >= 3 {
        switch s[..3] {
        case "...", "<<=", ">>=":
            return 3
        }
    }
    if s.len >= 2 {
        switch s[..2] {
        case "<<", ">>", "->", "&&", "||", "==", "!=", "<=", ">=", "++", "--":
            return 2
        case "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "##":
            return 2
        }
    }
    return 1
}

// During the probe pass only the appended definitions are needed. If a
// preprocessor changes line formatting, fall back to reading all tokens.
fun cb_probe_start(input: &string) -> int {
    for i in 0..input.len {
        if input[i] == '_' && (i == 0 || input[i - 1] == '\n') && sh_starts(input[i..], "__k_probe_0 ") {
            return i
        }
    }
    return 0
}

fun cb_lex(p: *CbParser, paths: *CbPaths, input: string, probing: bool = false) {
    p.tokens.clear()
    p.at = 0
    own := false
    beginning := true
    i := probing ? cb_probe_start(&input) : 0
    for i < input.len {
        ch := input[i]
        if sh_space(ch) {
            if ch == '\n' {
                beginning = true
            }
            i += 1
            continue
        }
        first := i
        if beginning && ch == '#' {
            for i < input.len && input[i] != '\n' {
                i += 1
            }
            own = cb_directive(*p, *paths, &input[first..i], own)
            continue
        }
        beginning = false
        quoted := false
        kind := CbTokenKind.Punctuation
        if cb_ident_start(ch) {
            for i < input.len && cb_ident(input[i]) {
                i += 1
            }
            quoted = i < input.len && i - first <= 2 && (input[i] == '"' || input[i] == '\'')
            kind = CbTokenKind.Word
        } else if digit(ch) || (ch == '.' && i + 1 < input.len && digit(input[i + 1])) {
            i += 1
            for i < input.len {
                byte := input[i]
                if !cb_ident(byte) && byte != '.' {
                    prev := input[i - 1]
                    if (byte != '+' && byte != '-') || (prev != 'e' && prev != 'E' && prev != 'p' && prev != 'P') {
                        break
                    }
                }
                i += 1
            }
            kind = CbTokenKind.Number
        } else if ch == '"' || ch == '\'' {
            quoted = true
        } else {
            i += cb_punctuation(&input[i..])
        }
        if quoted {
            quote := input[i]
            i += 1
            for i < input.len && input[i] != quote && input[i] != '\n' {
                if input[i] == '\\' && i + 1 < input.len {
                    i += 1
                }
                i += 1
            }
            if i < input.len && input[i] == quote {
                i += 1
            }
            kind = quote == '"' ? CbTokenKind.Text : CbTokenKind.Character
        }
        p.tokens.push(CbToken{first: u32(first), last: u32(i), own: own, kind: kind})
    }
    p.source = input
}

fun cb_text(p: &CbParser, i: int) -> &string {
    if i < 0 || i >= p.tokens.len {
        return p.source[..0]
    }
    token := p.tokens[i]
    return p.source[int(token.first)..int(token.last)]
}

fun cb_word(p: &CbParser, offset: int = 0) -> &string = cb_text(p, p.at + offset)

fun cb_kind(p: &CbParser, offset: int = 0) -> CbTokenKind {
    i := p.at + offset
    return i < p.tokens.len ? p.tokens[i].kind : CbTokenKind.End
}

fun cb_own(p: &CbParser) -> bool = p.at < p.tokens.len && p.tokens[p.at].own

fun cb_accept(p: *CbParser, spelling: &string) -> bool {
    if cb_word(p) != spelling {
        return false
    }
    p.at += 1
    return true
}
