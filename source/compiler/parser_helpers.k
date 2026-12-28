// Lookahead and declaration recovery use the same token span as the parser.
// All decisions are read-only; only explicit keyword recovery retags a token.
@safe extern fun kc_parser_state(field: int) -> int

@safe extern fun kc_parser_imported(token: int) -> bool

@safe extern fun kc_parser_retag(token, kind: int)

fun parser_keyword(kind: LexKind) -> bool {
    return int(kind) >= int(LexKind.KwPub) && int(kind) <= int(LexKind.KwWhen)
}

fun kc_parser_recover_keywords() {
    length := 0
    for peek(length) == LexKind.Ident || parser_keyword(peek(length)) {
        length += 1
        if peek(length) != LexKind.Comma {
            break
        }
        length += 1
    }
    if length == 0 || (peek(length) != LexKind.Colon && peek(length) != LexKind.Define) {
        return
    }
    for index in 0..length {
        if parser_keyword(peek(index)) {
            keyword_problem(kc_cursor() + index)
            kc_parser_retag(kc_cursor() + index, int(LexKind.Ident))
        }
    }
}

fun kc_parser_looks_like_decl() -> bool {
    if peek() != LexKind.Ident {
        return false
    }
    offset := 0
    if kc_parser_imported(kc_cursor()) && peek(1) == LexKind.Dot && peek(2) == LexKind.Ident {
        offset += 2
    }
    offset += 1
    if peek(offset) == LexKind.LBracket {
        offset += 1
        depth := 1
        for depth > 0 && peek(offset) != LexKind.EOF && peek(offset) != LexKind.Semi {
            if peek(offset) == LexKind.LBracket {
                depth += 1
            }
            if peek(offset) == LexKind.RBracket {
                depth -= 1
            }
            offset += 1
        }
        if depth > 0 {
            return false
        }
    }
    for peek(offset) == LexKind.Bang || peek(offset) == LexKind.Question {
        offset += 1
    }
    if peek(offset) != LexKind.Ident {
        return false
    }
    next := peek(offset + 1)
    return next == LexKind.Assign || next == LexKind.Semi || next == LexKind.Comma ||
    next == LexKind.RBrace || next == LexKind.EOF
}

fun kc_parser_old_declaration() -> bool {
    if !kc_parser_looks_like_decl() || word_is(kc_cursor(), "ok") || word_is(kc_cursor(), "fail") {
        return false
    }
    declaration_hint(false)
    return true
}

fun kc_parser_assembly_ahead() -> bool {
    if peek() != LexKind.Ident || !word_is(kc_cursor(), "asm") || peek(1) != LexKind.LParen {
        return false
    }
    offset, depth := 2, 1
    for depth > 0 && peek(offset) != LexKind.EOF {
        kind := peek(offset)
        offset += 1
        if kind == LexKind.LParen {
            depth += 1
        }
        if kind == LexKind.RParen {
            depth -= 1
        }
    }
    if depth != 0 {
        return false
    }
    if peek(offset) == LexKind.Semi && word_is(kc_cursor() + offset, "\n") && peek(offset + 1) == LexKind.LBrace {
        offset += 1
    }
    return peek(offset) == LexKind.LBrace
}

fun kc_parser_final_literal() -> bool {
    if kc_parser_state(0) == 0 || kc_parser_state(1) != kc_parser_state(2) || peek() != LexKind.LBrace {
        return false
    }
    braces, parens, brackets := 0, 0, 0
    panic_block, literal_shape := false, false
    index := 0
    for {
        kind := peek(index)
        if kind == LexKind.EOF {
            return false
        }
        if braces == 1 && parens == 0 && brackets == 0 {
            if kind == LexKind.Comma || kind == LexKind.Colon {
                literal_shape = true
            }
            leaving := index > 0 && peek(index - 1) == LexKind.KwOr
            qualified := kind == LexKind.KwSelect && index > 0 && peek(index - 1) == LexKind.Dot
            if ((kind == LexKind.KwReturn || kind == LexKind.KwBreak || kind == LexKind.KwContinue) && !leaving) ||
            kind == LexKind.KwDefer || kind == LexKind.KwErrdefer || kind == LexKind.KwIf || kind == LexKind.KwFor ||
            kind == LexKind.KwSwitch || (kind == LexKind.KwSelect && !qualified) || kind == LexKind.KwUnsafe ||
            kind == LexKind.Define || kind == LexKind.Assign {return false}
            if kind == LexKind.Semi {
                after := index + 1
                for peek(after) == LexKind.Semi && word_is(kc_cursor() + after, "\n") {
                    after += 1
                }
                if !word_is(kc_cursor() + index, "\n") || (peek(after) != LexKind.RBrace && peek(after) != LexKind.Comma) {
                    return false
                }
            }
            if index == 1 && kind == LexKind.Ident && word_is(kc_cursor() + index, "panic") && peek(index + 1) == LexKind.LParen {
                panic_block = true
            }
        }
        if kind == LexKind.LBrace {
            braces += 1
        }
        if kind == LexKind.LParen {
            parens += 1
        }
        if kind == LexKind.LBracket {
            brackets += 1
        }
        if kind == LexKind.RParen {
            parens -= 1
        }
        if kind == LexKind.RBracket {
            brackets -= 1
        }
        if kind == LexKind.RBrace {
            braces -= 1
            if braces == 0 {
                after := index + 1
                for peek(after) == LexKind.Semi {
                    after += 1
                }
                return peek(after) == LexKind.RBrace && (!panic_block || literal_shape)
            }
        }
        index += 1
    }
}

