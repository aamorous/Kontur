fun vf_walk_list(context: *VrBody, statements: int) {
    for index in 0..kc_ob_count(statements) {
        vf_walk(*context, kc_ob_item(0, statements, index))
    }
}

fun vf_walk(context: *VrBody, statement: int) {
    if statement == 0 {
        return
    }
    kind := StmtKind(kc_sc_statement(statement, 0))
    switch kind {
    case StmtKind.Variable:
        node := kc_vf_statement_type(statement)
        arena_value := kc_ob_read(4, statement, 4)
        count := kc_ob_read(4, statement, 1)
        names := kc_ob_read(4, statement, 0)
        for index in 0..names {
            name := kc_ob_item(1, statement, index)
            if arena_value != 0 && kc_view_is_string_node(node) {
                vf_local_add(*context, name, arena_value, -1, arena_value)
                continue
            }
            if kc_sc_statement(statement, 7) != 0 {
                value := index < count ? kc_ob_item(2, statement, index) : ast_expression(ExprKind.Literal, kc_sc_position(1, statement))
                vf_local_add(*context, name, value)
                continue
            }
            if node == 0 && count == 1 && names > 1 && vf_borrowed_part(*context, kc_ob_item(2, statement, 0), index) {
                vf_local_add(*context, name, kc_ob_item(2, statement, 0), index)
                continue
            }
            own := (node != 0 && kc_view_is_string_node(node)) || count != names
            value := own || index >= count ? 0 : kc_ob_item(2, statement, index)
            if node != 0 && !kc_view_is_string_node(node) && count == 0 {
                continue
            }
            vf_local_add(*context, name, value)
        }
    case StmtKind.Assign:
        count := kc_ob_read(4, statement, 1)
        left_count := kc_ob_read(4, statement, 2)
        assign := LexKind(kc_sc_statement(statement, 30)) == LexKind.Assign
        for index in 0..left_count {
            left := kc_ob_item(3, statement, index)
            if tc_expr_kind(left) != ExprKind.Ident || tc_text(1, left).len != 0 {
                continue
            }
            name := kc_vn_expr_text(left, 0)
            local := vf_local(context, name)
            memory := local < 0 ? 0 : context.locals[local].arena
            if memory == 0 && assign && count == 1 && left_count > 1 && vf_borrowed_part(*context, kc_ob_item(2, statement, 0), index) {
                vf_local_add(*context, name, kc_ob_item(2, statement, 0), index)
            } else {
                value := memory != 0 ? memory : (assign && count == left_count ? kc_ob_item(2, statement, index) : 0)
                vf_local_add(*context, name, value)
            }
        }
    case StmtKind.Return:
        context.returns.push(statement)
    case StmtKind.Range:
        name := kc_ob_read(4, statement, 6)
        if name != 0 {
            vf_local_add(*context, name, kc_sc_statement(statement, 6) != 0 ? 0 : kc_ob_read(4, statement, 3))
        }
        key := kc_ob_read(4, statement, 7)
        if key != 0 {
            vf_local_add(*context, key, 0)
        }
        vf_walk(*context, kc_sc_statement(statement, 2))
    case StmtKind.If:
        name := kc_ob_read(4, statement, 5)
        if name != 0 {
            expression := kc_sc_statement(statement, 1)
            borrowed := kc_sc_statement(statement, 7) != 0 || kc_sc_statement(statement, 6) != 0 || vf_borrowed_value(*context, expression)
            vf_local_add(*context, name, borrowed ? expression : 0)
        }
        vf_walk(*context, kc_sc_statement(statement, 3))
        vf_walk(*context, kc_sc_statement(statement, 4))
    case StmtKind.Switch, StmtKind.Select:
        name := kc_ob_read(4, statement, 5)
        if name != 0 {
            vf_local_add(*context, name, 0)
        }
        for index in 0..kc_sc_statement(statement, 19) {
            clause := kc_sc_item(2, statement, index)
            binding := kc_ob_read(5, clause, 0)
            if binding != 0 {
                vf_local_add(*context, binding, 0)
            }
            vf_walk_list(*context, kc_ob_list(1, clause))
        }
    default:
        vf_walk_list(*context, kc_ob_list(0, statement))
        vf_walk(*context, kc_sc_statement(statement, 3))
        vf_walk(*context, kc_sc_statement(statement, 4))
        vf_walk(*context, kc_sc_statement(statement, 2))
    }
}

