@safe extern fun kc_ed_node(group, node, index: int) -> int

@safe extern fun kc_ed_path(source: int) -> int

// All handles below point into one checked snapshot. Queries never attach
// temporary expressions or symbols to the program being inspected.
struct EdQuery {
    source, line, column: int
    completion: bool
    expression, symbol, type_node, procedure, structure, callee: int
}

struct EdHelp {
    text: string
    position: int
}

fun ed_same_line(query: &EdQuery, position: int) -> bool {
    return position != 0 && kc_vs_read(4, position, 1) == query.line && kc_vs_read(4, position, 0) == query.source
}

fun ed_name_column(query: &EdQuery, position: int, name: &string) -> bool {
    delta := query.column - kc_vs_read(4, position, 2)
    if delta < 0 {
        return false
    }
    if delta == 0 {
        return true
    }
    if delta >= name.len {
        return false
    }
    count := 0
    for byte in &name {
        if (byte & 0xc0) != 0x80 {
            count += 1
            if count > delta {
                return true
            }
        }
    }
    return false
}

fun ed_set_expression(query: *EdQuery, expression: int) {
    query.expression = expression
    query.symbol = 0
}

fun ed_expression(query: *EdQuery, expression: int) {
    kind := tc_expr_kind(expression)
    position := kc_sc_position(0, expression)
    left := kc_tc_expr(expression, 3)
    field := kind == ExprKind.Field || kind == ExprKind.OptionalField
    if query.completion {
        end := kc_sc_position(4, expression)
        if kc_tc_expr(expression, 2) != 0 && ed_same_line(query, end) && kc_vs_read(4, end, 2) == query.column + 1 {
            ed_set_expression(*query, expression)
        }
        // An intermediate postfix node may lack an end, but its field knows
        // the dot immediately following the receiver.
        if field && left != 0 && ed_same_line(query, position) && kc_vs_read(4, position, 2) == query.column + 2 {
            ed_set_expression(*query, left)
        }
    }
    if (kind == ExprKind.Ident || field) && ed_same_line(query, position) {
        name := tc_text(0, expression)
        if name.len > 0 && ed_name_column(query, position, &name) {
            ed_set_expression(*query, expression)
        }
    }
    if kind == ExprKind.Call && left != 0 && kc_tc_expr(expression, 7) != 0 &&
    (tc_expr_kind(left) == ExprKind.Ident || tc_expr_kind(left) == ExprKind.Field) {
        name_at := kc_sc_position(0, left)
        if ed_same_line(query, name_at) && ed_name_column(query, name_at, tc_text(0, left)) {
            query.callee = kc_tc_expr(expression, 7)
        }
    }
}

fun ed_type_node(query: *EdQuery, node: int) {
    position := kc_vf_node(node, 2)
    if !ed_same_line(query, position) {
        return
    }
    name := tr_name(node)
    if name.len == 0 || name[0] == '#' {
        return
    }
    qualifier := tr_qual(node)
    if ed_name_column(query, position, qualifier.len == 0 ? name : "{qualifier}.{name}") {
        query.type_node = node
    }
}

fun ed_variable(query: *EdQuery, symbol, position: int) {
    if symbol != 0 && ed_same_line(query, position) && ed_name_column(query, position, tc_text(4, symbol)) {
        query.expression = 0
        query.symbol = symbol
    }
}

