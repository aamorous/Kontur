@safe extern fun kc_vn_node(node, field: int) -> int

@safe extern fun kc_vn_child(node, index: int) -> int

@safe extern fun kc_vn_procedure(procedure, field, index: int) -> int

@safe extern fun kc_vn_expr_text(expression, field: int) -> int

fun vn_name(node: int) -> string = tc_text(11, kc_vn_node(node, 1))

fun vn_attr(procedure: int, name: &string) -> bool {
    for index in 0..kc_vn_procedure(procedure, 0, 0) {
        if tc_text(11, kc_vn_procedure(procedure, 1, index)) == name {
            return true
        }
    }
    return false
}

export fun kc_view_is_string_node(node: int) -> bool = node != 0 && kc_vn_node(node, 0) == 0 && tc_text(11, kc_vn_node(node, 2)).len == 0 && vn_name(node) == "string" && kc_vn_node(node, 3) == 0 && kc_vn_node(node, 4) == 0

fun kc_view_string_slot(node: int) -> int {
    current := node
    for current != 0 {
        if kc_view_is_string_node(current) {
            return current
        }
        name := vn_name(current)
        count := kc_vn_node(current, 3)
        if kc_vn_node(current, 0) == 0 && tc_text(11, kc_vn_node(current, 2)).len == 0 && name == "list" && count == 1 {
            return current
        }
        if (name == "?" && count == 1) || (name == "or" && count == 2) {
            current = kc_vn_child(current, 0)
            continue
        }
        break
    }
    return 0
}

fun kc_view_declared(node: int) -> bool {
    if node == 0 {
        return false
    }
    pending: list[int] = {node}
    for pending.len > 0 {
        current := pending.pop() or return false
        if kc_vn_node(current, 5) != 0 {
            return true
        }
        name := vn_name(current)
        if name == "or" || name == "," || name == "?" {
            index := kc_vn_node(current, 3)
            for index > 0 {
                index -= 1
                pending.push(kc_vn_child(current, index))
            }
        }
    }
    return false
}

fun kc_view_result_slot(procedure, index: int) -> bool {
    if index >= kc_ob_read(2, procedure, 8) {
        return false
    }
    result := kc_ob_item(4, procedure, index)
    return kc_view_declared(result) || (vn_attr(procedure, "view") && kc_view_string_slot(result) != 0)
}

fun kc_declares_view_result(procedure: int) -> bool {
    for index in 0..kc_ob_read(2, procedure, 8) {
        if kc_view_result_slot(procedure, index) {
            return true
        }
    }
    return false
}

fun vn_targets(context: *VrBody, function: int, targets: *list[int], pending: *list[VrFrame]) {
    if function == 0 {
        return
    }
    kind := tc_expr_kind(function)
    if kind == ExprKind.Procedure && kc_tc_expr(function, 7) != 0 {
        targets.push(kc_tc_expr(function, 7))
        return
    }
    procedure := context.procedure
    pkg := kc_tc_proc(procedure, 4)
    name := 0
    inside := pkg
    qualifier := kc_vn_expr_text(function, 1)
    file := kc_vs_read(4, kc_sc_position(0, function), 0)
    if kind == ExprKind.Ident {
        name = kc_vn_expr_text(function, 0)
        if tc_text(11, qualifier).len != 0 {
            inside = kc_sp_import(pkg, qualifier, file)
        }
    } else if kind == ExprKind.Field {
        name = kc_vn_expr_text(function, 0)
    }
    if name == 0 || inside == 0 || kc_sp_package(inside, 4) == 0 {
        return
    }
    if kind == ExprKind.Ident && tc_text(11, qualifier).len == 0 {
        local := vf_local(context, name)
        if local >= 0 && !context.locals[local].finding_targets {
            if context.locals[local].visit == context.search {
                return
            }
            context.locals[local].finding_targets = true
            pending.push({local: local})
            return
        }
    }
    symbol := kc_sp_scope_get(kc_sp_package(inside, 4), name)
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Procedure {
        for index in 0..kc_tc_symbol(symbol, 7) {
            targets.push(kc_sp_item(6, symbol, index))
        }
    }
    if kind == ExprKind.Field {
        imports := kc_sp_imports(pkg, file)
        count := imports != 0 ? kc_sp_count(5, imports) : 0
        for index in 0..count {
            imported := kc_sp_item(5, imports, index)
            if imported == 0 || kc_sp_package(imported, 4) == 0 || imported == pkg {
                continue
            }
            imported_symbol := kc_sp_scope_get(kc_sp_package(imported, 4), name)
            if imported_symbol != 0 && TcSymbolKind(kc_tc_symbol(imported_symbol, 0)) == TcSymbolKind.Procedure {
                for proc_index in 0..kc_tc_symbol(imported_symbol, 7) {
                    target := kc_sp_item(6, imported_symbol, proc_index)
                    if kc_tc_proc(target, 3) != 0 {
                        targets.push(target)
                    }
                }
            }
        }
    }
}

