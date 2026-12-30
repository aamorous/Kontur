@safe extern fun kc_asm_source(token, field: int) -> int

@safe extern fun kc_asm_error(token, offset, message: int)

@safe extern fun kc_asm_begin(id: int)

@safe extern fun kc_asm_part(id, literal, operand: int)

@safe extern fun kc_asm_end(id, closing: int)

struct AsmTemplate {
    id: int
    literal: string
    indices: map[string, int]
    used: map[int, bool]
    amd64: bool
}

fun asm_columns(text: &string, first, limit: int) -> int {
    columns := 0
    for i in first..limit {
        if (text[i] & u8(0xc0)) != u8(0x80) {
            columns += 1
        }
    }
    return columns
}

// Map a byte offset in the decoded token back to the column in the original
// source. Escape sequences, literal braces and UTF-8 have different widths.
fun asm_column(token, offset: int) -> int {
    line := tr_text(kc_asm_source(token, 0))
    col := kc_asm_source(token, 1)
    i, here := 0, 1
    for i < line.len && here < col {
        i += 1
        for i < line.len && (line[i] & u8(0xc0)) == u8(0x80) {
            i += 1
        }
        here += 1
    }
    raw := i < line.len && line[i] == 'r'
    width := raw ? 2 : 1
    if i + width > line.len || line[i + width - 1] != '"' {
        return 1 + asm_columns(token_spelling(token), 0, offset)
    }
    i += width
    start := i
    left := offset
    for i < line.len && left > 0 {
        ch := line[i]
        i += 1
        left -= 1
        if !raw && ch == '\\' && i < line.len {
            esc := line[i]
            i += 1
            if esc == 'x' && i + 2 <= line.len && hex_digit(line[i]) >= 0 && hex_digit(line[i + 1]) >= 0 {
                ch = u8(hex_digit(line[i]) * 16 + hex_digit(line[i + 1]))
                i += 2
                if ch == '{' || ch == '}' || ch == 0 || ch == 0xc0 {
                    left -= 1
                }
            } else if esc == '0' {
                left -= 1
            }
        } else if ch == 0xc0 || (raw && (ch == '{' || ch == '}')) {
            left -= 1
        }
    }
    return width + asm_columns(&line, start, i)
}

fun asm_problem(token, offset: int, message: &string) {
    kc_asm_error(token, asm_column(token, offset), tc_native_text(message))
}

fun asm_flush(code: *AsmTemplate) {
    if code.literal.len > 0 {
        kc_asm_part(code.id, tc_native_text(&code.literal), 0)
        code.literal.clear()
    }
}

fun asm_line(code: *AsmTemplate, token: int) {
    text := token_spelling(token)
    i := 0
    for i < text.len {
        ch := text[i]
        i += 1
        if (ch == '{' || ch == '}') && i < text.len && text[i] == ch {
            if code.amd64 {
                code.literal.push(u8('%'))
            }
            code.literal.push(ch)
            i += 1
        } else if ch == '{' {
            start := i
            if i < text.len && letter(text[i]) {
                for i < text.len && (letter(text[i]) || digit(text[i])) {
                    i += 1
                }
            }
            if start == i || i == text.len || text[i] != '}' {
                asm_problem(token, start, (kc_english() ? "asm: expected a listed operand name inside {{…}}" : "asm: внутри {{…}} нужно имя из списка операндов"))
                return
            }
            name := &text[start..i]
            index := code.indices.get(name) or -1
            if index < 0 {
                asm_problem(token, start, (kc_english() ? "asm: '{name}' is missing from the operand list" : "asm: «{name}» отсутствует в списке операндов"))
                return
            }
            asm_flush(*code)
            kc_asm_part(code.id, 0, index)
            code.used[index] = true
            i += 1
        } else if ch == '}' {
            asm_problem(token, i - 1, (kc_english() ? "asm: unexpected '}}'. Escape a literal brace with '}}}}'" : "asm: лишняя «}}», для буквальной скобки напишите «}}}}»"))
            return
        } else if ch == 0xc0 && i < text.len && text[i] == 0x80 {
            asm_problem(token, i - 1, (kc_english() ? "asm: null byte in instruction" : "asm: нулевой байт в инструкции"))
            return
        } else {
            if ch == '%' {
                code.literal.push(u8('%'))
            }
            code.literal.push(ch)
        }
    }
}

fun parse_assembly() -> int {
    code := AsmTemplate{id: statement(Statement{kind: StmtKind.Assembly, token: kc_advance()}), amd64: tc_text(14, 0) == "amd64"}
    _ = kc_advance()
    kc_skip_lines()
    outputs: list[int]
    inputs: list[int]
    for peek() != LexKind.RParen && peek() != LexKind.EOF {
        output := peek() == LexKind.Ident && word_is(kc_cursor(), "out") && peek(1) == LexKind.Ident
        if output {
            _ = kc_advance()
        }
        token := expect(LexKind.Ident, (kc_english() ? "an asm operand name" : "имя операнда asm"))
        name := token_spelling(token)
        prior := code.indices.get(name) or -2
        if prior != -2 {
            syntax_error(token, (kc_english() ? "asm: duplicate operand '{name}'" : "asm: операнд «{name}» указан дважды"))
        }
        arg := record(Expression{kind: ExprKind.Ident, token: token})
        if output {
            kc_stmt_target(code.id, arg)
            if prior < 0 {
                code.indices[name] = outputs.len
            }
            outputs.push(token)
        } else {
            kc_stmt_value(code.id, arg)
            if prior == -2 {
                code.indices[name] = -1
            }
            inputs.push(token)
        }
        kc_skip_lines()
        if !consume(LexKind.Comma) {
            break
        }
        kc_skip_lines()
    }
    // GNU operand numbering puts all outputs before all inputs.
    for i in 0..inputs.len {
        name := token_spelling(inputs[i])
        if (code.indices.get(name) or -1) < 0 {
            code.indices[name] = outputs.len + i
        }
    }
    _ = expect(LexKind.RParen, "«)»")
    _ = open_block()
    before := kc_error_count()
    first := true
    for !end_block() {
        if consume(LexKind.Semi) {
            continue
        }
        line := expect(LexKind.String, (kc_english() ? "a quoted asm instruction" : "строка с инструкцией asm в кавычках"))
        if LexKind(kc_token_kind(line)) == LexKind.String {
            if !first {
                code.literal.push("\n\t")
            }
            asm_line(*code, line)
            first = false
        }
        if !end_block() {
            _ = expect(LexKind.Semi, (kc_english() ? "end of asm instruction line" : "конец строки инструкции asm"))
        }
    }
    asm_flush(*code)
    kc_asm_end(code.id, expect(LexKind.RBrace, "«}}»"))
    if kc_error_count() == before {
        for i in 0..outputs.len {
            if !code.used.has(i) {
                syntax_error(outputs[i], (kc_english() ? "asm: output '{token_spelling(outputs[i])}' is missing from the instructions" : "asm: выход «{token_spelling(outputs[i])}» не указан в тексте инструкций"))
            }
        }
    }
    return code.id
}