fun ed_visit(query: *EdQuery, root: int, kind: SyntaxRecord) {
    if root == 0 {
        return
    }
    work: list[SyntaxJob] = {{node: root, kind: kind}}
    for work.len != 0 {
        job := work[work.len - 1]
        work.remove(work.len - 1)
        node := job.node
        part switch job.kind {
        case SyntaxRecord.Type:
            ed_type_node(*query, node)
        case SyntaxRecord.Expr:
            ed_expression(*query, node)
        case SyntaxRecord.Stmt:
            if StmtKind(kc_sc_statement(node, 0)) == StmtKind.Variable && query.expression == 0 && query.symbol == 0 {
                for i in 0..kc_bnd_statement(node, 3) {
                    symbol := kc_bnd_item(2, node, i)
                    if symbol != 0 {
                        ed_variable(*query, symbol, kc_ob_read(3, symbol, 5))
                        if query.symbol != 0 {
                            break
                        }
                    }
                }
            }
        }
        // The parser can insert a helper at the same position as a string or
        // conversion. Visit the written arguments after the helper so they win.
        first := work.len
        syntax_expand(*work, job, false)
        count := work.len - first
        for i in 0..(count / 2) {
            work.swap(first + i, work.len - 1 - i)
        }
    }
}

fun ed_declaration(query: *EdQuery, decl: int) {
    kind := DeclKind(kc_sp_decl(decl, 0))
    if kind == DeclKind.Function {
        procedure := kc_sp_decl(decl, 5)
        position := kc_sp_position(2, procedure)
        if kc_vs_read(4, position, 1) > query.line {
            return
        }
        if ed_same_line(query, position) && ed_name_column(query, position, tc_text(6, procedure)) {
            query.procedure = procedure
        }
        body := kc_tc_proc(procedure, 17)
        if body != 0 {
            end := kc_sc_position(3, body)
            last := kc_vs_read(4, end, 1)
            if last > 0 && last < query.line && kc_vs_read(4, end, 0) == query.source {
                return
            }
        }
        for i in 0..kc_tc_proc(procedure, 6) {
            symbol := kc_tc_item(4, procedure, i)
            ed_variable(*query, symbol, kc_cv_parameter_position(procedure, i))
        }
        ed_visit(*query, procedure, SyntaxRecord.Proc)
    } else if kind == DeclKind.Structure {
        position := kc_ed_node(0, decl, 0)
        if ed_same_line(query, position) && ed_name_column(query, position, tr_text(kc_ed_node(1, decl, 0))) {
            query.structure = kc_ed_node(2, decl, 0)
        }
        for i in 0..kc_gd_meta(decl, 11, 0) {
            ed_visit(*query, kc_gd_meta(decl, 12, i), SyntaxRecord.Type)
        }
    } else if kind == DeclKind.Value {
        ed_visit(*query, kc_ed_node(3, decl, 0), SyntaxRecord.Type)
        ed_visit(*query, kc_ed_node(4, decl, 0), SyntaxRecord.Expr)
    }
}

fun ed_type_at(packages, node, owner: int) -> int {
    if kc_tr_node(node, 8, 0) != 0 && kc_view_is_string_node(node) {
        return builtins.text_view
    }
    name := kc_tr_node(node, 1, 0)
    source := kc_tr_node(node, 0, 0)
    local := tr_qual(node).len == 0
    target := owner
    if local {
        builtin := kc_ti_lookup(name)
        if builtin != 0 {
            return builtin
        }
    } else if owner != 0 {
        target = kc_sp_import(owner, kc_tr_node(node, 2, 0), source)
    }
    if target != 0 && kc_sp_package(target, 4) != 0 {
        symbol := local ? kc_tc_name(6, name, 0, source) : 0
        if symbol == 0 || kc_tc_symbol(symbol, 14) != target {
            symbol = kc_sp_scope_get(kc_sp_package(target, 4), name)
        }
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
            return kc_tc_symbol(symbol, 1)
        }
    }
    for i in 0..kc_ed_package(packages, -1) {
        scope := kc_sp_package(kc_ed_package(packages, i), 4)
        if scope != 0 {
            symbol := kc_sp_scope_get(scope, name)
            if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
                return kc_tc_symbol(symbol, 1)
            }
        }
    }
    return 0
}

fun ed_type_position(type_id: int) -> int {
    if type_id != 0 && tc_kind(type_id) == TcTypeKind.Struct {
        return kc_ed_node(5, type_id, 0)
    }
    if type_id != 0 && tc_kind(type_id) == TcTypeKind.Union {
        return kc_ed_node(6, type_id, 0)
    }
    return 0
}

