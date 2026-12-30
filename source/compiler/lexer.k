// Lexer. These discriminants are the token ABI shared with the bootstrap.
enum LexKind {
    Invalid
    EOF
    Ident
    Int
    Float
    String
    Char
    Tag
    LParen
    RParen
    LBrace
    RBrace
    LBracket
    RBracket
    Comma
    Semi
    Colon
    Dot
    DotDot
    DotDotEq
    Question
    Bang
    At
    ArrowFat
    Arrow
    Plus
    Minus
    Star
    Slash
    Percent
    PlusWrap
    MinusWrap
    StarWrap
    Amp
    Pipe
    Caret
    Shl
    Shr
    Tilde
    AndAnd
    OrOr
    Eq
    Ne
    Lt
    Le
    Gt
    Ge
    Assign
    Define
    PlusAssign
    MinusAssign
    StarAssign
    SlashAssign
    PercentAssign
    AmpAssign
    PipeAssign
    CaretAssign
    ShlAssign
    ShrAssign
    PlusWrapAssign
    MinusWrapAssign
    StarWrapAssign
    KwPub
    KwPackage
    KwImport
    KwFun
    KwStruct
    KwEnum
    KwUnion
    KwConst
    KwReturn
    KwIf
    KwElse
    KwFor
    KwIn
    KwSwitch
    KwCase
    KwDefault
    KwBreak
    KwContinue
    KwDefer
    KwErrdefer
    KwTrue
    KwFalse
    KwNone
    KwNil
    KwTry
    KwCatch
    KwUnsafe
    KwExtern
    KwExport
    KwOr
    KwSelect
    KwWhen
    Hash
}

fun lex_words(text: &string) -> list[string] {
    words: list[string]
    index := 0
    for index < text.len {
        for index < text.len && sh_space(text[index]) {
            index += 1
        }
        first := index
        for index < text.len && !sh_space(text[index]) {
            index += 1
        }
        if index > first {
            words.push(text[first..index].clone())
        }
    }
    return words
}

fun keyword(word: &string) -> LexKind {
    switch word {
    case "package":
        return LexKind.KwPackage
    case "import":
        return LexKind.KwImport
    case "fun":
        return LexKind.KwFun
    case "struct":
        return LexKind.KwStruct
    case "enum":
        return LexKind.KwEnum
    case "union":
        return LexKind.KwUnion
    case "const":
        return LexKind.KwConst
    case "return":
        return LexKind.KwReturn
    case "if":
        return LexKind.KwIf
    case "else":
        return LexKind.KwElse
    case "for":
        return LexKind.KwFor
    case "in":
        return LexKind.KwIn
    case "switch":
        return LexKind.KwSwitch
    case "select":
        return LexKind.KwSelect
    case "case":
        return LexKind.KwCase
    case "default":
        return LexKind.KwDefault
    case "break":
        return LexKind.KwBreak
    case "continue":
        return LexKind.KwContinue
    case "defer":
        return LexKind.KwDefer
    case "errdefer":
        return LexKind.KwErrdefer
    case "true":
        return LexKind.KwTrue
    case "false":
        return LexKind.KwFalse
    case "none":
        return LexKind.KwNone
    case "nil":
        return LexKind.KwNil
    case "try":
        return LexKind.KwTry
    case "catch":
        return LexKind.KwCatch
    case "unsafe":
        return LexKind.KwUnsafe
    case "extern":
        return LexKind.KwExtern
    case "export":
        return LexKind.KwExport
    case "or":
        return LexKind.KwOr
    case "when":
        return LexKind.KwWhen
    case "pub":
        return LexKind.KwPub
    }
    return LexKind.Ident
}

// The host only supplies bounded input and stores completed tokens. All
// spans are byte offsets. Diagnostic columns count UTF-8 leading bytes.
@safe extern fun kc_save_literal(bytes: ptr[u8], length: int) -> int

@safe extern fun kc_lex_error(line, column, message: int)

@safe extern fun kc_lex_emit(kind, begin, end, line, column, end_line, end_column, code, text: int, visible, private_file: bool)

struct Location {
    offset, line, column: int
}

struct Scanner {
    bytes: ptr[u8]
    at: Location
    limit: int
    word, literal: string
    probe, keep_literals: bool
    shader_project, shader_file: int
}

enum NameHint {
    Ordinary
    File
    Type
}

