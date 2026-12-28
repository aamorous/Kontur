@safe extern fun kc_rl_read(kind, node, field: int) -> int

@safe extern fun kc_rl_write(kind, node, field, value: int)

fun rl_shadowed(locals: &list[int], name, position: int) -> bool {
    index := locals.len
    for index > 0 {
        index -= 1
        if kc_bf_text_equal(locals[index], name) {
            return true
        }
    }
    return tc_lookup_name(name, kc_vs_read(4, position, 0), false) != 0
}

fun rl_builtin(expression: int, locals: &list[int], name: &string) -> bool {
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Call {
        return false
    }
    left := kc_tc_expr(expression, 3)
    if left == 0 || tc_expr_kind(left) != ExprKind.Ident || tc_text(1, left).len != 0 || tc_text(0, left) != name {
        return false
    }
    return !rl_shadowed(locals, kc_vn_expr_text(left, 0), kc_sc_position(0, left))
}

fun rl_expression(expression: int, locals: &list[int]) {
    if expression == 0 || tc_expr_kind(expression) == ExprKind.Procedure {
        return
    }
    if kc_rl_read(2, expression, 0) != 0 {
        left := kc_tc_expr(expression, 3)
        if rl_shadowed(locals, kc_vn_expr_text(left, 0), kc_sc_position(0, left)) {
            fallback := kc_rl_read(2, expression, 1)
            if fallback != 0 {
                kc_vm_expr_copy(expression, fallback)
            }
        } else {
            kc_rl_write(2, expression, 1, 0)
        }
    }
    rl_expression(kc_tc_expr(expression, 3), locals)
    rl_expression(kc_tc_expr(expression, 4), locals)
    rl_expression(kc_tc_expr(expression, 5), locals)
    for index in 0..kc_tc_expr(expression, 12) {
        rl_expression(kc_tc_item(0, expression, index), locals)
    }
    rl_statement(kc_tc_expr(expression, 16), locals)
}

fun rl_list(statements: int, locals: *list[int]) {
    for index in 0..kc_ob_count(statements) {
        statement := kc_ob_item(0, statements, index)
        rl_statement(statement, locals)
        if StmtKind(kc_sc_statement(statement, 0)) == StmtKind.Variable {
            for name in 0..kc_ob_read(4, statement, 0) {
                locals.push(kc_ob_item(1, statement, name))
            }
        }
    }
}

fun rl_return(statement, syntax: int) {
    kc_sc_statement_set(statement, 0, int(StmtKind.Return))
    kc_rl_write(3, statement, 0, syntax)
    kc_sc_append_expression(statement, 0, kc_sc_statement(statement, 1))
    kc_sc_statement_set(statement, 1, 0)
}

fun rl_statement(statement: int, locals: &list[int]) {
    if statement == 0 {
        return
    }
    migrating := migrating_returns
    expression := kc_sc_statement(statement, 1)
    if migrating && StmtKind(kc_sc_statement(statement, 0)) == StmtKind.Expression && expression != 0 && tc_expr_kind(expression) == ExprKind.Ident && tc_text(1, expression).len == 0 {
        name := tc_text(0, expression)
        if (name == "ok" || name == "fail") && !rl_shadowed(locals, kc_vn_expr_text(expression, 0), kc_sc_position(0, expression)) {
            call := ast_call(ast_expression_at(expression), expression)
            kc_sc_statement_set(statement, 1, call)
        }
    }
    expression = kc_sc_statement(statement, 1)
    if migrating && StmtKind(kc_sc_statement(statement, 0)) == StmtKind.Expression && (rl_builtin(expression, locals, "ok") || rl_builtin(expression, locals, "fail")) {
        rl_return(statement, 2)
    }
    rl_expression(kc_sc_statement(statement, 1), locals)
    rl_expression(kc_ob_read(4, statement, 3), locals)
    rl_expression(kc_ob_read(4, statement, 4), locals)
    for index in 0..kc_ob_read(4, statement, 1) {
        rl_expression(kc_ob_item(2, statement, index), locals)
    }
    for index in 0..kc_ob_read(4, statement, 2) {
        rl_expression(kc_ob_item(3, statement, index), locals)
    }
    for index in 0..kc_sc_statement(statement, 9) {
        rl_expression(kc_sc_item(0, statement, index), locals)
    }
    inner := locals.clone()
    rl_list(kc_ob_list(0, statement), *inner)
    inner = locals.clone()
    binding := kc_ob_read(4, statement, 5)
    if binding != 0 && tc_text(11, binding).len != 0 {
        inner.push(binding)
    }
    if StmtKind(kc_sc_statement(statement, 0)) == StmtKind.Range {
        key := kc_ob_read(4, statement, 7)
        value := kc_ob_read(4, statement, 6)
        if key != 0 {
            inner.push(key)
        }
        if value != 0 {
            inner.push(value)
        }
    }
    rl_statement(kc_sc_statement(statement, 3), &inner)
    rl_statement(kc_sc_statement(statement, 2), &inner)
    for index in 0..kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        branch := inner.clone()
        clause_binding := kc_ob_read(5, clause, 0)
        if clause_binding != 0 && tc_text(11, clause_binding).len != 0 {
            branch.push(clause_binding)
        }
        for value in 0..kc_sc_count(1, clause) {
            rl_expression(kc_sc_item(3, clause, value), locals)
        }
        rl_expression(kc_ob_read(5, clause, 1), locals)
        rl_list(kc_ob_list(1, clause), *branch)
    }
    rl_statement(kc_sc_statement(statement, 4), locals)
}

// The migration parser accepts the old trailing expression in value functions.
// A result type uses its own prefix grammar during parsing.
migrating_returns: bool

fun rl_returns_value(procedure: int, parsing: bool) -> bool {
    count := kc_ob_read(2, procedure, 8)
    if count != 1 {
        return count > 0
    }
    result := kc_ob_item(4, procedure, 0)
    if tc_text(11, kc_vn_node(result, 2)).len != 0 {
        return true
    }
    name := vn_name(result)
    return name != "void" && (!parsing || name != "or")
}

fun kc_lower_procedure_returns(procedure: int) {
    body := kc_tc_proc(procedure, 17)
    if kc_rl_read(1, procedure, 0) != 0 || body == 0 || kc_tc_proc(procedure, 5) != 0 {
        return
    }
    kc_rl_write(1, procedure, 0, 1)
    saved_pkg := tc_context(12)
    saved_global := tc_context(20)
    saved_scope := tc_context(19)
    saved_file := tc_context(18)
    pkg := kc_tc_proc(procedure, 4)
    scope := kc_sp_package(pkg, 4)
    tc_set_context(12, pkg)
    tc_set_context(18, -1)
    tc_set_context(20, scope)
    tc_set_context(19, scope)
    locals: list[int]
    for index in 0..kc_tc_proc(procedure, 6) {
        locals.push(kc_ob_parameter(procedure, index, 0))
    }
    rl_list(kc_ob_list(0, body), *locals)
    count := kc_sc_statement(body, 18)
    if migrating_returns && count != 0 && rl_returns_value(procedure, false) {
        last := kc_sc_item(1, body, count - 1)
        if StmtKind(kc_sc_statement(last, 0)) == StmtKind.Expression && !rl_builtin(kc_sc_statement(last, 1), &locals, "panic") {
            rl_return(last, 3)
        }
    }
    tc_set_context(12, saved_pkg)
    tc_set_context(20, saved_global)
    tc_set_context(19, saved_scope)
    tc_set_context(18, saved_file)
}