fun ed_procedure_help(procedure: int) -> EdHelp {
    return EdHelp{text: ed_signature(procedure), position: kc_sp_position(2, procedure)}
}

fun ed_symbol_help(symbol: int) -> EdHelp {
    kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
    name := tc_text(4, symbol)
    type_id := kc_tc_symbol(symbol, 1)
    position := kc_ob_read(3, symbol, 5)
    switch kind {
    case TcSymbolKind.Variable, TcSymbolKind.Parameter:
        mutable := kc_tc_symbol(symbol, 3) != 0 || (kind == TcSymbolKind.Parameter && ParameterMode(kc_ob_read(3, symbol, 2)) == ParameterMode.Mutate)
        borrowed := kc_tc_symbol(symbol, 32) != 0 || (kind == TcSymbolKind.Parameter && ParameterMode(kc_ob_read(3, symbol, 2)) == ParameterMode.Read)
        prefix := mutable ? "*" : borrowed && type_id != builtins.text_view ? "&" : ""
        return EdHelp{text: "{name}: {prefix}{ed_type(type_id)}", position: position}
    case TcSymbolKind.Global:
        return EdHelp{text: (kc_english() ? "{name}: {ed_type(type_id)}   // global" : "{name}: {ed_type(type_id)}   // глобальная").clone(), position: position}
    case TcSymbolKind.Constant:
        return EdHelp{text: "{name} const: {ed_type(type_id)}", position: position}
    case TcSymbolKind.Procedure:
        signatures: string
        first := 0
        for i in 0..kc_tc_symbol(symbol, 7) {
            procedure := kc_tc_item(2, symbol, i)
            if i == 0 {
                first = kc_sp_position(2, procedure)
            } else {
                signatures.push("\n")
            }
            signatures.push(ed_signature(procedure))
        }
        return EdHelp{text: signatures, position: first}
    case TcSymbolKind.Type:
        return EdHelp{text: ed_type_summary(type_id), position: ed_type_position(type_id)}
    case TcSymbolKind.Package:
        owner := kc_tc_symbol(symbol, 16)
        if owner != 0 && kc_sp_package(owner, 1) != 0 {
            return EdHelp{text: (kc_english() ? "package {name} — C header {tr_text(kc_ed_node(8, owner, 0))}" : "пакет {name} — заголовок C {tr_text(kc_ed_node(8, owner, 0))}").clone()}
        }
        return EdHelp{text: (kc_english() ? "package {name}" : "пакет {name}").clone()}
    case TcSymbolKind.Module:
        return EdHelp{text: "import \"std:{name}\""}
    }
}

fun ed_field_help(expression: int) -> EdHelp {
    receiver := kc_tc_expr(kc_tc_expr(expression, 3), 2)
    if receiver != 0 && tc_kind(receiver) == TcTypeKind.Pointer && kc_tc_type(receiver, 1) != 0 {
        receiver = kc_tc_type(receiver, 1)
    }
    procedure := kc_tc_expr(expression, 7)
    if procedure != 0 {
        return ed_procedure_help(procedure)
    }
    field := kc_tc_expr(expression, 26)
    if receiver != 0 && (tc_kind(receiver) == TcTypeKind.Struct || tc_kind(receiver) == TcTypeKind.Tuple) &&
    field >= 0 && field < kc_tc_type(receiver, 23) {
        name := tc_text(15, receiver, field)
        type_id := kc_tc_field(receiver, field, 0)
        return EdHelp{text: (kc_english() ? "{name}: {ed_type(type_id)}   // field {tc_name(receiver)}" : "{name}: {ed_type(type_id)}   // поле {tc_name(receiver)}").clone(), position: kc_ed_node(7, receiver, field)}
    }
    if receiver != 0 && tc_kind(receiver) == TcTypeKind.Enum {
        return EdHelp{text: "{tc_name(receiver)}.{tc_text(0, expression)}", position: ed_type_position(receiver)}
    }
    type_id := kc_tc_expr(expression, 2)
    if type_id != 0 {
        return EdHelp{text: "{tc_text(0, expression)}: {tc_name(type_id)}"}
    }
    return EdHelp{}
}