// DB selectors become typed column values; no source text or stack addresses escape.
struct DbsColumn {
    expression, value: int
}

struct DbsPredicate {
    expression, yes, no: int
}

@safe extern fun kc_ds_statement(statement, field, index: int) -> int

@safe extern fun kc_ds_parameter(procedure, index: int) -> int

@safe extern fun kc_ds_generic(type: int) -> bool

@safe extern fun kc_ds_argument(expression, index, value: int)

@safe extern fun kc_ds_name(expression, name: int)

@safe extern fun kc_ds_static(expression: int)

@safe extern fun kc_ds_full_alias(expression: int)

fun dbs_numeric(name: &string) -> bool = name == "sum" || name == "avg" || name == "min" || name == "max"

fun dbs_column(expression, receiver, parameter: int, name: &string, predicate: bool, yes, no: int) -> DbsColumn {
    field := expression
    value := 0
    operation := 0
    variable := tr_text(kc_tr_constraint(parameter, 1))
    if predicate && tc_expr_kind(field) == ExprKind.Binary {
        switch LexKind(kc_tc_expr(field, 1)) {
        case LexKind.Eq:
            operation = 0
        case LexKind.Ne:
            operation = 1
        case LexKind.Lt:
            operation = 2
        case LexKind.Le:
            operation = 3
        case LexKind.Gt:
            operation = 4
        case LexKind.Ge:
            operation = 5
        default:
            tc_error(field, (kc_english() ? "std:db expects a field comparison, &&, || or !" : "std:db: нужно сравнение поля со значением, &&, || или !"))
            return DbsColumn{}
        }
        value = kc_tc_expr(field, 4)
        field = kc_tc_expr(field, 3)
        if tc_constant_mentions(value, {parameter}) {
            tc_error(value, (kc_english() ? "std:db: the right side of a comparison must be independent of the row" : "std:db: правая часть сравнения не должна зависеть от строки"))
            return DbsColumn{}
        }
    } else if predicate {
        negate := tc_expr_kind(field) == ExprKind.Unary && LexKind(kc_tc_expr(field, 1)) == LexKind.Bang
        if negate {
            field = kc_tc_expr(field, 3)
        }
        value = ast_like(ExprKind.Boolean, field)
        kc_tc_expr_set(value, 31, negate ? 0 : 1)
    }
    left := kc_tc_expr(field, 3)
    if tc_expr_kind(field) != ExprKind.Field || left == 0 || tc_expr_kind(left) != ExprKind.Ident || tc_text(0, left) != variable {
        tc_error(field, (kc_english() ? "std:db: expected field access, as in {variable} -> {variable}.id" : "std:db: ожидается обращение к полю, например {variable} -> {variable}.id"))
        return DbsColumn{}
    }
    row := kc_gu_type(receiver, 1, 0)
    column_name := tc_text(0, field)
    index := 0
    for index < kc_tc_type(row, 23) && tc_text(15, row, index) != column_name {
        index += 1
    }
    if index == kc_tc_type(row, 23) {
        tc_error(field, (kc_english() ? "std:db: {tc_name(row)} has no column {column_name}" : "std:db: у {tc_name(row)} нет колонки {column_name}"))
        return DbsColumn{}
    }
    column_type := kc_tc_field(row, index, 0)
    tc_public(field, kc_tc_type(row, 24), kc_tc_field(row, index, 1) != 0, tc_text(15, row, index), (kc_english() ? "pub field: type" : "pub поле: тип"))
    if dbs_numeric(name) && column_type != builtins.int_id && column_type != builtins.f64_id {
        tc_error(field, (kc_english() ? "std:db: .{name} requires a numeric column" : "std:db: .{name} требует числовую колонку"))
        return DbsColumn{}
    }
    symbol := kc_tc_name(0, tc_native_text("Column"), kc_tc_package_scope(kc_tc_type(receiver, 24)), 0)
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Type || !kc_ds_generic(kc_tc_symbol(symbol, 1)) {
        tc_error(field, (kc_english() ? "std:db: missing Column[T, V] declaration" : "std:db: нет описания Column[T, V]"))
        return DbsColumn{}
    }
    arguments := kc_tr_types_new()
    kc_tr_types_push(arguments, row)
    kc_tr_types_push(arguments, column_type)
    literal := ast_like(ExprKind.Literal, field)
    kc_ds_static(literal)
    kc_tc_expr_set(literal, 2, kc_typecheck_instantiate_struct(kc_tc_symbol(symbol, 1), arguments, field))
    empty := tc_native_text("")
    kc_ga_push_named(literal, ast_integer(ast_expression_at(field), index), empty)
    kc_ga_push_named(literal, ast_integer(ast_expression_at(field), operation), empty)
    kc_ga_push_named(literal, ast_integer(ast_expression_at(field), yes), empty)
    kc_ga_push_named(literal, ast_integer(ast_expression_at(field), no), empty)
    kc_ds_full_alias(literal)
    return DbsColumn{expression: literal, value: value}
}

