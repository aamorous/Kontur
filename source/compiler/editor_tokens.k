// A query reads the checked snapshot. The file already holds all active tokens,
// including their source ranges after compile-time branch selection.
@safe extern fun kc_ed_package(packages, index: int) -> int

@safe extern fun kc_ed_token(file, index, field: int) -> int

struct EdFile {
    owner, node: int
}

fun ed_file(packages, source: int) -> EdFile {
    if source >= 0 {
        for i in 0..kc_ed_package(packages, -1) {
            owner := kc_ed_package(packages, i)
            for j in 0..kc_sp_count(1, owner) {
                node := kc_sp_item(1, owner, j)
                if kc_sp_file(node) == source {
                    return EdFile{owner: owner, node: node}
                }
            }
        }
    }
    return EdFile{}
}

struct EdCursor {
    offset, line, column, units: int
}

// The scanner counts Unicode scalars from one. LSP counts UTF-16 units from zero.
fun ed_advance(cursor: *EdCursor, text: &string, line, column: int) -> int {
    for cursor.offset < text.len && cursor.line < line {
        if text[cursor.offset] == '\n' {
            cursor.line += 1
            cursor.column = 1
            cursor.units = 0
        }
        cursor.offset += 1
    }
    for cursor.column < column && cursor.offset < text.len && text[cursor.offset] != '\n' {
        byte := text[cursor.offset]
        width := byte < 128 ? 1 : cp_utf8_width(text, cursor.offset, int(byte))
        cursor.offset += width == 0 ? 1 : width
        cursor.units += width == 4 ? 2 : 1
        cursor.column += 1
    }
    return cursor.units
}

fun ed_key(line, column: int) -> int = (line << 32) | column

struct EdReturn {
    syntax: ScReturnSyntax
    constructor: bool
}

fun ed_mark_returns(file: &EdFile, source: int, migrate: bool = false) -> map[int, EdReturn] {
    marks: map[int, EdReturn]
    work: list[SyntaxJob]
    for i in 0..kc_sp_count(3, file.node) {
        decl := kc_sp_item(3, file.node, i)
        if DeclKind(kc_sp_decl(decl, 0)) != DeclKind.Function {
            continue
        }
        procedure := kc_sp_decl(decl, 5)
        if migrate {
            kc_tc_proc_set(procedure, 4, file.owner)
            kc_lower_procedure_returns(procedure)
        }
        body := kc_tc_proc(procedure, 17)
        if body != 0 {
            work.push(SyntaxJob{node: body, kind: SyntaxRecord.Stmt})
        }
    }
    for work.len > 0 {
        job := work[work.len - 1]
        work.remove(work.len - 1)
        node := job.node
        if job.kind == SyntaxRecord.Type || (job.kind == SyntaxRecord.Expr && tc_expr_kind(node) == ExprKind.Procedure) {
            continue
        }
        if job.kind == SyntaxRecord.Stmt && StmtKind(kc_sc_statement(node, 0)) == StmtKind.Return && kc_sc_statement(node, 9) > 0 {
            syntax := ScReturnSyntax(kc_sc_statement(node, 34))
            position := kc_sc_position(1, node)
            if syntax != ScReturnSyntax.Explicit && (!migrate || syntax != ScReturnSyntax.Expression) && kc_vs_read(4, position, 0) == source {
                value := kc_sc_item(0, node, 0)
                type_id := kc_tc_expr(value, 2)
                if syntax != ScReturnSyntax.Expression || type_id == 0 || tc_kind(type_id) != TcTypeKind.Void {
                    marks[ed_key(kc_vs_read(4, position, 1), kc_vs_read(4, position, 2))] = EdReturn{syntax: syntax, constructor: tc_is_constructor(value)}
                }
            }
        }
        syntax_expand(*work, job, false)
    }
    return marks
}

fun ed_token_type(file: &EdFile, index: int, constructor: bool) -> int {
    kind := LexKind(kc_ed_token(file.node, index, 0))
    if constructor || parser_keyword(kind) {
        return 0
    }
    if kind == LexKind.Int || kind == LexKind.Float {
        return 3
    }
    if kind == LexKind.String || kind == LexKind.Char {
        return 4
    }
    if kind != LexKind.Ident {
        return 5
    }
    if index + 1 < kc_ed_token(file.node, -1, 0) {
        next := LexKind(kc_ed_token(file.node, index + 1, 0))
        if next == LexKind.LParen {
            return 1
        }
        if next == LexKind.Dot {
            name := tr_text(kc_ed_token(file.node, index, 5))
            imports := kc_sp_imports(file.owner, kc_sp_file(file.node))
            for i in 0..kc_sp_count(5, imports) {
                if name == tr_text(kc_sp_key(imports, i)) {
                    return 6
                }
            }
        }
    }
    return 2
}

fun ed_write_tokens(output: int, file: &EdFile, source: int) {
    marks := ed_mark_returns(file, source)
    if marks.len == 0 {
        return
    }
    text := tr_text(kc_call_source(source, 5))
    cursor := EdCursor{line: 1, column: 1}
    previous_line := 0
    previous_column := 0
    emitted := 0
    for i in 0..kc_ed_token(file.node, -1, 0) {
        // A newline can insert a virtual semicolon at the next expression.
        end_line := kc_ed_token(file.node, i, 3)
        if end_line == 0 {
            continue
        }
        line := kc_ed_token(file.node, i, 1)
        column := kc_ed_token(file.node, i, 2)
        key := ed_key(line, column)
        mark := marks.get(key) or continue
        start := ed_advance(*cursor, &text, line, column)
        finish := ed_advance(*cursor, &text, line, end_line == line ? kc_ed_token(file.node, i, 4) : 2147483647)
        if finish <= start {
            continue
        }
        kind := ed_token_type(file, i, mark.constructor)
        row := line - 1
        offset := row == previous_line ? start - previous_column : start
        if emitted > 0 {
            cp_put(output, ",")
        }
        cp_put(output, "{row - previous_line},{offset},{finish - start},{kind},1")
        previous_line = row
        previous_column = start
        emitted += 1
        if emitted == marks.len {
            break
        }
    }
}

fun kc_editor_tokens(output, packages, source: int) {
    cp_put(output, "[")
    file := ed_file(packages, source)
    if file.node != 0 {
        ed_write_tokens(output, &file, source)
    }
    cp_put(output, "]")
}