struct Lexeme {
    kind: LexKind
    hint: NameHint
    begin, end: Location
    code: int
}

// The source is borrowed for this scan only. A lookahead outside the
// supplied span is the end sentinel, including in a partial token scan.
fun source_byte(s: &Scanner, offset: int) -> u8 {
    if offset < 0 || offset >= s.limit {
        return 0
    }
    unsafe {
        return s.bytes[offset]
    }
}

fun look(s: &Scanner, offset: int = 0) -> u8 = source_byte(s, s.at.offset + offset)

fun step(s: *Scanner) {
    c := look(s)
    if c == '\n' {
        s.at.line += 1
        s.at.column = 1
    } else if (c & 0xc0) != 0x80 {
        s.at.column += 1
    }
    s.at.offset += 1
}

fun skip_ascii(s: *Scanner, size: int) {
    s.at.offset += size
    s.at.column += size
}

fun spelling(s: &Scanner, begin, end: int) -> string {
    text: string
    text.reserve(end - begin)
    for i in begin..end {
        text.push(source_byte(s, i))
    }
    return text
}

fun problem(scanner: &Scanner, pos: Location, message: &string) {
    if scanner.shader_project != 0 {
        if sh_read(scanner.shader_project, 0, 5) == 0 {
            sh_issue(scanner.shader_project, scanner.shader_file, pos.line, message)
        }
    } else if !scanner.probe {
        kc_lex_error(pos.line, pos.column, tc_native_text(message))
    }
}

fun blanks(s: *Scanner) -> bool {
    newline := false
    for s.at.offset < s.limit {
        c := look(s)
        if c == '\n' {
            newline = true
            step(*s)
        } else if c == ' ' || c == '\t' || c == '\r' {
            skip_ascii(*s, 1)
        } else if c == '/' && look(s, 1) == '/' {
            for s.at.offset < s.limit && look(s) != '\n' {
                step(*s)
            }
        } else if c == '/' && look(s, 1) == '*' {
            opening := s.at
            skip_ascii(*s, 2)
            for s.at.offset < s.limit && !(look(s) == '*' && look(s, 1) == '/') {
                if look(s) == '\n' {
                    newline = true
                }
                step(*s)
            }
            if s.at.offset < s.limit {
                skip_ascii(*s, 2)
            } else {
                problem(s, opening, (kc_english() ? "unterminated /* ... */ comment" : "комментарий /* ... */ не закрыт"))
            }
        } else {
            break
        }
    }
    return newline
}

fun letter(c: u8) -> bool = c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c >= 0x80

fun digit(c: u8) -> bool = c >= '0' && c <= '9'

fun hex_digit(c: u8) -> int {
    if digit(c) {
        return int(c) - int('0')
    }
    if c >= 'a' && c <= 'f' {
        return int(c) - int('a') + 10
    }
    if c >= 'A' && c <= 'F' {
        return int(c) - int('A') + 10
    }
    return -1
}

fun digits(s: *Scanner, hex: bool) {
    for s.at.offset < s.limit {
        c := look(s)
        if c != '_' && !(hex ? hex_digit(c) >= 0 : digit(c)) {
            break
        }
        skip_ascii(*s, 1)
    }
}

fun number_token(s: *Scanner) -> LexKind {
    start := s.at
    kind := LexKind.Int
    hex := look(s) == '0' && (look(s, 1) == 'x' || look(s, 1) == 'X')
    if hex {
        skip_ascii(*s, 2)
        digits(*s, true)
    } else {
        digits(*s, false)
        // A range starts with two dots, a fraction with a dot and a digit.
        if look(s) == '.' && digit(look(s, 1)) {
            kind = LexKind.Float
            skip_ascii(*s, 1)
            digits(*s, false)
        }
        if look(s) == 'e' || look(s) == 'E' {
            kind = LexKind.Float
            skip_ascii(*s, 1)
            if look(s) == '+' || look(s) == '-' {
                skip_ascii(*s, 1)
            }
            first := s.at.offset
            digits(*s, false)
            if first == s.at.offset {
                problem(s, start, (kc_english() ? "expected an exponent after e, as in 1e3 or 1e-3" : "после e в числе нужна степень: 1e3 или 1e-3"))
            }
        }
    }
    for i in start.offset..s.at.offset {
        if source_byte(s, i) == '_' {
            left := source_byte(s, i - 1)
            right := source_byte(s, i + 1)
            before := hex ? hex_digit(left) >= 0 : digit(left)
            after := i + 1 < s.at.offset && (hex ? hex_digit(right) >= 0 : digit(right))
            if (!before && !(hex && i == start.offset + 2)) || !after {
                text := spelling(s, start.offset, s.at.offset)
                problem(s, start, (kc_english() ? "place _ between digits or directly after 0x in {text}" : "_ в числе — между цифрами (или сразу после 0x): {text}"))
            }
        }
    }
    return kind
}

