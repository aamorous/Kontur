// Canonical Kontur formatter. Token spellings are spans in one owned input;
// layout passes move token indices, so no spelling is copied between passes.
struct KfToken {
    kind, first, last, gap: int
    keyword, proc_word, control_semi, block, wrap_call, one_space: bool
}

struct KfLine {
    tokens: list[int]
    blank: int
}

struct KfDocument {
    source: string
    tokens: list[KfToken]
}

fun kf_byte(source: &string, at: int) -> int {
    return at >= 0 && at < source.len ? int(source[at]) : 0
}

fun kf_letter(ch: int) -> bool {
    return ch == '_' || (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch >= 128
}

fun kf_digit(ch: int) -> bool = ch >= '0' && ch <= '9'

fun kf_prefix(source: &string, at: int, text: &string) -> bool {
    if at < 0 || at + text.len > source.len {
        return false
    }
    for offset in 0..text.len {
        if source[at + offset] != text[offset] {
            return false
        }
    }
    return true
}

fun kf_equal(d: &KfDocument, id: int, word: &string) -> bool {
    if id <= 0 || id >= d.tokens.len {
        return false
    }
    token := d.tokens[id]
    return token.proc_word ? word == "fun" : d.source[token.first..token.last] == word
}

fun kf_kind(d: &KfDocument, id: int) -> int {
    return id > 0 && id < d.tokens.len ? d.tokens[id].kind : 0
}

fun kf_is(d: &KfDocument, id: int, word: &string) -> bool {
    return kf_kind(d, id) == 'p' && kf_equal(d, id, word)
}

fun kf_word(d: &KfDocument, id: int, word: &string) -> bool {
    return kf_kind(d, id) == 'i' && kf_equal(d, id, word)
}

fun kf_at(tokens: &list[int], index: int) -> int {
    return index >= 0 && index < tokens.len ? tokens[index] : 0
}

fun kf_last(tokens: &list[int]) -> int = kf_at(tokens, tokens.len - 1)

fun kf_keyword(word: &string) -> bool = parser_keyword(keyword(word)) || word == "task" || word == "parallel" || word == "group"

fun kf_skip_string(source: &string, begin: int) -> int {
    at := begin + 1
    depth := 0
    for kf_byte(source, at) != 0 && kf_byte(source, at) != '\n' {
        ch := kf_byte(source, at)
        next := kf_byte(source, at + 1)
        if ch == '\\' && next != 0 {
            at += 2
            continue
        }
        if depth == 0 && ch == '"' {
            return at + 1
        }
        if depth == 0 && (ch == '{' || ch == '}') && next == ch {
            at += 2
            continue
        }
        if ch == '{' {
            depth += 1
        } else if ch == '}' && depth > 0 {
            depth -= 1
        } else if depth > 0 && ch == '"' {
            at = kf_skip_string(source, at)
            continue
        }
        at += 1
    }
    return at
}

fun kf_lines(d: *KfDocument) -> list[KfLine] {
    lines: list[KfLine]
    current: KfLine
    blank := 0
    at := 0
    d.tokens.push(KfToken{})
    for at < d.source.len && kf_byte(d.source, at) != 0 {
        gap := at
        for kf_byte(d.source, at) == ' ' || kf_byte(d.source, at) == '\t' || kf_byte(d.source, at) == '\r' {
            at += 1
        }
        if kf_byte(d.source, at) == '\n' || kf_byte(d.source, at) == 0 {
            if current.tokens.len == 0 {
                blank += 1
            } else {
                current.blank = blank
                lines.push(current.take())
                blank = 0
            }
            current = KfLine{}
            if kf_byte(d.source, at) != 0 {
                at += 1
            }
            continue
        }
        token := KfToken{kind: 'p', first: at, gap: gap}
        first := at
        ch := kf_byte(d.source, at)
        next := kf_byte(d.source, at + 1)
        if ch == '/' && next == '/' {
            for kf_byte(d.source, at) != 0 && kf_byte(d.source, at) != '\n' {
                at += 1
            }
            token.kind = 'C'
        } else if ch == '/' && next == '*' {
            at += 2
            for kf_byte(d.source, at) != 0 && !(kf_byte(d.source, at) == '*' && kf_byte(d.source, at + 1) == '/') {
                at += 1
            }
            if kf_byte(d.source, at) != 0 {
                at += 2
            }
            token.kind = 'C'
        } else if ch == 'r' && next == '"' {
            at += 2
            for kf_byte(d.source, at) != 0 && kf_byte(d.source, at) != '"' && kf_byte(d.source, at) != '\n' {
                at += 1
            }
            if kf_byte(d.source, at) == '"' {
                at += 1
            }
            token.kind = 's'
        } else if ch == '"' {
            at = kf_skip_string(d.source, at)
            if kf_byte(d.source, at - 1) != '"' || at == first + 1 {
                at = first + 1
                for kf_byte(d.source, at) != 0 && kf_byte(d.source, at) != '"' && kf_byte(d.source, at) != '\n' {
                    if kf_byte(d.source, at) == '\\' && kf_byte(d.source, at + 1) != 0 {
                        at += 1
                    }
                    at += 1
                }
                if kf_byte(d.source, at) == '"' {
                    at += 1
                }
            }
            token.kind = 's'
        } else if ch == '\'' || ch == '`' {
            at += 1
            for kf_byte(d.source, at) != 0 && kf_byte(d.source, at) != ch && kf_byte(d.source, at) != '\n' {
                if ch == '\'' && kf_byte(d.source, at) == '\\' && kf_byte(d.source, at + 1) != 0 {
                    at += 1
                }
                at += 1
            }
            if kf_byte(d.source, at) == ch {
                at += 1
            }
            token.kind = ch == '\'' ? 'c' : 't'
        } else if kf_letter(ch) {
            for kf_byte(d.source, at) != 0 && (kf_letter(kf_byte(d.source, at)) || kf_digit(kf_byte(d.source, at))) {
                at += 1
            }
            token.kind = 'i'
            token.proc_word = d.source[first..at] == "proc"
            token.keyword = token.proc_word || kf_keyword(d.source[first..at])
        } else if kf_digit(ch) {
            for kf_byte(d.source, at) != 0 {
                current_byte := kf_byte(d.source, at)
                exponent := (current_byte == '+' || current_byte == '-') && (kf_byte(d.source, at - 1) == 'e' || kf_byte(d.source, at - 1) == 'E') && !(kf_byte(d.source, first) == '0' && (kf_byte(d.source, first + 1) == 'x' || kf_byte(d.source, first + 1) == 'X'))
                if !kf_letter(current_byte) && !kf_digit(current_byte) && !(current_byte == '.' && kf_digit(kf_byte(d.source, at + 1))) && !exponent {
                    break
                }
                at += 1
            }
            token.kind = 'n'
        } else {
            length := 1
            for operator in & {"...", "<<=", ">>=", "..=", "+%=", "-%=", "*%=", "+%", "-%", "*%", "=>", "->", ":=", "==", "!=", "<=", ">=", "&&", "||", "<<", ">>", "..", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^="} {
                if kf_prefix(d.source, at, operator) {
                    length = operator.len
                    break
                }
            }
            at += length
        }
        token.last = at
        id := d.tokens.len
        d.tokens.push(token)
        current.tokens.push(id)
    }
    if current.tokens.len != 0 {
        current.blank = blank
        lines.push(current.take())
    }
    return lines
}

fun kf_value_end(d: &KfDocument, id: int) -> bool {
    kind := kf_kind(d, id)
    if kind == 'n' || kind == 's' || kind == 'c' {
        return true
    }
    if kind == 'i' {
        return !d.tokens[id].keyword || kf_equal(d, id, "true") || kf_equal(d, id, "false") || kf_equal(d, id, "nil") || kf_equal(d, id, "none")
    }
    return kf_is(d, id, ")") || kf_is(d, id, "]") || kf_is(d, id, "}}") || kf_is(d, id, "?")
}

fun kf_binary(d: &KfDocument, id: int) -> bool {
    for op in & {"->", "+", "-", "*", "/", "%", "&", "|", "^", "<<", ">>", "&&", "||", "==", "!=", "<", ">", "<=", ">=", "=", ":=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>=", "+%", "-%", "*%", "+%=", "-%=", "*%="} {
        if kf_is(d, id, op) {
            return true
        }
    }
    return false
}

fun kf_type_question(d: &KfDocument, id: int) -> bool {
    return id == 0 || kf_is(d, id, ",") || kf_is(d, id, ")") || kf_is(d, id, "]") || kf_is(d, id, "=") || kf_is(d, id, "}}") || kf_kind(d, id) == 'C' || kf_kind(d, id) == 't' || kf_is(d, id, ";") || kf_is(d, id, ".")
}

fun kf_ternary(d: &KfDocument, tokens: &list[int], at: int) -> bool {
    id := kf_at(tokens, at)
    return kf_is(d, id, "?") && d.tokens[id].first > d.tokens[id].gap && !kf_type_question(d, kf_at(tokens, at + 1))
}

fun kf_name(d: &KfDocument, tokens: &list[int], at: int) -> bool {
    id := kf_at(tokens, at)
    if kf_kind(d, id) != 'i' {
        return false
    }
    if kf_is(d, kf_at(tokens, at - 1), ".") || (kf_word(d, id, "select") && kf_word(d, kf_at(tokens, at - 1), "fun")) || (kf_word(d, id, "group") && kf_is(d, kf_at(tokens, at + 1), "(")) {
        return true
    }
    return !d.tokens[id].keyword
}

fun kf_value_at(d: &KfDocument, tokens: &list[int], at: int) -> bool {
    id := kf_at(tokens, at)
    if (kf_word(d, id, "ok") || kf_word(d, id, "fail")) && !kf_is(d, kf_at(tokens, at - 1), ".") {
        return false
    }
    if kf_is(d, id, "?") {
        return !kf_ternary(d, tokens, at)
    }
    return kf_kind(d, id) == 'i' ? kf_name(d, tokens, at) || kf_value_end(d, id) : kf_value_end(d, id)
}

fun kf_unary(d: &KfDocument, tokens: &list[int], at: int) -> bool {
    id := kf_at(tokens, at)
    if !kf_is(d, id, "-") && !kf_is(d, id, "+") && !kf_is(d, id, "&") && !kf_is(d, id, "*") {
        return false
    }
    return !kf_value_at(d, tokens, at - 1) || (at == 1 && kf_word(d, kf_at(tokens, 0), "lock"))
}

fun kf_space(d: &KfDocument, tokens: &list[int], at, depth: int, ternaries: *list[int]) -> bool {
    a, b := kf_at(tokens, at - 1), kf_at(tokens, at)
    space := d.tokens[b].first > d.tokens[b].gap || d.tokens[b].one_space
    if kf_is(d, b, "?") {
        if kf_ternary(d, tokens, at) {
            ternaries.push(depth)
        }
        return space && !kf_is(d, kf_at(tokens, at + 1), ".")
    }
    if kf_kind(d, b) == 'C' || kf_kind(d, b) == 't' {
        return true
    }
    if kf_is(d, a, "(") || kf_is(d, a, "[") || kf_is(d, b, ")") || kf_is(d, b, "]") || kf_is(d, b, ",") || kf_is(d, b, ";") {
        return false
    }
    if kf_is(d, a, ",") || kf_is(d, a, ";") {
        return true
    }
    if kf_is(d, a, ".") || kf_is(d, b, ".") {
        return false
    }
    if kf_is(d, a, "...") || kf_is(d, b, "...") {
        return space
    }
    if kf_is(d, b, "..") && (kf_is(d, a, ":") || kf_is(d, a, ",")) {
        return true
    }
    if kf_is(d, a, "..") || kf_is(d, b, "..") || kf_is(d, a, "..=") || kf_is(d, b, "..=") || kf_is(d, a, "@") || kf_is(d, a, "#") {
        return false
    }
    if kf_is(d, b, "!") && ((kf_kind(d, a) == 'p' && kf_binary(d, a)) || (kf_kind(d, a) == 'i' && !kf_name(d, tokens, at - 1))) {
        return true
    }
    if kf_is(d, a, "!") || kf_is(d, b, "!") {
        return space
    }
    if kf_is(d, a, "~") {
        return false
    }
    if kf_is(d, a, "?") && kf_ternary(d, tokens, at - 1) {
        return true
    }
    if kf_is(d, b, ":") {
        if ternaries.len != 0 && ternaries[ternaries.len - 1] == depth {
            ternaries.remove(ternaries.len - 1)
            return true
        }
        return false
    }
    if kf_is(d, a, ":") {
        return true
    }
    if kf_is(d, b, "(") || kf_is(d, b, "[") {
        if kf_word(d, a, "import") && kf_is(d, b, "(") {
            return true
        }
        if kf_is(d, b, "(") && (kf_word(d, a, "ok") || kf_word(d, a, "fail")) && !kf_is(d, kf_at(tokens, at - 2), ".") {
            return space
        }
        if kf_is(d, a, ")") && kf_is(d, b, "(") {
            return space
        }
        if kf_word(d, a, "task") && kf_is(d, b, "[") {
            return false
        }
        if kf_name(d, tokens, at - 1) || kf_word(d, a, "fun") || kf_word(d, a, "struct") || kf_is(d, a, ")") || kf_is(d, a, "]") || (kf_is(d, a, "?") && !kf_ternary(d, tokens, at - 1)) || (kf_is(d, b, "[") && kf_kind(d, a) == 's') || kf_unary(d, tokens, at - 1) {
            return false
        }
        return true
    }
    if kf_is(d, b, "{{") {
        if d.tokens[b].block {
            return true
        }
        if kf_is(d, a, "{{") && !d.tokens[a].block {
            return false
        }
        return kf_name(d, tokens, at - 1) || kf_is(d, a, "]") ? space : true
    }
    if kf_is(d, a, "{{") && kf_is(d, b, "}}") {
        return false
    }
    if kf_is(d, a, "{{") {
        return d.tokens[a].block
    }
    if kf_is(d, b, "}}") {
        return d.tokens[b].block
    }
    if kf_kind(d, a) == 'p' && kf_binary(d, a) {
        return !kf_unary(d, tokens, at - 1)
    }
    if kf_kind(d, b) == 'p' && kf_binary(d, b) {
        return kf_unary(d, tokens, at) ? space || !kf_is(d, a, "{{") : true
    }
    return true
}

// 0 is a literal brace; 1 is an unnamed block; 2/3/4 are declarations.
fun kf_block_kind(d: &KfDocument, tokens: &list[int], at: int) -> int {
    if at == 0 {
        return 1
    }
    previous := kf_at(tokens, at - 1)
    if kf_is(d, previous, "->") {
        return 1
    }
    if (kf_kind(d, previous) == 'p' && (kf_binary(d, previous) || kf_is(d, previous, "(") || kf_is(d, previous, "[") || kf_is(d, previous, ",") || kf_is(d, previous, ":"))) || kf_word(d, previous, "return") || kf_word(d, previous, "or") {
        return 0
    }
    depth := 0
    assignment := false
    j := at - 1
    for j >= 0 {
        id := tokens[j]
        if kf_is(d, id, ")") || kf_is(d, id, "]") || kf_is(d, id, "}}") {
            depth += 1
        } else if kf_is(d, id, "(") || kf_is(d, id, "[") || kf_is(d, id, "{{") {
            if depth == 0 {
                break
            }
            depth -= 1
        } else if depth == 0 && d.tokens[id].control_semi {
            return 1
        } else if depth == 0 && kf_is(d, id, "=") {
            assignment = true
        } else if depth == 0 && kf_kind(d, id) == 'i' && !kf_is(d, kf_at(tokens, j - 1), ".") {
            if kf_word(d, id, "struct") {
                return 2
            }
            if kf_word(d, id, "enum") {
                return 3
            }
            if kf_word(d, id, "union") {
                return 4
            }
            for word in & {"if", "for", "switch", "select", "else", "unsafe", "fun", "defer", "errdefer", "group", "lock", "when", "asm"} {
                if kf_word(d, id, word) {
                    return assignment && word == "fun" ? 0 : 1
                }
            }
        }
        j -= 1
    }
    return 0
}

fun kf_open(d: &KfDocument, id: int) -> bool {
    return kf_is(d, id, "{{") || kf_is(d, id, "(") || kf_is(d, id, "[")
}

fun kf_close(d: &KfDocument, id: int) -> bool {
    return kf_is(d, id, "}}") || kf_is(d, id, ")") || kf_is(d, id, "]")
}

fun kf_flush(output: *list[KfLine], part: *KfLine) {
    if part.tokens.len != 0 {
        output.push(part.take())
    }
}

fun kf_mark_semicolons(d: *KfDocument, lines: &list[KfLine]) {
    tokens: list[int]
    for line in &lines {
        for id in &line.tokens {
            tokens.push(id)
        }
    }
    for i in 0..tokens.len {
        if !kf_word(d, tokens[i], "if") || kf_is(d, kf_at(&tokens, i - 1), ".") {
            continue
        }
        parens, brackets := 0, 0
        for j in i + 1..tokens.len {
            id := tokens[j]
            if parens == 0 && brackets == 0 && kf_is(d, id, "{{") {
                break
            }
            if parens == 0 && brackets == 0 && kf_is(d, id, ";") {
                d.tokens[id].control_semi = true
                break
            }
            if kf_is(d, id, "(") {
                parens += 1
            }
            if kf_is(d, id, ")") {
                parens -= 1
            }
            if kf_is(d, id, "[") {
                brackets += 1
            }
            if kf_is(d, id, "]") {
                brackets -= 1
            }
            if parens < 0 || brackets < 0 || (parens == 0 && brackets == 0 && kf_is(d, id, "}}")) {
                break
            }
        }
    }
}

fun kf_split_statements(d: *KfDocument, lines: list[KfLine]) -> list[KfLine] {
    kf_mark_semicolons(*d, &lines)
    output: list[KfLine]
    levels: list[int]
    for line in &lines {
        part := KfLine{blank: line.blank}
        i := 0
        for i < line.tokens.len {
            id := line.tokens[i]
            part.tokens.push(id)
            if kf_open(d, id) {
                levels.push(id)
            } else if kf_close(d, id) && levels.len != 0 {
                levels.remove(levels.len - 1)
            }
            if kf_is(d, id, ";") && !d.tokens[id].control_semi && (levels.len == 0 || kf_is(d, kf_last(&levels), "{{")) {
                for i + 1 < line.tokens.len && kf_kind(d, line.tokens[i + 1]) == 'C' {
                    i += 1
                    part.tokens.push(line.tokens[i])
                }
                if i + 1 < line.tokens.len {
                    kf_flush(*output, *part)
                }
            }
            i += 1
        }
        kf_flush(*output, *part)
    }
    return output
}

fun kf_split_imports(d: &KfDocument, lines: list[KfLine]) -> list[KfLine] {
    output: list[KfLine]
    group := false
    for line in &lines {
        open := line.tokens.len >= 2 && kf_word(d, line.tokens[0], "import") && kf_is(d, line.tokens[1], "(")
        if !group && !open {
            output.push(line.clone())
            continue
        }
        part := KfLine{blank: line.blank}
        i := 0
        for i < line.tokens.len {
            id := line.tokens[i]
            opening := open && i == 1
            if opening {
                group = true
            }
            if group && kf_is(d, id, ")") {
                if part.tokens.len != 0 && !(open && i == 2) {
                    kf_flush(*output, *part)
                }
                group = false
            }
            semi := group && kf_is(d, id, ";") && part.tokens.len != 0 && kf_kind(d, kf_last(part.tokens)) == 's'
            if !semi {
                part.tokens.push(id)
            }
            if group && (opening || semi || kf_is(d, id, ",")) {
                for i + 1 < line.tokens.len && kf_kind(d, line.tokens[i + 1]) == 'C' {
                    i += 1
                    part.tokens.push(line.tokens[i])
                }
                if i + 1 < line.tokens.len && !(opening && kf_is(d, line.tokens[i + 1], ")")) {
                    kf_flush(*output, *part)
                }
            }
            i += 1
        }
        kf_flush(*output, *part)
    }
    return output
}

fun kf_statement_end(d: &KfDocument, id: int) -> bool {
    if kf_kind(d, id) == 'i' {
        if !d.tokens[id].keyword {
            return true
        }
        for word in & {"return", "break", "continue", "true", "false", "none", "nil", "task", "parallel", "group"} {
            if kf_word(d, id, word) {
                return true
            }
        }
        return false
    }
    kind := kf_kind(d, id)
    return kind == 'n' || kind == 's' || kind == 'c' || kind == 't' || kf_is(d, id, ")") || kf_is(d, id, "]") || kf_is(d, id, "}}") || kf_is(d, id, "?") || kf_is(d, id, "!")
}

fun kf_elide_semicolons(d: &KfDocument, lines: *list[KfLine]) {
    levels: list[int]
    pending := 0
    for li in 0..lines.len {
        last := lines[li].tokens.len - 1
        for last >= 0 && kf_kind(d, lines[li].tokens[last]) == 'C' {
            last -= 1
        }
        i := 0
        for i < lines[li].tokens.len {
            id := lines[li].tokens[i]
            if !kf_is(d, kf_at(lines[li].tokens, i - 1), ".") && (kf_word(d, id, "enum") || kf_word(d, id, "union")) {
                pending = id
            }
            if kf_open(d, id) {
                opening := id
                if kf_is(d, id, "{{") {
                    if pending != 0 {
                        opening = pending
                    }
                    pending = 0
                }
                levels.push(opening)
            } else if kf_close(d, id) && levels.len != 0 {
                levels.remove(levels.len - 1)
            }
            if i != last || !kf_is(d, id, ";") || d.tokens[id].control_semi || i == 0 || (levels.len != 0 && !kf_is(d, kf_last(&levels), "{{")) {
                i += 1
                continue
            }
            before := i - 1
            for before >= 0 && kf_kind(d, lines[li].tokens[before]) == 'C' {
                before -= 1
            }
            if before < 0 || !kf_statement_end(d, lines[li].tokens[before]) {
                i += 1
                continue
            }
            next := 0
            j := li + 1
            for j < lines.len && next == 0 {
                for value in &lines[j].tokens {
                    if kf_kind(d, value) != 'C' {
                        next = value
                        break
                    }
                }
                j += 1
            }
            if next != 0 && (kf_word(d, next, "else") || kf_is(d, next, "&&") || kf_is(d, next, "||")) {
                i += 1
                continue
            }
            lines[li].tokens.remove(i)
            i += 1
        }
    }
}

fun kf_split_cases(d: &KfDocument, lines: list[KfLine]) -> list[KfLine] {
    output: list[KfLine]
    for line in &lines {
        part := KfLine{blank: line.blank}
        depth := 0
        label := false
        i := 0
        for i < line.tokens.len {
            id := line.tokens[i]
            clause := depth == 0 && (kf_word(d, id, "case") || kf_word(d, id, "default")) && !kf_is(d, kf_at(line.tokens, i - 1), ".")
            if clause {
                kf_flush(*output, *part)
                label = true
            }
            part.tokens.push(id)
            if kf_open(d, id) {
                depth += 1
            }
            else if kf_close(d, id) {
                depth -= 1
            }
            if label && depth == 0 && kf_is(d, id, ":") {
                label = false
                for i + 1 < line.tokens.len && kf_kind(d, line.tokens[i + 1]) == 'C' {
                    i += 1
                    part.tokens.push(line.tokens[i])
                }
                if i + 1 < line.tokens.len {
                    kf_flush(*output, *part)
                }
            }
            i += 1
        }
        kf_flush(*output, *part)
    }
    return output
}

fun kf_split_partial_blocks(d: &KfDocument, lines: list[KfLine]) -> list[KfLine] {
    output: list[KfLine]
    braces: list[bool]
    for line in &lines {
        part := KfLine{blank: line.blank}
        for i in 0..line.tokens.len {
            id := line.tokens[i]
            opening := kf_is(d, id, "{{")
            block := false
            if opening {
                block = kf_block_kind(d, line.tokens, i) == 1
                braces.push(block)
            } else if kf_is(d, id, "}}") && braces.len != 0 {
                block = braces[braces.len - 1]
                braces.remove(braces.len - 1)
                if block && part.tokens.len != 0 && !kf_is(d, kf_last(part.tokens), "{{") {
                    kf_flush(*output, *part)
                }
            }
            part.tokens.push(id)
            if opening && block && i + 1 < line.tokens.len && !kf_is(d, line.tokens[i + 1], "}}") && kf_kind(d, line.tokens[i + 1]) != 'C' {
                kf_flush(*output, *part)
            }
        }
        kf_flush(*output, *part)
    }
    return output
}

fun kf_starts(d: &KfDocument, id: int, prefix: &string) -> bool {
    token := d.tokens[id]
    return token.last - token.first >= prefix.len && kf_prefix(d.source, token.first, prefix)
}

fun kf_split_blocks(d: *KfDocument, lines: list[KfLine]) -> list[KfLine] {
    output: list[KfLine]
    todo: list[KfLine]
    for original in &lines {
        todo.push(original.clone())
        for todo.len != 0 {
            line := todo[todo.len - 1].clone()
            todo.remove(todo.len - 1)
            open_at, close_at := -1, -1
            i := 0
            for i < line.tokens.len && open_at < 0 {
                if kf_is(d, line.tokens[i], "{{") && kf_block_kind(d, line.tokens, i) == 1 {
                    depth := 0
                    for j in i..line.tokens.len {
                        id := line.tokens[j]
                        if kf_open(d, id) {
                            depth += 1
                        }
                        else if kf_close(d, id) {
                            depth -= 1
                            if depth == 0 {
                                if j > i + 1 && kf_is(d, id, "}}") {
                                    open_at = i
                                    close_at = j
                                }
                                break
                            }
                        }
                    }
                }
                i += 1
            }
            if open_at < 0 {
                output.push(line.take())
                continue
            }
            head := KfLine{blank: line.blank}
            body, rest: KfLine
            end := line.tokens.len
            last := kf_last(line.tokens)
            comment := kf_kind(d, last) == 'C' && kf_starts(d, last, "//")
            if comment {
                end -= 1
            }
            for j in 0..open_at + 1 {
                head.tokens.push(line.tokens[j])
            }
            if comment {
                d.tokens[last].one_space = true
                head.tokens.push(last)
            }
            for j in open_at + 1..close_at {
                body.tokens.push(line.tokens[j])
            }
            for j in close_at..end {
                rest.tokens.push(line.tokens[j])
            }
            output.push(head.take())
            todo.push(rest.take())
            todo.push(body.take())
        }
    }
    return kf_split_partial_blocks(d, output.take())
}

struct KfDeclaration {
    kind: int
    typed: bool
}

fun kf_field_after(d: &KfDocument, tokens: &list[int], begin: int) -> bool {
    at := begin
    if kf_word(d, kf_at(tokens, at), "pub") {
        at += 1
    }
    if kf_kind(d, kf_at(tokens, at)) != 'i' {
        return false
    }
    at += 1
    for at + 1 < tokens.len && kf_is(d, tokens[at], ",") && kf_kind(d, tokens[at + 1]) == 'i' {
        at += 2
    }
    return kf_is(d, kf_at(tokens, at), ":")
}

fun kf_split_declarations(d: &KfDocument, lines: list[KfLine]) -> list[KfLine] {
    output: list[KfLine]
    levels: list[KfDeclaration]
    pending := 0
    for line in &lines {
        part := KfLine{blank: line.blank}
        end_variant := false
        if levels.len != 0 && levels[levels.len - 1].kind == 2 && (kf_field_after(d, line.tokens, 0) || kf_is(d, kf_at(line.tokens, 0), "@")) {
            levels[levels.len - 1].typed = false
        }
        for i in 0..line.tokens.len {
            id := line.tokens[i]
            if end_variant && kf_kind(d, id) != 'C' {
                kf_flush(*output, *part)
                end_variant = false
            }
            if kf_word(d, id, "fun") && kf_kind(d, kf_at(line.tokens, i + 1)) == 'i' {
                split := -1
                j := part.tokens.len - 1
                for j >= 0 {
                    if kf_is(d, part.tokens[j], "}}") {
                        split = j + 1
                        break
                    }
                    j -= 1
                }
                if split >= 0 && split < part.tokens.len && kf_is(d, part.tokens[split], ";") {
                    for split < part.tokens.len && kf_is(d, part.tokens[split], ";") {
                        split += 1
                    }
                    suffix: KfLine
                    for j in split..part.tokens.len {
                        suffix.tokens.push(part.tokens[j])
                    }
                    for part.tokens.len > split {
                        part.tokens.remove(part.tokens.len - 1)
                    }
                    kf_flush(*output, *part)
                    part = suffix.take()
                }
            }
            if !kf_is(d, kf_at(line.tokens, i - 1), ".") {
                if kf_word(d, id, "struct") {
                    pending = 2
                }
                else if kf_word(d, id, "enum") {
                    pending = 3
                }
                else if kf_word(d, id, "union") {
                    pending = 4
                }
            }
            declaration := levels.len != 0 && levels[levels.len - 1].kind != 0
            // A line break separates variants. Keep trailing comments with
            // their variant and leave nested type and parameter lists alone.
            if declaration && levels[levels.len - 1].kind != 2 && kf_is(d, id, ",") {
                end_variant = true
                continue
            }
            if kf_is(d, id, "}}") && declaration && part.tokens.len != 0 && !kf_is(d, kf_last(part.tokens), "{{") {
                kf_flush(*output, *part)
            }
            part.tokens.push(id)
            if kf_open(d, id) {
                kind := kf_is(d, id, "{{") ? pending : 0
                if kf_is(d, id, "{{") {
                    pending = 0
                }
                levels.push(KfDeclaration{kind: kind})
                if kind != 0 && i + 1 < line.tokens.len && !kf_is(d, line.tokens[i + 1], "}}") {
                    kf_flush(*output, *part)
                }
            } else if kf_close(d, id) {
                if levels.len != 0 {
                    levels.remove(levels.len - 1)
                }
            } else if declaration {
                if kf_is(d, id, ":") {
                    levels[levels.len - 1].typed = true
                }
                comma := kf_is(d, id, ",") && levels[levels.len - 1].typed && kf_field_after(d, line.tokens, i + 1)
                if kf_is(d, id, ";") || comma {
                    levels[levels.len - 1].typed = false
                    if i + 1 < line.tokens.len && kf_kind(d, line.tokens[i + 1]) != 'C' && !kf_is(d, line.tokens[i + 1], "}}") {
                        kf_flush(*output, *part)
                    }
                }
            }
        }
        kf_flush(*output, *part)
    }
    return output
}

fun kf_width(source: &string, begin, end: int) -> int {
    width := 0
    for i in begin..end {
        if (source[i] & 192) != 128 {
            width += 1
        }
    }
    return width
}

fun kf_gap_width(d: &KfDocument, id: int) -> int {
    token := d.tokens[id]
    return token.one_space ? 1 : kf_width(d.source, token.gap, token.first)
}

fun kf_text_width(d: &KfDocument, id: int) -> int {
    token := d.tokens[id]
    return token.proc_word ? 3 : kf_width(d.source, token.first, token.last)
}

fun kf_comment_line(d: &KfDocument, tokens: &list[int]) -> bool {
    for id in &tokens {
        if kf_kind(d, id) != 'C' {
            return false
        }
    }
    return tokens.len != 0
}

fun kf_comment_continues(d: &KfDocument, lines: &list[KfLine], begin: int) -> bool {
    at := begin
    column := kf_gap_width(d, lines[at].tokens[0])
    for at > 0 && lines[at].blank == 0 && kf_comment_line(d, lines[at - 1].tokens) && kf_gap_width(d, lines[at - 1].tokens[0]) == column {
        at -= 1
    }
    if at == 0 || lines[at].blank > 0 {
        return false
    }
    previous := &lines[at - 1]
    if previous.tokens.len < 2 || kf_kind(d, kf_last(previous.tokens)) != 'C' {
        return false
    }
    end := 0
    for i in 0..previous.tokens.len {
        id := previous.tokens[i]
        end += kf_gap_width(d, id)
        if i + 1 < previous.tokens.len {
            end += kf_text_width(d, id)
        }
    }
    return column == end
}

fun kf_ends_open(d: &KfDocument, tokens: &list[int]) -> bool {
    at := tokens.len
    for at > 0 && kf_kind(d, tokens[at - 1]) == 'C' {
        at -= 1
    }
    return at > 0 && kf_is(d, tokens[at - 1], "{{")
}

fun kf_contract_header(d: &KfDocument, tokens: &list[int]) -> bool {
    return tokens.len >= 2 && kf_is(d, tokens[0], "#") && kf_word(d, tokens[1], "verify")
}

fun kf_contract_clause(d: &KfDocument, tokens: &list[int]) -> bool {
    return tokens.len >= 2 && (kf_word(d, tokens[0], "in") || kf_word(d, tokens[0], "out")) && kf_is(d, tokens[1], ":")
}

fun kf_annotation_start(d: &KfDocument, lines: &list[KfLine], at: int) -> int {
    depth := 0
    i := at
    for i >= 0 {
        tokens := &lines[i].tokens
        j := tokens.len - 1
        for j >= 0 {
            id := tokens[j]
            if kf_is(d, id, ")") || kf_is(d, id, "]") {
                depth += 1
            }
            else if kf_is(d, id, "(") || kf_is(d, id, "[") {
                depth -= 1
            }
            j -= 1
        }
        if depth == 0 {
            for j in 0..tokens.len - 1 {
                if kf_word(d, tokens[j], "fun") && kf_kind(d, tokens[j + 1]) == 'i' {
                    return -1
                }
            }
            if kf_contract_header(d, tokens) || kf_contract_clause(d, tokens) {
                return i
            }
            return kf_is(d, tokens[0], "@") ? i : -1
        }
        if depth < 0 {
            return -1
        }
        i -= 1
    }
    return -1
}

fun kf_declaration_start(d: &KfDocument, lines: &list[KfLine], begin: int) -> int {
    start := begin
    for start > 0 && lines[start].blank == 0 {
        if kf_comment_line(d, lines[start - 1].tokens) {
            if kf_comment_continues(d, lines, start - 1) {
                break
            }
            start -= 1
            continue
        }
        annotation := kf_annotation_start(d, lines, start - 1)
        if annotation >= 0 {
            start = annotation
            continue
        }
        break
    }
    return start
}

fun kf_separate_functions(d: &KfDocument, lines: *list[KfLine]) {
    for li in 0..lines.len {
        function := false
        for i in 0..lines[li].tokens.len - 1 {
            if kf_word(d, lines[li].tokens[i], "fun") && kf_kind(d, lines[li].tokens[i + 1]) == 'i' {
                function = true
            }
        }
        if !function {
            continue
        }
        start := kf_declaration_start(d, lines, li)
        if start > 0 && !kf_ends_open(d, lines[start - 1].tokens) {
            lines[start].blank = 1
        }
    }
}

fun kf_separate_types(d: &KfDocument, lines: *list[KfLine]) {
    levels: list[bool]
    pending := false
    for li in 0..lines.len {
        closed := false
        for i in 0..lines[li].tokens.len {
            id := lines[li].tokens[i]
            if levels.len == 0 && !kf_is(d, kf_at(lines[li].tokens, i - 1), ".") && (kf_word(d, id, "struct") || kf_word(d, id, "enum") || kf_word(d, id, "union")) {
                pending = true
                start := kf_declaration_start(d, lines, li)
                if start > 0 && !kf_ends_open(d, lines[start - 1].tokens) {
                    lines[start].blank = 1
                }
            }
            if kf_open(d, id) {
                declaration := levels.len == 0 && pending && kf_is(d, id, "{{")
                levels.push(declaration)
                if kf_is(d, id, "{{") {
                    pending = false
                }
            } else if kf_close(d, id) && levels.len != 0 {
                closed = closed || (levels.len == 1 && levels[levels.len - 1])
                levels.remove(levels.len - 1)
            }
        }
        if closed {
            next := li + 1
            for next < lines.len && kf_comment_line(d, lines[next].tokens) && kf_comment_continues(d, lines, next) {
                next += 1
            }
            if next < lines.len {
                lines[next].blank = 1
            }
        }
    }
}

fun kf_group_header(d: &KfDocument, lines: *list[KfLine]) {
    first, last, package_line, imports := -1, -1, -1, -1
    group := false
    for li in 0..lines.len {
        tokens := &lines[li].tokens
        if kf_comment_line(d, tokens) {
            continue
        }
        if group {
            last = li
            if kf_is(d, tokens[0], ")") {
                group = false
            }
            continue
        }
        if !kf_word(d, tokens[0], "package") && !kf_word(d, tokens[0], "import") {
            break
        }
        group = kf_word(d, tokens[0], "import") && tokens.len >= 2 && kf_is(d, tokens[1], "(") && (tokens.len < 3 || !kf_is(d, tokens[2], ")"))
        if first < 0 {
            first = li
        }
        if kf_word(d, tokens[0], "package") {
            package_line = li
        }
        else if imports < 0 {
            imports = li
        }
        last = li
    }
    if first < 0 {
        return
    }
    for li in first + 1..last + 1 {
        lines[li].blank = 0
    }
    if package_line >= 0 && imports >= 0 {
        start := imports
        for start > package_line + 1 && kf_comment_line(d, lines[start - 1].tokens) {
            start -= 1
        }
        lines[start].blank = 1
    }
    if last + 1 < lines.len {
        lines[last + 1].blank = 1
    }
}

fun kf_gap_tab(d: &KfDocument, id: int) -> bool {
    token := d.tokens[id]
    if token.one_space {
        return false
    }
    for at in token.gap..token.first {
        if d.source[at] == '\t' {
            return true
        }
    }
    return false
}

fun kf_line_widths(d: &KfDocument, lines: &list[KfLine]) -> list[int] {
    widths, opens, ternaries: list[int]
    for line in &lines {
        level := opens.len
        depth, pending, start := 0, 0, 0
        for start < line.tokens.len {
            id := line.tokens[start]
            if !kf_close(d, id) {
                break
            }
            if opens.len != 0 {
                opens[opens.len - 1] -= 1
                if opens[opens.len - 1] == 0 {
                    opens.remove(opens.len - 1)
                }
            }
            start += 1
        }
        if start != 0 {
            level = opens.len
        }
        first := line.tokens[0]
        if kf_is(d, first, ".") || kf_is(d, first, "&&") || kf_is(d, first, "||") {
            level += 1
        }
        if level != 0 && (kf_word(d, first, "case") || kf_word(d, first, "default")) {
            level -= 1
        }
        width := 4 * level
        ternaries.clear()
        for i in 0..line.tokens.len {
            id := line.tokens[i]
            if i != 0 && kf_space(d, line.tokens, i, depth, *ternaries) {
                whitespace := (kf_kind(d, id) == 'C' || kf_kind(d, id) == 't') && (d.tokens[id].first > d.tokens[id].gap || d.tokens[id].one_space) && !kf_gap_tab(d, id)
                width += whitespace ? kf_gap_width(d, id) : 1
            }
            width += kf_text_width(d, id)
            if kf_open(d, id) {
                depth += 1
                pending += 1
            }
            else if kf_close(d, id) {
                for ternaries.len != 0 && ternaries[ternaries.len - 1] == depth {
                    ternaries.remove(ternaries.len - 1)
                }
                depth -= 1
                if i >= start {
                    if pending != 0 {
                        pending -= 1
                    }
                    else if opens.len != 0 {
                        opens[opens.len - 1] -= 1
                        if opens[opens.len - 1] == 0 {
                            opens.remove(opens.len - 1)
                        }
                    }
                }
            }
        }
        if pending != 0 {
            opens.push(pending)
        }
        widths.push(width)
    }
    return widths
}

struct KfLink {
    token, match, line, next_call: int
    chained: bool
}

fun kf_call_dot(d: &KfDocument, links: &list[KfLink], open: int) -> int {
    name := open - 1
    if name >= 0 && kf_is(d, links[name].token, "]") {
        name = links[name].match - 1
    }
    if name < 2 || kf_kind(d, links[name].token) != 'i' || !kf_is(d, links[name - 1].token, ".") {
        return 0
    }
    receiver := links[name - 2].token
    return kf_is(d, receiver, "?") || !kf_value_end(d, receiver) ? 0 : links[name - 1].token
}

fun kf_receiver_line(d: &KfDocument, links: &list[KfLink], open: int) -> int {
    name := open - 1
    if kf_is(d, links[name].token, "]") {
        name = links[name].match - 1
    }
    return links[name - 2].line
}

fun kf_lambda_argument(d: &KfDocument, links: &list[KfLink], open: int) -> bool {
    end := links[open].match
    j := open + 1
    for j < end {
        id := links[j].token
        last := links[j].match > j ? links[j].match : j
        first := j == open + 1 || kf_is(d, links[j - 1].token, ",") || kf_is(d, links[j - 1].token, ":")
        if first && (kf_kind(d, id) == 'i' || kf_is(d, id, "(")) && last + 1 < end && kf_is(d, links[last + 1].token, "->") {
            return true
        }
        j = last + 1
    }
    return false
}

fun kf_split_calls(d: *KfDocument, lines: list[KfLine]) -> list[KfLine] {
    links: list[KfLink]
    stack: list[int]
    for li in 0..lines.len {
        for id in &lines[li].tokens {
            if kf_kind(d, id) == 'C' {
                continue
            }
            at := links.len
            link := KfLink{token: id, match: -1, line: li, next_call: -1}
            if kf_open(d, id) {
                stack.push(at)
            }
            else if stack.len != 0 && kf_close(d, id) {
                open := stack[stack.len - 1]
                stack.remove(stack.len - 1)
                link.match = open
                links[open].match = at
            }
            links.push(link)
        }
    }
    for i in 0..links.len {
        if !kf_is(d, links[i].token, "(") || links[i].match <= i || kf_call_dot(d, &links, i) == 0 {
            continue
        }
        next := links[i].match + 1
        if next + 2 >= links.len || !kf_is(d, links[next].token, ".") {
            continue
        }
        open := next + 2
        if kf_is(d, links[open].token, "[") {
            open = links[open].match + 1
        }
        if open > next && open < links.len && kf_is(d, links[open].token, "(") && links[open].match > open && kf_call_dot(d, &links, open) != 0 {
            links[i].next_call = open
            links[open].chained = true
        }
    }
    widths: list[int]
    for i in 0..links.len {
        if links[i].chained || !kf_is(d, links[i].token, "(") || links[i].match <= i || kf_call_dot(d, &links, i) == 0 {
            continue
        }
        wrap := false
        end := i
        step := i
        for step >= 0 {
            end = links[step].match
            wrap = wrap || kf_lambda_argument(d, &links, step)
            step = links[step].next_call
        }
        if !wrap && links[i].next_call >= 0 {
            if widths.len == 0 {
                widths = kf_line_widths(d, &lines)
            }
            wrap = kf_receiver_line(d, &links, i) != links[end].line || widths[links[i].line] > 80
        }
        if wrap {
            step = i
            for step >= 0 {
                dot := kf_call_dot(d, &links, step)
                d.tokens[dot].wrap_call = true
                step = links[step].next_call
            }
        }
    }
    output: list[KfLine]
    part: KfLine
    for li in 0..lines.len {
        if part.tokens.len == 0 {
            part.blank = lines[li].blank
        }
        for id in &lines[li].tokens {
            if d.tokens[id].wrap_call && part.tokens.len != 0 {
                kf_flush(*output, *part)
            }
            part.tokens.push(id)
        }
        if part.tokens.len == 1 && d.tokens[part.tokens[0]].wrap_call && li + 1 < lines.len && kf_kind(d, lines[li + 1].tokens[0]) == 'i' {
            continue
        }
        kf_flush(*output, *part)
    }
    return output
}

struct KfIndent {
    count, level: int
}

fun kf_output_gap(output: *string, d: &KfDocument, id: int) {
    token := d.tokens[id]
    if token.one_space {
        output.push(' ')
    }
    else {
        output.push(d.source[token.gap..token.first])
    }
}

fun kf_render(d: *KfDocument, lines: &list[KfLine]) -> string {
    output: string
    note_in, note_out := -1, -1
    opens: list[KfIndent]
    braces: list[bool]
    ternaries: list[int]
    contract := false
    for li in 0..lines.len {
        line := &lines[li]
        k := 0
        level := opens.len != 0 ? opens[opens.len - 1].level : 0
        for k < line.tokens.len {
            if !kf_close(d, line.tokens[k]) {
                break
            }
            if opens.len != 0 {
                opens[opens.len - 1].count -= 1
                if opens[opens.len - 1].count == 0 {
                    level = opens[opens.len - 1].level - 1
                    opens.remove(opens.len - 1)
                }
            }
            k += 1
        }
        first := line.tokens[0]
        if opens.len == 0 {
            if kf_contract_header(d, line.tokens) {
                contract = true
            } else if contract && kf_contract_clause(d, line.tokens) {
                level += 1
            } else if !kf_comment_line(d, line.tokens) {
                contract = false
            }
        }
        if kf_is(d, first, "&&") || kf_is(d, first, "||") || kf_is(d, first, ".") {
            level += 1
        }
        if kf_word(d, first, "case") || kf_word(d, first, "default") {
            level -= 1
        }
        if level < 0 {
            level = 0
        }
        after_open := li > 0 && line.blank > 0 && kf_is(d, kf_last(lines[li - 1].tokens), "{{")
        before_close := kf_is(d, first, "}}")
        if line.blank > 0 && li > 0 && !after_open && !before_close {
            output.push('\n')
        }
        under := line.tokens.len == 1 && kf_kind(d, first) == 'C' && line.blank == 0 && note_in >= 0 && kf_gap_width(d, first) == note_in
        line_start := output.len
        if under {
            for _ in 0..note_out {
                output.push(' ')
            }
        }
        else {
            for _ in 0..level {
                output.push("    ")
            }
        }
        for i in 0..line.tokens.len {
            id := line.tokens[i]
            if kf_is(d, id, "{{") {
                block := kf_block_kind(d, line.tokens, i) != 0
                d.tokens[id].block = block
                braces.push(block)
            } else if kf_is(d, id, "}}") {
                d.tokens[id].block = braces.len != 0 ? braces[braces.len - 1] : true
                if braces.len != 0 {
                    braces.remove(braces.len - 1)
                }
            }
        }
        ternaries.clear()
        depth, column_in := 0, 0
        noted := under
        for i in 0..line.tokens.len {
            id := line.tokens[i]
            token := d.tokens[id]
            column_in += kf_gap_width(d, id)
            if i > 0 && kf_space(d, line.tokens, i, depth, *ternaries) {
                if (token.kind == 'C' || token.kind == 't') && (token.first > token.gap || token.one_space) && !kf_gap_tab(d, id) {
                    kf_output_gap(*output, d, id)
                }
                else {
                    output.push(' ')
                }
            }
            if i > 0 && i == line.tokens.len - 1 && token.kind == 'C' {
                note_in = column_in
                note_out = kf_width(&output, line_start, output.len)
                noted = true
            }
            if token.proc_word {
                output.push("fun")
            }
            else {
                output.push(d.source[token.first..token.last])
            }
            column_in += kf_text_width(d, id)
            if kf_open(d, id) {
                depth += 1
            }
            else if kf_close(d, id) {
                for ternaries.len != 0 && ternaries[ternaries.len - 1] == depth {
                    ternaries.remove(ternaries.len - 1)
                }
                depth -= 1
            }
        }
        if !noted {
            note_in = -1
            note_out = -1
        }
        output.push('\n')
        pending := 0
        for i in k..line.tokens.len {
            id := line.tokens[i]
            if kf_open(d, id) {
                pending += 1
            }
            else if kf_close(d, id) {
                if pending > 0 {
                    pending -= 1
                }
                else if opens.len != 0 {
                    opens[opens.len - 1].count -= 1
                    if opens[opens.len - 1].count == 0 {
                        opens.remove(opens.len - 1)
                    }
                }
            }
        }
        if pending > 0 {
            base := opens.len != 0 ? opens[opens.len - 1].level : 0
            if kf_is(d, first, ".") && (pending > 1 || !kf_is(d, kf_last(line.tokens), "{{")) {
                base = level
            }
            opens.push(KfIndent{count: pending, level: base + 1})
        }
    }
    return output
}

pub fun kf_format(source: &string) -> string {
    d := KfDocument{source: source.clone()}
    lines := kf_lines(*d)
    lines = kf_split_blocks(*d, lines.take())
    lines = kf_split_declarations(&d, lines.take())
    lines = kf_split_statements(*d, lines.take())
    lines = kf_split_cases(&d, lines.take())
    lines = kf_split_blocks(*d, lines.take())
    lines = kf_split_imports(&d, lines.take())
    kf_elide_semicolons(&d, *lines)
    lines = kf_split_calls(*d, lines.take())
    kf_separate_functions(&d, *lines)
    kf_separate_types(&d, *lines)
    kf_group_header(&d, *lines)
    return kf_render(*d, &lines)
}

// Compare source tokens before declaration lowering, so differences in
// visibility, literal spelling and branch headers survive the safety check.
@safe extern fun kc_header_value(token, field: int) -> int

@safe extern fun kc_header_byte(token, offset: int) -> u8

fun kf_semantic_tokens(source: &string) -> list[Lexeme] {
    unsafe {
        scanner := Scanner{bytes: ptr[u8](source), limit: source.len, at: Location{line: 1, column: 1}, probe: true}
        return lex_all(*scanner)
    }
}

fun kf_initializer(tokens: &list[Lexeme], start: int, native_count: int = -1) -> bool {
    parens, brackets, braces := 0, 0, 0
    limit := native_count >= 0 ? native_count : tokens.len
    for index in start..limit {
        kind := native_count >= 0 ? LexKind(kc_header_value(index, 0)) : tokens[index].kind
        if kind == LexKind.EOF {
            return false
        }
        if kind == LexKind.Semi && parens == 0 && brackets == 0 && braces == 0 {
            return native_count >= 0 ? kc_header_value(index, 1) == 1 && kc_header_byte(index, 0) == ';' : tokens[index].end.line != 0
        }
        if kind == LexKind.LParen {
            parens += 1
        }
        else if kind == LexKind.RParen {
            parens -= 1
        }
        else if kind == LexKind.LBracket {
            brackets += 1
        }
        else if kind == LexKind.RBracket {
            brackets -= 1
        }
        else if kind == LexKind.LBrace && parens == 0 && brackets == 0 && braces == 0 {
            return false
        }
        else if kind == LexKind.LBrace {
            braces += 1
        }
        else if kind == LexKind.RBrace {
            if braces == 0 {
                return false
            }
            braces -= 1
        }
    }
    return false
}

export fun kc_header_initializer(start, count: int) -> bool {
    empty: list[Lexeme]
    return kf_initializer(&empty, start, count)
}

// Only a declaration body permits replacing a comma with a newline.
// Look back from the opening brace, including an optional enum base type.
fun kf_variants_open(tokens: &list[Lexeme], brace: int) -> bool {
    i := brace - 1
    for i >= 0 && tokens[i].kind == LexKind.Semi {
        i -= 1
    }
    if i < 1 || tokens[i].kind != LexKind.Ident {
        return false
    }
    i -= 1
    if i > 0 && tokens[i].kind == LexKind.Ident && tokens[i - 1].kind == LexKind.KwEnum {
        i -= 1
    }
    return (tokens[i].kind == LexKind.KwEnum || tokens[i].kind == LexKind.KwUnion) &&
    (i == 0 || tokens[i - 1].kind != LexKind.Dot)
}

fun kf_skip_separator(tokens: &list[Lexeme], at: int, group, variants: bool) -> bool {
    if at + 1 >= tokens.len {
        return false
    }
    next := tokens[at + 1].kind
    if variants && tokens[at].kind == LexKind.Comma {
        return next == LexKind.RBrace && at > 0 && (ends_statement(tokens[at - 1].kind) || tokens[at - 1].kind == LexKind.Semi)
    }
    if tokens[at].kind != LexKind.Semi {
        return false
    }
    if variants && next == LexKind.Comma {
        return true
    }
    return next == LexKind.RBrace || next == LexKind.KwCase || next == LexKind.KwDefault || (group && next == LexKind.RParen)
}

fun kf_attached(tokens: &list[Lexeme], at: int) -> bool {
    return tokens[at - 1].end.line != 0 && tokens[at - 1].end.offset == tokens[at].begin.offset
}

fun kf_same_tokens(before, after: &string) -> bool {
    x := kf_semantic_tokens(before)
    y := kf_semantic_tokens(after)
    i, j := 0, 0
    group := false
    variant_depth := 0
    for {
        variants := variant_depth == 1
        for kf_skip_separator(&x, i, group, variants) {
            i += 1
        }
        for kf_skip_separator(&y, j, group, variants) {
            j += 1
        }
        if i == x.len || j == y.len {
            return i == x.len && j == y.len
        }
        separator := (x[i].kind == LexKind.Semi || (variants && x[i].kind == LexKind.Comma)) &&
        (y[j].kind == LexKind.Semi || (variants && y[j].kind == LexKind.Comma))
        if variant_depth != 0 {
            part switch x[i].kind {
            case LexKind.LParen, LexKind.LBracket, LexKind.LBrace:
                variant_depth += 1
            case LexKind.RParen, LexKind.RBracket, LexKind.RBrace:
                variant_depth -= 1
            }
        } else if x[i].kind == LexKind.LBrace && kf_variants_open(&x, i) {
            variant_depth = 1
        }
        if i != 0 && x[i - 1].kind == LexKind.KwImport && x[i].kind == LexKind.LParen {
            group = true
        }
        else if x[i].kind == LexKind.RParen {
            group = false
        }
        if !separator && x[i].kind != y[j].kind {
            return false
        }
        if !separator && x[i].kind != LexKind.KwFun &&
        before[x[i].begin.offset..x[i].end.offset] != after[y[j].begin.offset..y[j].end.offset] {
            return false
        }
        if x[i].kind == LexKind.KwIf && kf_initializer(&x, i + 1) != kf_initializer(&y, j + 1) {
            return false
        }
        if x[i].kind == LexKind.Question && i > 0 && j > 0 && i + 1 < x.len && x[i + 1].kind != LexKind.Dot && kf_attached(&x, i) != kf_attached(&y, j) {
            return false
        }
        i += 1
        j += 1
    }
}

fun kc_verify_formatter() {
    assert(kf_same_tokens("enum E u8 {{ A = 1, B, }}", "enum E u8 {{\n A = 1\n B\n}}"))
    assert(kf_same_tokens("union U {{ int, map[int, bool] }}", "union U {{\n int\n map[int, bool]\n}}"))
    assert(!kf_same_tokens("enum E {{ A, B }}", "enum E {{ A B }}"))
    assert(!kf_same_tokens("union U {{ map[int, bool] }}", "union U {{ map[int\n bool] }}"))
    assert(!kf_same_tokens("union U {{ fun(int, int) }}", "union U {{ fun(int\n int) }}"))
    assert(!kf_same_tokens("struct S {{ x, y: int }}", "struct S {{ x\n y: int }}"))
    assert(!kf_same_tokens("f(x, y)", "f(x\n y)"))
    assert(!kf_same_tokens("xs := {{1, 2}}", "xs := {{1\n 2}}"))
    assert(kf_same_tokens("proc f() {{}}", "fun f() {{}}"))
    assert(kf_same_tokens("fun f() {{ x := 1; return x; }}", "fun f() {{\n    x := 1\n    return x\n}}\n"))
    assert(!kf_same_tokens("pub fun f() {{}}", "fun f() {{}}"))
    assert(!kf_same_tokens("file fun f() {{}}", "pub fun f() {{}}"))
    assert(!kf_same_tokens("x := read()?", "x := read() ?"))
    assert(!kf_same_tokens("if n := f(); n > 0 {{}}", "if n := f()\n n > 0 {{}}"))
    assert(!kf_same_tokens("x := \"a\\0b\"", "x := \"a\\0c\""))
    for path in & {
        r"Q:\workspace\lang\dev\tests\e_bad.k",
        r"Q:\workspace\lang\dev\tests\e91_bind\main.k",
        r"Q:\workspace\lang\dev\tests\pub_errors\main.k",
        r"Q:\workspace\lang\dev\tests\48_copies.k",
        r"Q:\workspace\lang\tests\e_bad.k",
        "Q:/workspace/tests/lang/e_bad.k",
        "/workspace/tests/lang/e_bad.k"
    } {
        assert(kf_fixture(kf_path(tc_native_text(path))))
    }
    for path in & {
        r"Q:\workspace\lang\dev\tests\381_implicit_shadowed_returns.k",
        r"Q:\workspace\projects\schema\kapp\lib\examples.k",
        "/workspace/projects/wm-editor-desktop/scripts/example.k"
    } {
        assert(!kf_fixture(kf_path(tc_native_text(path))))
    }
}