// -1 succeeds and -2 rejects; positive continuations keep grouping and laziness.
fun dbs_predicates(expression: int, terms: *list[DbsPredicate]) {
    start := terms.len
    kind := tc_expr_kind(expression)
    operation := LexKind(kc_tc_expr(expression, 1))
    if kind == ExprKind.Unary && operation == LexKind.Bang {
        dbs_predicates(kc_tc_expr(expression, 3), *terms)
        for index in start..terms.len {
            if terms[index].yes < 0 {
                terms[index].yes = terms[index].yes == -1 ? -2 : -1
            }
            if terms[index].no < 0 {
                terms[index].no = terms[index].no == -1 ? -2 : -1
            }
        }
    } else if kind == ExprKind.Binary && (operation == LexKind.AndAnd || operation == LexKind.OrOr) {
        dbs_predicates(kc_tc_expr(expression, 3), *terms)
        right := terms.len
        dbs_predicates(kc_tc_expr(expression, 4), *terms)
        terminal := operation == LexKind.AndAnd ? -1 : -2
        for index in start..right {
            // Negation may put either terminal on either comparison edge.
            if terms[index].yes == terminal {
                terms[index].yes = right
            }
            if terms[index].no == terminal {
                terms[index].no = right
            }
        }
    } else {
        terms.push(DbsPredicate{expression: expression, yes: -1, no: -2})
    }
}

export fun kc_db_selector(expression, receiver, native_name: int) -> bool {
    if (!tc_generic_db_type(receiver, "Table") && !tc_generic_db_type(receiver, "Query")) || kc_tc_expr(expression, 12) != 1 || !tc_is_arrow(kc_tc_item(0, expression, 0)) {
        return true
    }
    name := tr_text(native_name)
    predicate := name == "where" || name == "any"
    if !predicate && !dbs_numeric(&name) && name != "order_by" && name != "order_by_desc" && name != "select" && name != "group_by" && name != "index" && name != "unique" {
        return true
    }
    argument := kc_tc_item(0, expression, 0)
    procedure := kc_tc_expr(argument, 7)
    body := kc_tc_proc(procedure, 17)
    returned := kc_ds_statement(body, 1, 0) == 1 ? kc_ds_statement(body, 2, 0) : 0
    if kc_tc_proc(procedure, 6) != 1 || returned == 0 || StmtKind(kc_ds_statement(returned, 0, 0)) != StmtKind.Return || kc_ds_statement(returned, 3, 0) != 1 || tc_text(18, expression, 0).len != 0 {
        tc_error(argument, (kc_english() ? "std:db: .{name} expects an arrow with one parameter and one expression" : "std:db: .{name} ожидает стрелку с одним параметром и одним выражением"))
        return false
    }
    field := kc_ds_statement(returned, 4, 0)
    parameter := kc_ds_parameter(procedure, 0)
    kind := tc_expr_kind(field)
    operation := LexKind(kc_tc_expr(field, 1))
    if predicate && ((kind == ExprKind.Binary && (operation == LexKind.AndAnd || operation == LexKind.OrOr)) || (kind == ExprKind.Unary && operation == LexKind.Bang)) {
        leaves: list[DbsPredicate]
        dbs_predicates(field, *leaves)
        condition := kc_tc_name(0, tc_native_text("Condition"), kc_tc_package_scope(kc_tc_type(receiver, 24)), 0)
        terms := ast_like(ExprKind.Literal, argument)
        kc_tc_expr_set(terms, 2, ti_type(TcTypeKind.List, kc_tc_symbol(condition, 1)))
        empty := tc_native_text("")
        for index in 0..leaves.len {
            leaf := leaves[index]
            yes := leaf.yes == -1 ? leaves.len - index : leaf.yes == -2 ? 0 : leaf.yes - index
            no := leaf.no == -1 ? leaves.len - index : leaf.no == -2 ? 0 : leaf.no - index
            column := dbs_column(leaf.expression, receiver, parameter, &name, true, yes, no)
            if column.expression == 0 {
                return false
            }
            call := ast_like(ExprKind.Call, leaf.expression)
            member := ast_like(ExprKind.Field, call)
            kc_tc_expr_set(call, 3, member)
            kc_tc_expr_set(member, 3, column.expression)
            kc_ds_name(member, tc_native_text("condition"))
            kc_ga_push_named(call, column.value, empty)
            kc_ga_push_named(terms, call, empty)
        }
        kc_ds_argument(expression, 0, terms)
        kc_ds_name(kc_tc_expr(expression, 3), tc_native_text(name == "any" ? "any_terms" : "where_terms"))
        return true
    }
    column := dbs_column(field, receiver, parameter, &name, predicate, 1, 0)
    if column.expression == 0 {
        return false
    }
    kc_ds_argument(expression, 0, column.expression)
    if column.value != 0 {
        kc_ga_push_named(expression, column.value, tc_native_text(""))
    }
    return true
}