fun escape_code(ch: u8) -> int {
    switch ch {
    case 'n':
        return 10
    case 't':
        return 9
    case 'r':
        return 13
    case '0':
        return 0
    case '\\', '\'', '"':
        return int(ch)
    }
    return -1
}

fun read_rune(s: *Scanner) -> int {
    c := int(look(s))
    size := (c >> 5) == 6 ? 2 : (c >> 4) == 14 ? 3 : (c >> 3) == 30 ? 4 : 1
    if size == 1 || s.at.offset + size > s.limit {
        step(*s)
        return c < 128 ? c : 0xfffd
    }
    result := c & (0x7f >> size)
    for i in 1..size {
        d := int(look(s, i))
        if (d & 0xc0) != 0x80 {
            step(*s)
            return 0xfffd
        }
        result = (result << 6) | (d & 0x3f)
    }
    for i in 0..size {
        step(*s)
    }
    return result
}

fun char_token(s: *Scanner) -> int {
    start := s.at
    skip_ascii(*s, 1)
    code := -1
    if look(s) == '\\' {
        skip_ascii(*s, 1)
        code = escape_code(look(s))
        if s.at.offset < s.limit {
            step(*s)
        }
    } else if s.at.offset < s.limit && look(s) != '\'' && look(s) != '\n' {
        code = read_rune(*s)
    }
    if code >= 0 && look(s) == '\'' {
        skip_ascii(*s, 1)
        return code
    }
    problem(s, start, (kc_english() ? "a character literal holds one character, such as 'a', 'π' or '\\n'. Use double quotes for strings: \"...\"" : "символ — одна буква в кавычках: 'a', 'п', '\\n' (строка — в двойных: \"...\")"))
    for s.at.offset < s.limit && look(s) != '\'' && look(s) != '\n' {
        step(*s)
    }
    if look(s) == '\'' {
        skip_ascii(*s, 1)
    }
    return 0
}

