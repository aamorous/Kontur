// Shared views of checked syntax. Nodes live in the compiler arena.
// Keep decisions about types, operators and ownership in the language.
fun ast_symbol_kind(symbol: int) -> TcSymbolKind = TcSymbolKind(kc_tc_symbol(symbol, 0))

export fun kc_symbol_limit() -> int = int(TcSymbolKind.Package)

fun ast_symbol(kind: TcSymbolKind, name, position: int, type_id: int = 0) -> int = kc_sp_new_symbol(int(kind), name, position, type_id, kind == TcSymbolKind.Variable)

fun ast_variable(name, position: int, type_id: int = 0) -> int = ast_symbol(TcSymbolKind.Variable, name, position, type_id)

fun ast_storage(symbol: int) -> bool {
    if symbol == 0 {
        return false
    }
    kind := ast_symbol_kind(symbol)
    return kind == TcSymbolKind.Variable || kind == TcSymbolKind.Parameter || kind == TcSymbolKind.Global
}

fun ast_parameter_mode(procedure, index: int) -> ParameterMode = ParameterMode(kc_tc_parameter(procedure, index, 1))

fun ast_parameter_symbol(procedure, index: int) -> int = kc_tc_item(4, procedure, index)

fun ast_argument(expression, index: int) -> int = kc_tc_item(0, expression, index)

fun ast_full_argument(expression, index: int) -> int = kc_tc_item(1, expression, index)

fun ast_symbol_at(symbol: int) -> int = kc_tc_symbol(symbol, 35)

fun ast_alias_root(symbol: int) -> int = kc_tc_symbol(symbol, 30) != 0 ? kc_tc_symbol(symbol, 36) : 0

fun ast_expression_at(expression: int) -> int = kc_tc_expr(expression, 54)

fun ast_address_of(node: int) -> bool = tc_expr_kind(node) == ExprKind.Unary && LexKind(kc_tc_expr(node, 1)) == LexKind.Amp

fun ast_statement_kind(node: int) -> StmtKind = StmtKind(kc_sc_statement(node, 0))

fun ast_expression(kind: ExprKind, position: int, type_id: int = 0) -> int = kc_cv_new_expression(int(kind), type_id, position)

fun ast_parameter_at(procedure, index: int) -> int = kc_ob_parameter(procedure, index, 1)

fun ast_like(kind: ExprKind, origin: int, type_id: int = 0) -> int = ast_expression(kind, ast_expression_at(origin), type_id)

fun ast_integer(position, value: int) -> int {
    literal := ast_expression(ExprKind.Integer, position, builtins.int_id)
    kc_tc_expr_set(literal, 17, value)
    return literal
}

fun ast_field(origin, left, field, name, type_id: int) -> int {
    node := ast_like(ExprKind.Field, origin, type_id)
    kc_tc_expr_set(node, 3, left)
    kc_tc_expr_set(node, 26, field)
    kc_tc_expr_set(node, 60, name)
    return node
}

fun ast_statement(statement, index: int) -> int = kc_sc_item(1, statement, index)

fun ast_result(statement, index: int) -> int = kc_sc_item(0, statement, index)

fun ast_binding(statement, index: int) -> int = kc_sc_item(9, statement, index)

fun ast_target(statement, index: int) -> int = kc_sc_item(10, statement, index)

fun ast_value(statement, index: int) -> int = kc_sc_item(11, statement, index)

fun ast_case(statement, index: int) -> int = kc_sc_item(2, statement, index)

fun ast_case_statement(clause, index: int) -> int = kc_sc_item(4, clause, index)