fun ed_help(query: &EdQuery, packages, owner: int) -> EdHelp {
    if query.callee != 0 {
        return ed_procedure_help(query.callee)
    }
    if query.symbol != 0 {
        return ed_symbol_help(query.symbol)
    }
    expression := query.expression
    if expression != 0 {
        kind := tc_expr_kind(expression)
        if kind == ExprKind.Ident {
            symbol := kc_tc_expr(expression, 8)
            if symbol != 0 {
                return ed_symbol_help(symbol)
            }
            callee := kc_tc_expr(expression, 7)
            if callee != 0 {
                return ed_procedure_help(callee)
            }
            type_id := kc_tc_expr(expression, 2)
            if kc_tc_expr(expression, 15) >= 0 && type_id != 0 {
                return EdHelp{text: "{tc_name(type_id)}.{tc_text(0, expression)}"}
            }
        }
        if kind == ExprKind.Field || kind == ExprKind.OptionalField {
            return ed_field_help(expression)
        }
    }
    if query.type_node != 0 {
        type_id := ed_type_at(packages, query.type_node, owner)
        if type_id != 0 {
            return EdHelp{text: ed_type_summary(type_id), position: ed_type_position(type_id)}
        }
    } else if query.procedure != 0 {
        return EdHelp{text: ed_signature(query.procedure)}
    } else if query.structure != 0 {
        return EdHelp{text: ed_type_summary(query.structure)}
    }
    return EdHelp{}
}

fun ed_help_output(output: int, help: &EdHelp) {
    if help.text.len > 0 {
        cp_put(output, ",\"hover\":")
        cp_put(output, jv_quote(help.text, false))
    }
    if help.position != 0 {
        path := kc_ed_path(kc_vs_read(4, help.position, 0))
        if path != 0 {
            line := kc_vs_read(4, help.position, 1)
            column := kc_vs_read(4, help.position, 2)
            cp_put(output, ",\"def\":{{\"file\":")
            cp_put(output, jv_quote(tr_text(path), false))
            cp_put(output, ",\"line\":{line},\"col\":{column}}}")
        }
    }
}

fun ed_owner_at(file, line, column: int) -> int {
    best, start := 0, 0
    if file != 0 {
        for i in 0..kc_sp_count(3, file) {
            decl := kc_sp_item(3, file, i)
            if DeclKind(kc_sp_decl(decl, 0)) != DeclKind.Function {
                continue
            }
            procedure := kc_sp_decl(decl, 5)
            at := kc_sp_proc(procedure, 5)
            if at > start && ed_in_block(kc_tc_proc(procedure, 17), line, column) {
                best = procedure
                start = at
            }
        }
    }
    return best
}

fun kc_editor_query(output, packages, source, line, column, mode: int) {
    file := ed_file(packages, source)
    if mode == 'n' {
        ed_names(output, file.owner, ed_owner_at(file.node, line, column), source, line, column)
        return
    }
    query := EdQuery{source: source, line: line, column: column, completion: mode == 'c'}
    if file.node != 0 {
        for i in 0..kc_sp_count(3, file.node) {
            ed_declaration(*query, kc_sp_item(3, file.node, i))
        }
    }
    if query.completion {
        items := EdItems{output: output}
        cp_put(output, ",\"items\":[")
        if query.symbol != 0 {
            ed_members(*items, source, kc_tc_symbol(query.symbol, 1), query.symbol)
        } else if query.expression != 0 {
            symbol := tc_expr_kind(query.expression) == ExprKind.Ident ? kc_tc_expr(query.expression, 8) : 0
            ed_members(*items, source, kc_tc_expr(query.expression, 2), symbol)
        }
        cp_put(output, "]")
    } else {
        ed_help_output(output, ed_help(&query, packages, file.owner))
    }
}
