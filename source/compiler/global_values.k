// Walking initializers is recursive. Each initializer has its own name and
// temporary scopes, even when it is reached while checking a function body.
file gv_stack: list[int]

@safe extern fun kc_gv_read(value, field: int) -> int

@safe extern fun kc_gv_begin(value, initializer: int)

@safe extern fun kc_gv_finish(value: int, runtime, bound_array: bool)

fun gv_cycle(value, symbol, position: int) {
    chain: string
    inside := false
    for item in &gv_stack {
        inside = inside || item == value
        if inside {
            chain.push(tc_text(4, kc_gv_read(item, 1)))
            chain.push(" → ")
        }
    }
    chain.push(tc_text(4, symbol))
    sp_error(position, (kc_english() ? "cyclic initializer dependency: {chain}" : "циклическая зависимость начальных значений: {chain}"))
    if kc_tc_symbol(symbol, 1) == 0 {
        kc_tc_symbol_set(symbol, 1, builtins.int_id)
    }
}

fun gv_check(value: int) {
    state := kc_gv_read(value, 0)
    if state == 2 {
        return
    }
    symbol := kc_gv_read(value, 1)
    position := kc_ob_read(3, symbol, 5)
    if state == 1 {
        gv_cycle(value, symbol, position)
        return
    }
    gv_stack.push(value)
    owner := kc_tc_symbol(symbol, 19)
    saved := tc_generic_enter(owner)
    statement, procedure, temps := sc_context(0), ob_context(8), tc_context(17)
    tc_set_context(18, kc_tc_symbol(symbol, 21))
    ob_set(8, 0)
    tc_set_context(17, 0)
    initializer := kc_sc_new_statement(int(StmtKind.Expression), kc_gv_read(value, 8))
    kc_sc_statement_set(initializer, 1, kc_gv_read(value, 9))
    kc_gv_begin(value, initializer)
    sc_set_context(0, initializer)
    defer {
        tc_generic_restore(saved)
        sc_set_context(0, statement)
        ob_set(8, procedure)
        tc_set_context(17, temps)
        _ = gv_stack.pop()
    }

    declared := kc_gv_read(value, 2)
    type_id := 0
    if declared != 0 {
        type_id = kc_typecheck_resolve_type(declared)
        kc_tc_symbol_set(symbol, 1, type_id)
    }
    constant := TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant
    expression := kc_tc_symbol(symbol, 20)
    runtime := false
    if expression != 0 {
        before := kc_error_count()
        inferred := kc_typecheck_expr(expression, type_id)
        if type_id == 0 {
            type_id = inferred
        } else {
            tc_expect_assignable(expression, type_id)
        }
        runtime = !tc_is_constant(expression)
        if constant && !runtime && kc_error_count() == before && inferred == type_id &&
        (tc_numeric(type_id) || type_id == builtins.bool_id) && (tc_expr_kind(expression) == ExprKind.Binary || tc_expr_kind(expression) == ExprKind.Unary) {
            // Keep the source tree for references and diagnostics. Reuse one
            // checked literal both in later expressions and in the C macro.
            literal := ce_materialize(expression, false)
            exact := literal != 0
            if !exact && tc_integer(type_id) && ce_value_type(type_id) {
                // Release arithmetic may wrap. Array bounds and generic
                // arguments must still check the original computation.
                literal = ce_materialize(expression, true)
            }
            if literal != 0 || kc_error_count() != before {
                ce_initializers[symbol] = CeInitializer{literal: literal, exact: exact}
            }
        }
        if constant && runtime && kc_error_count() == before {
            literal := ce_materialize(expression, true)
            if literal != 0 {
                kc_call_replace(expression, literal)
                runtime = false
            } else if kc_error_count() == before {
                tc_error(expression, (kc_english() ? "a constant requires a constant expression" : "константа задаётся только постоянным выражением"))
            }
        }
    }
    if type_id == 0 {
        type_id = builtins.int_id
    }
    binding := kc_sp_package(owner, 1) != 0
    if type_id == builtins.void_id {
        sp_error(position, (kc_english() ? "initializer {tc_text(4, symbol)} has no value" : "у инициализатора {tc_text(4, symbol)} нет значения"))
    }
    if expression == 0 && !binding {
        kc_vm_require_empty(type_id, position, tc_native_text((kc_english() ? "initial value of variable {tc_text(4, symbol)}" : "начальное значение переменной {tc_text(4, symbol)}")))
    }
    // A constant string refers to static data and owns no allocation.
    if constant && type_id == builtins.string_id {
        type_id = builtins.text_view
    }
    if constant && kc_tc_type(type_id, 12) != 0 {
        sp_error(position, (kc_english() ? "a constant cannot own memory ({tc_name(type_id)}). Use a global variable" : "константа не может владеть памятью ({tc_name(type_id)}): используйте глобальную переменную"))
    }
    kc_tc_symbol_set(symbol, 1, type_id)
    if kc_tc_symbol(symbol, 22) == 0 && !binding && ts_file_type(type_id) != 0 {
        ts_exposed_type(type_id, position, tc_text(4, symbol))
    }
    kc_gv_finish(value, runtime, binding && tc_kind(type_id) == TcTypeKind.Array)
}