// Prefer the longest matching operator. Only ASCII punctuation reaches here.
fun operator_token(s: *Scanner, c: u8) -> LexKind {
    switch c {
    case '!':
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.Ne
        }
        skip_ascii(*s, 1)
        return LexKind.Bang
    case '%':
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.PercentAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Percent
    case '&':
        if look(s, 1) == '&' {
            skip_ascii(*s, 2)
            return LexKind.AndAnd
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.AmpAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Amp
    case '(':
        skip_ascii(*s, 1)
        return LexKind.LParen
    case ')':
        skip_ascii(*s, 1)
        return LexKind.RParen
    case '*':
        if look(s, 1) == '%' && look(s, 2) == '=' {
            skip_ascii(*s, 3)
            return LexKind.StarWrapAssign
        }
        if look(s, 1) == '%' {
            skip_ascii(*s, 2)
            return LexKind.StarWrap
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.StarAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Star
    case '+':
        if look(s, 1) == '%' && look(s, 2) == '=' {
            skip_ascii(*s, 3)
            return LexKind.PlusWrapAssign
        }
        if look(s, 1) == '%' {
            skip_ascii(*s, 2)
            return LexKind.PlusWrap
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.PlusAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Plus
    case ',':
        skip_ascii(*s, 1)
        return LexKind.Comma
    case '-':
        if look(s, 1) == '%' && look(s, 2) == '=' {
            skip_ascii(*s, 3)
            return LexKind.MinusWrapAssign
        }
        if look(s, 1) == '%' {
            skip_ascii(*s, 2)
            return LexKind.MinusWrap
        }
        if look(s, 1) == '>' {
            skip_ascii(*s, 2)
            return LexKind.Arrow
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.MinusAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Minus
    case '.':
        if look(s, 1) == '.' && look(s, 2) == '=' {
            skip_ascii(*s, 3)
            return LexKind.DotDotEq
        }
        if look(s, 1) == '.' {
            skip_ascii(*s, 2)
            return LexKind.DotDot
        }
        skip_ascii(*s, 1)
        return LexKind.Dot
    case '/':
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.SlashAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Slash
    case ':':
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.Define
        }
        skip_ascii(*s, 1)
        return LexKind.Colon
    case ';':
        skip_ascii(*s, 1)
        return LexKind.Semi
    case '<':
        if look(s, 1) == '<' && look(s, 2) == '=' {
            skip_ascii(*s, 3)
            return LexKind.ShlAssign
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.Le
        }
        if look(s, 1) == '<' {
            skip_ascii(*s, 2)
            return LexKind.Shl
        }
        skip_ascii(*s, 1)
        return LexKind.Lt
    case '=':
        if look(s, 1) == '>' {
            skip_ascii(*s, 2)
            return LexKind.ArrowFat
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.Eq
        }
        skip_ascii(*s, 1)
        return LexKind.Assign
    case '>':
        if look(s, 1) == '>' && look(s, 2) == '=' {
            skip_ascii(*s, 3)
            return LexKind.ShrAssign
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.Ge
        }
        if look(s, 1) == '>' {
            skip_ascii(*s, 2)
            return LexKind.Shr
        }
        skip_ascii(*s, 1)
        return LexKind.Gt
    case '?':
        skip_ascii(*s, 1)
        return LexKind.Question
    case '@':
        skip_ascii(*s, 1)
        return LexKind.At
    case '#':
        skip_ascii(*s, 1)
        return LexKind.Hash
    case '[':
        skip_ascii(*s, 1)
        return LexKind.LBracket
    case ']':
        skip_ascii(*s, 1)
        return LexKind.RBracket
    case '^':
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.CaretAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Caret
    case '{':
        skip_ascii(*s, 1)
        return LexKind.LBrace
    case '|':
        if look(s, 1) == '|' {
            skip_ascii(*s, 2)
            return LexKind.OrOr
        }
        if look(s, 1) == '=' {
            skip_ascii(*s, 2)
            return LexKind.PipeAssign
        }
        skip_ascii(*s, 1)
        return LexKind.Pipe
    case '}':
        skip_ascii(*s, 1)
        return LexKind.RBrace
    case '~':
        skip_ascii(*s, 1)
        return LexKind.Tilde
    }
    step(*s)
    return LexKind.Invalid
}

// The token spelling is shared with the NUL-terminated bootstrap table.
// Encode both NUL and its marker. A brace given as data is doubled.
fun take_literal(s: *Scanner) -> int {
    if s.probe && !s.keep_literals {
        s.literal.clear()
        return 0
    }
    unsafe {
        id := kc_save_literal(ptr[u8](s.literal), s.literal.len)
        s.literal.clear()
        return id
    }
}

fun literal_byte(s: *Scanner, c: u8, data: bool = false) {
    if c == 0 || c == 0xc0 {
        s.literal.push(u8(0xc0))
        s.literal.push(u8(c == 0 ? 0x80 : 0xc0))
    } else {
        s.literal.push(c)
        if data && (c == '{' || c == '}') {
            s.literal.push(c)
        }
    }
}

fun raw_string(s: *Scanner) -> int {
    opening := s.at
    skip_ascii(*s, 2)
    for s.at.offset < s.limit && look(s) != '"' && look(s) != '\n' {
        literal_byte(*s, look(s), true)
        step(*s)
    }
    if look(s) == '"' {
        skip_ascii(*s, 1)
    } else {
        problem(s, opening, (kc_english() ? "raw string r\"…\" must end on the same line" : "строка r\"…\" не закрыта на своей строке"))
    }
    return take_literal(*s)
}

fun nested_string(s: &Scanner, last: u8) -> bool {
    switch last {
    case '(', '[', ',', '=', '!', '<', '>', '+', ':', '?':
        _ = last
    default:
        if s.word != "or" {
            return false
        }
    }
    i := s.at.offset + 1
    for i < s.limit && source_byte(s, i) != '"' && source_byte(s, i) != '\n' {
        if source_byte(s, i) == '\\' {
            i += 1
        }
        i += 1
    }
    if i >= s.limit || source_byte(s, i) != '"' {
        return false
    }
    brace := false
    for j in i + 1..s.limit {
        c := source_byte(s, j)
        if c == '\n' {
            break
        }
        if c == '}' {
            brace = true
        }
        if c == '"' && brace {
            return true
        }
    }
    return false
}

fun string_escape(s: *Scanner) {
    skip_ascii(*s, 1)
    ch := look(s)
    code := escape_code(ch)
    if code >= 0 && ch != '\'' {
        literal_byte(*s, u8(code))
    } else if ch == 'x' {
        hi := hex_digit(look(s, 1))
        lo := hex_digit(look(s, 2))
        if hi < 0 || lo < 0 {
            problem(s, s.at, (kc_english() ? "\\x needs two hexadecimal digits, from \\x00 to \\xff" : "\\x — две шестнадцатеричные цифры: \\x00 … \\xff"))
        } else {
            literal_byte(*s, u8(hi * 16 + lo), true)
            skip_ascii(*s, 2)
        }
    } else {
        message: string = (kc_english() ? "unknown string escape \\" : "в строке нет \\")
        message.push(ch)
        message.push((kc_english() ? ". Valid escapes: \\n \\t \\r \\0 \\xFF \\\\ \\\"" : ": есть \\n \\t \\r \\0 \\xFF \\\\ \\\""))
        problem(s, s.at, &message)
        s.literal.push(ch)
    }
    step(*s)
}

fun string_token(s: *Scanner) -> int {
    start := s.at
    skip_ascii(*s, 1)
    depth := 0
    last: u8
    word_at := -1
    s.word.clear()
    for s.at.offset < s.limit && look(s) != '\n' {
        ch := look(s)
        if ch == '"' {
            if depth == 0 || !nested_string(s, last) {
                break
            }
            // Keep nested spelling intact for the interpolation parser.
            s.literal.push(ch)
            skip_ascii(*s, 1)
            for s.at.offset < s.limit && look(s) != '"' {
                if look(s) == '\\' && s.at.offset + 1 < s.limit {
                    s.literal.push(look(s))
                    skip_ascii(*s, 1)
                }
                s.literal.push(look(s))
                step(*s)
            }
            s.literal.push(ch)
            skip_ascii(*s, 1)
            last = ch
            s.word.clear()
            continue
        }
        if (ch == '{' || ch == '}') && depth == 0 && look(s, 1) == ch {
            literal_byte(*s, ch, true)
            skip_ascii(*s, 2)
            continue
        }
        if ch == '{' {
            depth += 1
        } else if ch == '}' && depth > 0 {
            depth -= 1
        }
        if depth > 0 && ch != ' ' && ch != '{' {
            last = ch
            if letter(ch) || digit(ch) {
                if word_at != s.at.offset - 1 {
                    s.word.clear()
                }
                s.word.push(ch)
                word_at = s.at.offset
            } else {
                s.word.clear()
            }
        }
        if ch == '\\' && s.at.offset + 1 < s.limit {
            string_escape(*s)
        } else {
            literal_byte(*s, ch)
            step(*s)
        }
    }
    if look(s) != '"' {
        problem(s, start, (kc_english() ? "unterminated string: \"…\"" : "строка не закрыта: \"…\""))
    } else {
        skip_ascii(*s, 1)
    }
    return take_literal(*s)
}

fun read_token(s: *Scanner) -> Lexeme {
    t := Lexeme{begin: s.at}
    c := look(s)
    if s.at.offset >= s.limit {
        t.kind = LexKind.EOF
    } else if c == 'r' && look(s, 1) == '"' {
        t.kind = LexKind.String
        t.code = raw_string(*s)
    } else if letter(c) {
        s.word.clear()
        for s.at.offset < s.limit {
            ch := look(s)
            if !letter(ch) && !digit(ch) {
                break
            }
            s.word.push(ch)
            step(*s)
        }
        t.kind = keyword(s.word)
        if t.kind == LexKind.Ident {
            if s.word == "type" || s.word == "distinct" {
                t.hint = NameHint.Type
            } else if s.word == "file" {
                t.hint = NameHint.File
            } else if s.word == "proc" {
                problem(s, t.begin, (kc_english() ? "proc was renamed to fun. Use fun name(...) {{ }} or run kontur fmt" : "proc теперь пишется fun: fun имя(...) {{ }} (kontur fmt заменит сам)"))
                t.kind = LexKind.KwFun
            }
        }
    } else if digit(c) {
        t.kind = number_token(*s)
    } else if c == '\'' {
        t.kind = LexKind.Char
        t.code = char_token(*s)
    } else if c == '"' {
        t.kind = LexKind.String
        t.code = string_token(*s)
    } else if c == '`' {
        t.kind = LexKind.Tag
        skip_ascii(*s, 1)
        for s.at.offset < s.limit && look(s) != '`' && look(s) != '\n' {
            step(*s)
        }
        if look(s) == '`' {
            skip_ascii(*s, 1)
            t.code = 1
        } else {
            problem(s, t.begin, (kc_english() ? "a tag must close on the same line, as in `json:\"name\"`" : "тег не закрыт: `json:\"name\"` — на одной строке"))
        }
    } else {
        t.kind = operator_token(*s, c)
    }
    t.end = s.at
    return t
}

fun ends_statement(kind: LexKind) -> bool {
    part switch kind {
    case LexKind.Ident, LexKind.Int, LexKind.Float, LexKind.String, LexKind.Char, LexKind.Tag,
        LexKind.RParen, LexKind.RBracket, LexKind.RBrace, LexKind.Question, LexKind.Bang,
        LexKind.KwReturn, LexKind.KwBreak, LexKind.KwContinue, LexKind.KwTrue,
        LexKind.KwFalse, LexKind.KwNone, LexKind.KwNil:
        return true
    }
    return false
}

fun declaration_word(t: Lexeme) -> bool {
    part switch t.kind {
    case LexKind.KwFun, LexKind.KwStruct, LexKind.KwEnum, LexKind.KwUnion, LexKind.KwConst:
        return true
    }
    return t.hint == NameHint.Type
}

fun abi_prefix(kind: LexKind) -> bool = kind == LexKind.KwExtern || kind == LexKind.KwExport

fun variable_prefix(kind: LexKind) -> bool = kind == LexKind.Colon || kind == LexKind.Define

fun file_prefix(tokens: &list[Lexeme], i: int) -> bool {
    if tokens[i].hint != NameHint.File || i + 1 >= tokens.len {
        return false
    }
    next := tokens[i + 1]
    return declaration_word(next) || abi_prefix(next.kind) || next.kind == LexKind.KwPub ||
    (next.kind == LexKind.Ident && i + 2 < tokens.len && variable_prefix(tokens[i + 2].kind))
}

fun emit_token(t: Lexeme, visible: bool = false, private_file: bool = false) {
    first := t.begin.offset
    last := t.end.offset
    text, code := 0, 0
    if t.kind == LexKind.String {
        text = t.code
    } else if t.kind == LexKind.Tag {
        first += 1
        last -= t.code
    } else if t.kind == LexKind.KwFun {
        text = tc_native_text("fun")
    } else if t.kind == LexKind.Char || t.kind == LexKind.Semi {
        code = t.code
    }
    kc_lex_emit(int(t.kind), first, last, t.begin.line, t.begin.column, t.end.line, t.end.column, code, text, visible, private_file)
}

fun token_text(s: &Scanner, t: Lexeme) -> string {
    if t.kind == LexKind.KwFun {
        return "fun"
    }
    return spelling(s, t.begin.offset, t.end.offset)
}

// Move the name in front of the declaration while keeping its source span.
// Contextual 'file' remains available as an ordinary field or variable.
fun declarations(s: &Scanner, tokens: &list[Lexeme], allow_select: bool) {
    i := 0
    for i < tokens.len {
        visible := false
        private_file := false
        for i + 1 < tokens.len {
            is_file := file_prefix(tokens, i)
            if !is_file && tokens[i].kind != LexKind.KwPub {
                break
            }
            if !is_file && !private_file && i > 0 && tokens[i - 1].kind == LexKind.Ident &&
            !(i > 1 && tokens[i - 2].kind == LexKind.At) {
                problem(s, tokens[i].begin, (kc_english() ? "place pub before a declaration, as in pub fun name(...), pub struct Name {{...}} or pub x: int" : "pub — перед объявлением: pub fun name(...), pub struct Name {{...}}, pub x: int"))
            }
            if private_file || visible {
                problem(s, tokens[i].begin, (kc_english() ? "use only one visibility modifier, file or pub. Omit it for package visibility" : "у объявления одна видимость: file, pub или пакетная без модификатора"))
            }
            if is_file {
                private_file = true
            } else {
                visible = true
            }
            i += 1
        }
        t := tokens[i]
        if t.kind == LexKind.KwConst && i + 2 < tokens.len && tokens[i + 1].kind == LexKind.KwFun && tokens[i + 2].kind == LexKind.Ident {
            emit_token(tokens[i + 2], visible, private_file)
            emit_token(t)
            emit_token(tokens[i + 1])
            i += 3
            continue
        }
        abi := abi_prefix(t.kind)
        k := i + (abi ? 1 : 0)
        if k + 1 < tokens.len && declaration_word(tokens[k]) && (!abi || tokens[k].kind == LexKind.KwFun) {
            name := tokens[k + 1]
            reserved := int(name.kind) >= int(LexKind.KwPub)
            if name.kind == LexKind.Ident || reserved {
                if reserved {
                    if !(allow_select && name.kind == LexKind.KwSelect && tokens[k].kind == LexKind.KwFun) {
                        text := token_text(s, name)
                        problem(s, name.begin, (kc_english() ? "{text} is a keyword. Choose another name" : "{text} — ключевое слово, выберите другое имя"))
                    }
                    name.kind = LexKind.Ident
                }
                emit_token(name, visible, private_file)
                if abi {
                    emit_token(t)
                }
                emit_token(tokens[k])
                i = k + 2
                continue
            }
        }
        if visible || private_file {
            end := i
            for end + 2 < tokens.len && tokens[end].kind == LexKind.Ident &&
            tokens[end + 1].kind == LexKind.Comma && tokens[end + 2].kind == LexKind.Ident {
                end += 2
            }
            if t.kind == LexKind.Ident && end + 1 < tokens.len && variable_prefix(tokens[end + 1].kind) {
                for j in i..end {
                    emit_token(tokens[j])
                }
                emit_token(tokens[end], visible, private_file)
                i = end + 1
                continue
            }
            problem(s, t.begin, (kc_english() ? "expected fun, struct, enum, union, const, a variable or a field after the visibility modifier" : "после модификатора видимости — fun, struct, enum, union, const или имя переменной/поля"))
        }
        if t.kind == LexKind.Ident && i + 1 < tokens.len && !(i > 0 && tokens[i - 1].kind == LexKind.At) &&
        (declaration_word(tokens[i + 1]) || abi_prefix(tokens[i + 1].kind)) {
            head := token_text(s, tokens[i + 1])
            name := token_text(s, t)
            problem(s, t.begin, (kc_english() ? "a declaration starts with a keyword: {head} {name} ..." : "объявление начинается с ключевого слова: {head} {name} ..."))
        }
        emit_token(t)
        i += 1
    }
}

fun lex_all(s: *Scanner) -> list[Lexeme] {
    tokens: list[Lexeme]
    previous := LexKind.Invalid
    for {
        newline := blanks(*s)
        t := read_token(*s)
        if newline && ends_statement(previous) && t.kind != LexKind.AndAnd && t.kind != LexKind.OrOr && t.kind != LexKind.Dot {
            tokens.push(Lexeme{kind: LexKind.Semi, begin: t.begin, code: 1})
            previous = LexKind.Semi
        }
        if t.kind == LexKind.Invalid {
            if s.probe {
                tokens.push(t)
                continue
            }
            text := token_text(s, t)
            problem(s, t.begin, "unexpected character \"{text}\"")
            continue
        }
        if t.kind == LexKind.EOF {
            if ends_statement(previous) {
                tokens.push(Lexeme{kind: LexKind.Semi, begin: t.begin})
            }
            tokens.push(t)
            return tokens
        }
        tokens.push(t)
        previous = t.kind
    }
}

export fun kc_lex_eof() -> int = int(LexKind.EOF)

export fun kc_lex_limit() -> int = int(LexKind.Hash)

export fun kc_scan(bytes: ptr[u8], limit, line, column, source: int) {
    path := tr_text(source)
    allow_select := path == "std:math.k" || path == "std:db.k"
    s := Scanner{bytes: bytes, at: Location{line: line, column: column}, limit: limit}
    tokens := lex_all(*s)
    if !kg_host(&s, &tokens, &path) {
        declarations(&s, &tokens, allow_select)
    }
}
