@safe extern fun kc_vs_read(kind, node, field: int) -> int

@safe extern fun kc_vs_item(kind, node, index: int) -> int

@safe extern fun kc_vs_symbol_set(symbol, field, value: int)

@safe extern fun kc_vs_escape(statement: int)

fun vs_next_order() -> int {
    loan_tables[loan_frame].order += 1
    return loan_tables[loan_frame].order
}

fun vs_direct_origin(value, part: int) -> int {
    snapshot := loan_tables[loan_frame].origins.take()
    origin := vc_origin(value, part)
    loan_tables[loan_frame].origins = snapshot.take()
    return origin
}

fun vs_register(symbol, origin: int) {
    loan_tables[loan_frame].origins[symbol] = origin
    loan_tables[loan_frame].symbols.push(symbol)
}

fun kc_borrow_call_argument(expression: int) -> int {
    type_id := kc_tc_expr(expression, 2)
    if expression == 0 || type_id == 0 {
        return 0
    }
    origin := vc_origin(expression)
    if kc_vc_read(2, origin, 0) == 0 {
        return 0
    }
    name := tc_native_text((kc_english() ? "argument {expression_source_text(expression)}" : "аргумент {expression_source_text(expression)}"))
    held := ast_variable(name, ast_expression_at(expression))
    kc_sc_symbol_set(held, 0, type_id)
    kc_vs_symbol_set(held, 0, 1)
    kc_vs_symbol_set(held, 1, expression)
    kc_vs_symbol_set(held, 2, 1)
    kc_sc_symbol_set(held, 2, kc_sc_context(10, 0, false))
    kc_sc_symbol_loops(held)
    stored := kc_vc_new_origin()
    kc_merge_origin(stored, origin)
    vs_register(held, stored)
    direct := vs_direct_origin(expression, -1)
    borrow_define(held, direct, kc_sc_context(0, 0, false), true)
    return held
}

fun kc_borrow_global_argument(expression: int) -> int {
    if expression == 0 || !kc_shares_memory(kc_tc_expr(expression, 2)) {
        return 0
    }
    origin := vc_origin(expression)
    for index in 0..kc_vc_read(2, origin, 0) {
        root := kc_ep_read(0, kc_vc_item(2, origin, index), 0)
        if TcSymbolKind(kc_tc_symbol(root, 0)) == TcSymbolKind.Global {
            return kc_borrow_call_argument(expression)
        }
    }
    return 0
}

fun kc_borrow_address_argument(expression: int) -> int {
    if expression == 0 {
        return 0
    }
    path := vc_place(expression)
    if path == 0 || kc_ep_read(0, path, 1) == 0 {
        return 0
    }
    indirect := false
    for index in 0..kc_ep_read(0, path, 1) {
        part := kc_ep_item(0, path, index)
        if kc_bf_text_equal(part, kc_vc_part(0)) || kc_bf_text_equal(part, kc_vc_part(1)) {
            indirect = true
        }
    }
    if !indirect {
        return 0
    }
    loan := kc_borrow_call_argument(expression)
    if loan != 0 {
        return loan
    }
    root := kc_ep_read(0, path, 0)
    base := ast_like(ExprKind.Ident, expression, kc_tc_symbol(root, 1))
    kc_tc_expr_set(base, 8, root)
    kc_tc_expr_set(base, 60, kc_tc_symbol(root, 37))
    kc_tc_expr_set(base, 63, kc_sc_position(4, expression))
    return kc_borrow_call_argument(base)
}

fun kc_view_stored_part(symbol, value, part: int) {
    if symbol == 0 || tc_text(4, symbol) == "_" {
        return
    }
    type_id := kc_tc_symbol(symbol, 1)
    if !kc_contains_view(type_id) && kc_vs_read(1, symbol, 0) == 0 && kc_vs_read(1, symbol, 1) == 0 && kc_tc_symbol(symbol, 3) == 0 {
        return
    }
    origin := vc_origin(value, part)
    value_type := kc_tc_expr(value, 2)
    if kc_tc_type(value_type, 12) != 0 && !tc_place(value) && !kc_contains_view(value_type) && tc_expr_kind(value) != ExprKind.String && kc_vc_read(0, symbol, 2) == 0 && kc_tc_expr(value, 45) == 0 && kc_tc_expr(value, 44) == 0 {
        vc_dies(origin, value)
    }
    name := tc_text(4, symbol)
    if kc_vc_read(2, origin, 1) != 0 {
        if tc_kind(type_id) == TcTypeKind.Struct {
            tc_error(value, (kc_english() ? "{name} would borrow a string released at the end of this statement. {tc_text(11, kc_copy_hint(symbol))}" : "{name} смотрел бы в строку, которая освободится в конце строки; {tc_text(11, kc_copy_hint(symbol))}"))
        } else if type_id == builtins.text_view {
            tc_error(value, (kc_english() ? "{name} would borrow a value released at the end of this statement. Copy it with {tc_text(11, kc_clone_source(value))}.clone()" : "{name} смотрел бы на значение, которое освободится в конце строки; своя копия — {tc_text(11, kc_clone_source(value))}.clone()"))
        } else {
            tc_error(value, (kc_english() ? "{name} would borrow a value released at the end of this statement. Keep an owned copy with {tc_text(11, kc_copy_hint(symbol))}" : "{name} смотрел бы на значение, которое освободится в конце строки; оставьте его у себя: {tc_text(11, kc_copy_hint(symbol))} (своя копия)"))
        }
        if kc_vc_origin_of(symbol) == 0 {
            vs_register(symbol, kc_vc_new_origin())
        }
        return
    }
    if TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global {
        if kc_vc_read(2, origin, 0) > 0 {
            tc_error(value, (kc_english() ? "global {name} can only borrow a literal. Other strings would expire too soon" : "в глобальную {name} — только литерал: другая строка освободится раньше"))
        }
        return
    }
    for index in 0..kc_vc_read(2, origin, 0) {
        path := kc_vc_item(2, origin, index)
        root := kc_ep_read(0, path, 0)
        if TcSymbolKind(kc_tc_symbol(root, 0)) != TcSymbolKind.Variable || kc_vs_read(1, root, 2) <= kc_vs_read(1, symbol, 2) {
            continue
        }
        path_name := borrow_path_text(path)
        if tc_kind(type_id) == TcTypeKind.Struct {
            tc_error(value, (kc_english() ? "{name} outlives the string {path_name} it borrows. Declare {name} in the same scope as {path_name}" : "{name} живёт дольше, чем {path_name}, в которую он смотрит (она освободится раньше); объявите {name} там же, где {path_name}"))
        } else if type_id == builtins.text_view {
            tc_error(value, (kc_english() ? "{name} outlives the value {path_name} it borrows. Copy it with {tc_text(11, kc_clone_source(value))}.clone()" : "{name} живёт дольше, чем {path_name}, на которую он смотрит (она освободится раньше); своя копия — {tc_text(11, kc_clone_source(value))}.clone()"))
        } else {
            tc_error(value, (kc_english() ? "{name} outlives the value {path_name} it borrows. Keep a copy with {tc_text(11, kc_copy_hint(symbol))}" : "{name} живёт дольше, чем {path_name}, на которую он смотрит (она освободится раньше); оставьте копию: {tc_text(11, kc_copy_hint(symbol))}"))
        }
    }
    for index in 0..kc_vc_read(2, origin, 0) {
        if kc_ep_read(0, kc_vc_item(2, origin, index), 0) != loan_temp {
            continue
        }
        for loop_index in kc_vs_read(1, symbol, 3)..kc_sc_context(4, 0, false) {
            statement := kc_vc_item(4, 0, loop_index)
            if statement != 0 {
                kc_vs_escape(statement)
            }
        }
    }
    direct := vs_direct_origin(value, part)
    statement := kc_sc_context(0, 0, false)
    whole := true
    if statement != 0 && ast_statement_kind(statement) == StmtKind.Assign {
        whole = false
        for index in 0..kc_sc_statement(statement, 36) {
            left := kc_vs_item(2, statement, index)
            if tc_expr_kind(left) == ExprKind.Ident && kc_tc_expr(left, 8) == symbol {
                whole = true
            }
        }
    }
    borrow_define(symbol, direct, statement, whole)
    if kc_vs_read(1, symbol, 4) == 0 {
        kc_vs_symbol_set(symbol, 1, value)
    }
    if kc_tc_expr(value, 47) != 0 {
        borrow_record_span(symbol, ast_expression_at(kc_expr_first(value)), kc_vs_read(3, value, 0))
    }
    current := kc_vc_origin_of(symbol)
    if current == 0 {
        current = kc_vc_new_origin()
        vs_register(symbol, current)
    }
    kc_merge_origin(current, origin)
}

fun kc_view_used(symbol, position: int) {
    if symbol == 0 || (!kc_contains_view(kc_tc_symbol(symbol, 1)) && kc_vs_read(1, symbol, 0) == 0 && kc_vs_read(1, symbol, 1) == 0 && kc_tc_symbol(symbol, 3) == 0) {
        return
    }
    at := position
    deferred := kc_sc_context(1, 0, false) != 0 ? kc_sc_context(7, 0, false) : 0
    if deferred != 0 {
        block := kc_sc_defer(deferred, 1)
        if block != 0 && kc_ep_read(15, block, 0) != 0 {
            at = kc_ep_read(15, block, 1)
        }
    }
    if kc_vc_read(0, symbol, 0) != 0 && kc_vs_read(1, symbol, 1) == 0 && kc_tc_symbol(symbol, 3) == 0 {
        root := kc_ep_read(0, kc_vc_read(0, symbol, 1), 0)
        if kc_vc_origin_of(root) != 0 {
            borrow_use(root, at, deferred)
        }
        return
    }
    if kc_vc_origin_of(symbol) == 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Variable {
        return
    }
    borrow_use(symbol, at, deferred)
}

fun vs_same_position(first, second: int) -> bool {
    return kc_vs_read(4, first, 0) == kc_vs_read(4, second, 0) && kc_vs_read(4, first, 1) == kc_vs_read(4, second, 1) && kc_vs_read(4, first, 2) == kc_vs_read(4, second, 2)
}

fun kc_finish_argument_mutation(receiver: int) {
    statement := kc_sc_context(0, 0, false)
    for index in 0..loan_tables[loan_frame].mutations.len {
        mutation := loan_tables[loan_frame].mutations[index]
        if mutation.statement == statement && vs_same_position(mutation.position, ast_expression_at(receiver)) {
            order := vs_next_order()
            loan_tables[loan_frame].mutations[index].order = order
        }
    }
}

fun borrow_record_effect(expression: int) {
    if kc_sc_context(14, 0, false) == 0 {
        return
    }
    statement := kc_sc_context(0, 0, false)
    deferred := kc_sc_context(1, 0, false) != 0
    parallel := kc_sc_context(6, 0, false) != 0
    locked := kc_sc_context(23, 0, false) > 0
    reads := deferred ? kc_sc_context(7, 0, false) : 0
    callee := kc_tc_expr(expression, 7)
    indirect := callee != 0 && kc_tc_proc(callee, 4) == 0
    // Later conversions can replace the original expression.
    call := kc_vm_clone_expr(expression)
    if indirect {
        kc_tc_expr_set(call, 19, int(CallKind.ProcValue))
    }
    first := loan_guards.len
    for held in &loan_tables[loan_frame].guards {
        loan_guards.push(held)
    }
    order := vs_next_order()
    loan_tables[loan_frame].calls.push(LoanCall{
        expression: call, statement: statement, order: order, defer_id: reads,
        loop_id: loan_tables[loan_frame].loop_id, guard_start: first, guard_end: loan_guards.len,
        deferred: deferred, parallel: parallel, locked: locked
    })
}

fun kc_finish_effect_call() {
    count := loan_tables[loan_frame].calls.len
    if kc_sc_context(14, 0, false) != 0 && count != 0 {
        order := vs_next_order()
        loan_tables[loan_frame].calls[count - 1].mutation_order = order
    }
}

fun kc_finish_receiver_loan(loan, call: int) {
    if loan == 0 {
        return
    }
    left := kc_tc_expr(call, 3)
    receiver := kc_tc_expr(left, 3)
    kc_view_used(loan, kc_vs_read(3, call, 0))
    count := loan_tables[loan_frame].calls.len
    if tc_call_kind(call) == CallKind.Proc && count != 0 && kc_tc_expr(loan_tables[loan_frame].calls[count - 1].expression, 3) == left {
        kc_finish_effect_call()
    }
    kc_finish_argument_mutation(receiver)
}

// Task lowering owns suspension and preemption facts before any backend emits.
struct TaskWaitScan {
    waits, dynamic, bad, calls, loops, anygives, gives: bool
}

@safe extern fun kc_task_expression(node, field: int) -> int

@safe extern fun kc_task_statement(node, field: int) -> int

@safe extern fun kc_task_clause(node, field: int) -> int

@safe extern fun kc_task_type(node, field: int) -> int

@safe extern fun kc_task_field(node, index, field: int) -> int

@safe extern fun kc_task_procedure(node, field: int) -> int

@safe extern fun kc_task_proc_write(node, field, value: int)

@safe extern fun kc_task_stmt_write(node, field, value: int)

@safe extern fun kc_task_item(kind, node, index: int) -> int

@safe extern fun kc_task_state(field: int) -> int

@safe extern fun kc_task_symbol(node, field: int) -> int

@safe extern fun kc_task_planned()

@safe extern fun kc_task_text_length(node, field: int) -> int

@safe extern fun kc_task_text_byte(node, field, index: int) -> u8

fun task_text_equals(node, field: int, expected: &string) -> bool {
    if kc_task_text_length(node, field) != expected.len {
        return false
    }
    for index in 0..expected.len {
        if u8(kc_task_text_byte(node, field, index)) != expected[index] {
            return false
        }
    }
    return true
}

fun task_text_starts(node, field: int, expected: &string) -> bool {
    if kc_task_text_length(node, field) < expected.len {
        return false
    }
    for index in 0..expected.len {
        if u8(kc_task_text_byte(node, field, index)) != expected[index] {
            return false
        }
    }
    return true
}

fun kc_task_time_sleep(procedure: int) -> bool {
    return procedure != 0 && kc_task_procedure(procedure, 8) != 0 && task_text_equals(procedure, 0, "time") && task_text_equals(procedure, 1, "sleep")
}

fun kc_task_sleep_call(expression: int) -> bool {
    return expression != 0 && ExprKind(kc_task_expression(expression, 0)) == ExprKind.Call && kc_task_expression(expression, 7) != 0 &&
    kc_task_time_sleep(kc_task_expression(expression, 7)) && kc_task_expression(expression, 5) == 1
}

fun kc_task_recv_call(expression: int) -> bool {
    return expression != 0 && ExprKind(kc_task_expression(expression, 0)) == ExprKind.Call && tc_call_kind(expression) == CallKind.ChanRecv
}

fun kc_task_stmt_recv(expression: int) -> int {
    if kc_task_recv_call(expression) {
        return expression
    }
    if expression != 0 {
        kind := ExprKind(kc_task_expression(expression, 0))
        if (kind == ExprKind.Fallback || kind == ExprKind.Catch) && kc_task_recv_call(kc_task_expression(expression, 2)) {
            return kc_task_expression(expression, 2)
        }
    }
    return 0
}

fun task_waiting_call(expression: int) -> bool {
    if expression == 0 || ExprKind(kc_task_expression(expression, 0)) != ExprKind.Call {
        return false
    }
    call := tc_call_kind(expression)
    return call == CallKind.ChanSend || call == CallKind.ChanRecv || call == CallKind.FutureWait
}

fun task_scan_expression(expression: int, scan: *TaskWaitScan) {
    if expression == 0 {
        return
    }
    kind := ExprKind(kc_task_expression(expression, 0))
    if task_waiting_call(expression) || kind == ExprKind.Group || kc_task_sleep_call(expression) {
        scan.waits = true
        scan.bad = true
    }
    if kind == ExprKind.Call && tc_call_kind(expression) == CallKind.ProcValue {
        scan.dynamic = true
    }
    if kind == ExprKind.Call {
        scan.calls = true
    }
    if kind == ExprKind.Procedure {
        return
    }
    task_scan_expression(kc_task_expression(expression, 2), *scan)
    task_scan_expression(kc_task_expression(expression, 3), *scan)
    task_scan_expression(kc_task_expression(expression, 4), *scan)
    for index in 0..kc_task_expression(expression, 5) {
        task_scan_expression(kc_task_item(0, expression, index), *scan)
    }
    if kc_task_expression(expression, 6) != 0 {
        task_scan_statement(kc_task_expression(expression, 6), *scan, true)
    }
}

fun task_scan_statement(statement: int, scan: *TaskWaitScan, deny: bool) {
    if statement == 0 {
        return
    }
    kind := StmtKind(kc_task_statement(statement, 0))
    expression := kc_task_statement(statement, 1)
    switch kind {
    case StmtKind.Expression:
        if kc_task_sleep_call(expression) && !deny {
            scan.waits = true
            task_scan_expression(kc_task_item(0, expression, 0), *scan)
            return
        }
        if expression != 0 && ExprKind(kc_task_expression(expression, 0)) == ExprKind.Call && tc_call_kind(expression) == CallKind.ChanSend && !deny {
            scan.waits = true
            task_scan_expression(kc_task_expression(kc_task_expression(expression, 2), 2), *scan)
            for index in 0..kc_task_expression(expression, 5) {
                task_scan_expression(kc_task_item(0, expression, index), *scan)
            }
            return
        }
        task_scan_expression(expression, *scan)
        return
    case StmtKind.Variable, StmtKind.Assign:
        receive := 0
        if kc_task_statement(statement, 2) == 1 && (kind == StmtKind.Variable ? kc_task_statement(statement, 3) == 1 : kc_task_statement(statement, 4) == 1) && !deny {
            receive = kc_task_stmt_recv(kc_task_item(1, statement, 0))
        }
        if receive != 0 {
            value := kc_task_item(1, statement, 0)
            scan.waits = true
            task_scan_expression(kc_task_expression(kc_task_expression(receive, 2), 2), *scan)
            if value != receive {
                task_scan_expression(kc_task_expression(value, 3), *scan)
                if kc_task_expression(value, 6) != 0 {
                    task_scan_statement(kc_task_expression(value, 6), *scan, true)
                }
            }
        } else {
            for index in 0..kc_task_statement(statement, 2) {
                task_scan_expression(kc_task_item(1, statement, index), *scan)
            }
        }
        for index in 0..kc_task_statement(statement, 4) {
            task_scan_expression(kc_task_item(2, statement, index), *scan)
        }
        task_scan_expression(kc_task_statement(statement, 5), *scan)
        return
    case StmtKind.Select:
        scan.waits = true
        if deny {
            scan.bad = true
        }
        for index in 0..kc_task_statement(statement, 6) {
            clause := kc_task_item(3, statement, index)
            call := kc_task_clause(clause, 0)
            if call != 0 {
                task_scan_expression(kc_task_expression(kc_task_expression(call, 2), 2), *scan)
                for argument in 0..kc_task_expression(call, 5) {
                    task_scan_expression(kc_task_item(0, call, argument), *scan)
                }
            }
            for child in 0..kc_task_clause(clause, 2) {
                task_scan_statement(kc_task_item(7, clause, child), *scan, deny)
            }
        }
        return
    case StmtKind.Switch:
        task_scan_expression(expression, *scan)
        for index in 0..kc_task_statement(statement, 6) {
            clause := kc_task_item(3, statement, index)
            for value in 0..kc_task_clause(clause, 1) {
                task_scan_expression(kc_task_item(6, clause, value), *scan)
            }
            for child in 0..kc_task_clause(clause, 2) {
                task_scan_statement(kc_task_item(7, clause, child), *scan, deny)
            }
        }
        return
    case StmtKind.Range, StmtKind.While:
        parallel := kind == StmtKind.Range && kc_task_statement(statement, 9) != 0
        if parallel {
            scan.bad = true
        }
        inner: TaskWaitScan
        task_scan_expression(kind == StmtKind.Range ? kc_task_statement(statement, 7) : expression, *inner)
        task_scan_statement(kc_task_statement(statement, 8), *inner, deny)
        gives := inner.calls || inner.waits || inner.dynamic || inner.loops || (kind == StmtKind.While && expression == 0)
        scan.loops = true
        scan.waits = scan.waits || inner.waits
        scan.dynamic = scan.dynamic || inner.dynamic
        scan.bad = scan.bad || inner.bad
        scan.calls = scan.calls || inner.calls
        scan.anygives = scan.anygives || inner.anygives || gives
        scan.gives = scan.gives || inner.gives || (gives && !deny && !parallel)
        kc_task_stmt_write(statement, 14, gives ? 1 : 0)
        return
    case StmtKind.Defer:
        task_scan_statement(kc_task_statement(statement, 8), *scan, true)
        return
    default:
        task_scan_expression(expression, *scan)
        for index in 0..kc_task_statement(statement, 10) {
            task_scan_expression(kc_task_item(4, statement, index), *scan)
        }
        for index in 0..kc_task_statement(statement, 11) {
            task_scan_statement(kc_task_item(5, statement, index), *scan, deny)
        }
        task_scan_statement(kc_task_statement(statement, 12), *scan, deny)
        task_scan_statement(kc_task_statement(statement, 13), *scan, deny)
        task_scan_statement(kc_task_statement(statement, 8), *scan, deny)
        return
    }
}

fun kc_task_align_wide(type, depth: int) -> bool {
    if type == 0 || depth > 16 {
        return false
    }
    if kc_task_type(type, 1) > 8 || kc_task_type(type, 2) != 0 {
        return true
    }
    switch TcTypeKind(kc_task_type(type, 0)) {
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_task_type(type, 3) {
            if kc_task_field(type, index, 1) > 8 || kc_task_align_wide(kc_task_field(type, index, 0), depth + 1) {
                return true
            }
        }
        return false
    case TcTypeKind.Union:
        for index in 0..kc_task_type(type, 4) {
            if kc_task_align_wide(kc_task_item(8, type, index), depth + 1) {
                return true
            }
        }
        return false
    case TcTypeKind.Array, TcTypeKind.Option:
        return kc_task_align_wide(kc_task_type(type, 5), depth + 1)
    default:
        return false
    }
}

fun kc_task_give_on() -> bool = !cp_emitting_runtime && kc_task_state(2) != 0 && !task_text_equals(0, 3, "web") && kc_task_state(5) == 0

fun task_value_property(field, expected: int) -> bool {
    for index in 0..kc_task_state(1) {
        procedure := kc_task_item(9, 0, index)
        if kc_task_procedure(procedure, 3) != 0 && kc_task_procedure(procedure, field) == expected {
            return true
        }
    }
    return false
}

fun kc_task_mark_waits() {
    if kc_task_state(0) != 0 {
        return
    }
    kc_task_planned()
    scans: list[TaskWaitScan]
    scans.reserve(kc_task_state(1))
    for index in 0..kc_task_state(1) {
        procedure := kc_task_item(9, 0, index)
        scan: TaskWaitScan
        if kc_task_procedure(procedure, 0) != 0 && kc_task_procedure(procedure, 1) == 0 {
            task_scan_statement(kc_task_procedure(procedure, 0), *scan, false)
        }
        scans.push(scan)
        kc_task_proc_write(procedure, 2, scan.waits ? 1 : 2)
        if kc_task_procedure(procedure, 1) != 0 {
            for name in & {
                "k_net_wait", "k_net_wait_for", "k_net_read_exact", "k_net_read_prefix", "k_net_write_all", "k_time_sleep_ns"
            } {
                if task_text_equals(procedure, 2, name) {
                    kc_task_proc_write(procedure, 2, 1)
                }
            }
        }
    }
    changed := true
    for changed {
        changed = false
        value_waits := task_value_property(2, 1)
        for index in 0..kc_task_state(1) {
            procedure := kc_task_item(9, 0, index)
            if kc_task_procedure(procedure, 2) == 1 {
                continue
            }
            waits := scans[index].dynamic && value_waits
            for callee in 0..kc_task_procedure(procedure, 4) {
                if waits {
                    break
                }
                if kc_task_procedure(kc_task_item(10, procedure, callee), 2) == 1 {
                    waits = true
                }
            }
            if waits {
                kc_task_proc_write(procedure, 2, 1)
                changed = true
            }
        }
    }
    value_waits := task_value_property(2, 1)
    for index in 0..kc_task_state(1) {
        kc_task_proc_write(kc_task_item(9, 0, index), 5, scans[index].anygives ? 1 : 0)
    }
    changed = true
    for changed {
        changed = false
        value_long := task_value_property(5, 1)
        for index in 0..kc_task_state(1) {
            procedure := kc_task_item(9, 0, index)
            if kc_task_procedure(procedure, 5) != 0 {
                continue
            }
            long := scans[index].dynamic && value_long
            for callee in 0..kc_task_procedure(procedure, 4) {
                if long {
                    break
                }
                if kc_task_procedure(kc_task_item(10, procedure, callee), 5) != 0 {
                    long = true
                }
            }
            if long {
                kc_task_proc_write(procedure, 5, 1)
                changed = true
            }
        }
    }
    value_long := task_value_property(5, 1)
    off := kc_task_state(4) != 0
    for index in 0..kc_task_state(1) {
        procedure := kc_task_item(9, 0, index)
        scan := scans[index]
        eligible := !off && kc_task_procedure(procedure, 0) != 0 && kc_task_procedure(procedure, 1) == 0 && !scan.bad && !(scan.dynamic && value_waits)
        for callee in 0..kc_task_procedure(procedure, 4) {
            if !eligible {
                break
            }
            target := kc_task_item(10, procedure, callee)
            if kc_task_procedure(target, 2) == 1 && !kc_task_time_sleep(target) {
                eligible = false
            }
        }
        if kc_task_give_on() {
            if scan.dynamic && value_long {
                eligible = false
            }
            for callee in 0..kc_task_procedure(procedure, 4) {
                if !eligible {
                    break
                }
                if kc_task_procedure(kc_task_item(10, procedure, callee), 5) != 0 {
                    eligible = false
                }
            }
        }
        for parameter in 0..kc_task_procedure(procedure, 6) {
            if !eligible {
                break
            }
            if ParameterMode(kc_task_item(11, procedure, parameter)) == ParameterMode.Mutate {
                eligible = false
            }
        }
        for local in 0..kc_task_procedure(procedure, 7) {
            if !eligible {
                break
            }
            if kc_task_align_wide(kc_task_item(12, procedure, local), 0) {
                eligible = false
            }
        }
        kc_task_proc_write(procedure, 6, eligible ? 1 : 0)
    }
}

fun kc_task_stmt_waits(statement: int) -> bool {
    scan: TaskWaitScan
    task_scan_statement(statement, *scan, false)
    return scan.waits || (scan.gives && kc_task_give_on())
}

// These choose preemption locations; the backend only prints the chosen form.
export fun kc_task_give_counter(loop: int, frame, plain: bool) -> bool = kc_task_give_on() && kc_task_statement(loop, 14) != 0 && !(frame && !plain)

export fun kc_task_give_kind(loop: int, counter: bool) -> int {
    if !kc_task_give_on() || kc_task_statement(loop, 14) == 0 {
        return 0
    }
    return counter ? 1 : 2
}

// Select a resumable form; backend emissions preserve their original byte order.
export fun kc_task_wait_kind(statement: int) -> int {
    kind := StmtKind(kc_task_statement(statement, 0))
    expression := kc_task_statement(statement, 1)
    if kind == StmtKind.Expression && kc_task_sleep_call(expression) {
        return 1
    }
    if kind == StmtKind.Expression && expression != 0 && ExprKind(kc_task_expression(expression, 0)) == ExprKind.Call && tc_call_kind(expression) == CallKind.ChanSend {
        return 2
    }
    if (kind == StmtKind.Variable || kind == StmtKind.Assign) && kc_task_statement(statement, 2) == 1 && kc_task_stmt_recv(kc_task_item(1, statement, 0)) != 0 {
        return 3
    }
    return 0
}

export fun kc_task_plain_receive(statement, receive, element: int) -> bool {
    if StmtKind(kc_task_statement(statement, 0)) != StmtKind.Variable || kc_task_statement(statement, 3) != 1 || kc_task_statement(statement, 15) != 1 {
        return false
    }
    symbol := kc_task_item(13, statement, 0)
    value := kc_task_item(1, statement, 0)
    return symbol != 0 && ExprKind(kc_task_expression(value, 0)) == ExprKind.Fallback && kc_task_expression(value, 2) == receive &&
    kc_task_symbol(symbol, 4) == element && kc_task_type(element, 6) == 0 && kc_task_symbol(symbol, 3) == 0 &&
    !task_text_equals(symbol, 5, "_") && task_text_starts(symbol, 4, "fr->")
}

export fun kc_task_send_storage(argument, element: int) -> int {
    kind := ExprKind(kc_task_expression(argument, 0))
    type := kc_task_expression(argument, 9)
    symbol := kind == ExprKind.Ident ? kc_task_expression(argument, 8) : 0
    if (kind == ExprKind.Integer && element == kc_task_state(6) && type == element) || (kind == ExprKind.Boolean && element == kc_task_state(7) && type == element) {
        return 0
    }
    if kc_task_type(element, 6) == 0 && type == element && symbol != 0 && TcSymbolKind(kc_task_symbol(symbol, 0)) == TcSymbolKind.Variable &&
    task_text_starts(symbol, 4, "fr->v") && kc_task_symbol(symbol, 1) == 0 && kc_task_symbol(symbol, 2) == 0 {return 1}
    return 2
}

export fun kc_task_temp_record(frame, plain: bool) -> bool = frame && !plain

export fun kc_task_temp_persistent(frame, plain, seen: bool) -> bool = frame && (!plain || seen)

export fun kc_task_resume_valid(index: int) -> bool = index <= 32767

// Shared codegen cleanup decisions, independent of C text spelling.
export fun kc_codegen_parameter_cleanup(procedure, index: int) -> bool {
    return ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Own && kc_tc_type(kc_tc_parameter(procedure, index, 0), 12) != 0
}

fun kc_codegen_last_exits(statement: int) -> bool {
    if statement == 0 {
        return false
    }
    kind := StmtKind(kc_task_statement(statement, 0))
    return kind == StmtKind.Return || kind == StmtKind.Break || kind == StmtKind.Continue
}

fun kc_codegen_block_exits(block: int) -> bool {
    if block == 0 || kc_task_statement(block, 11) == 0 {
        return false
    }
    return kc_codegen_last_exits(kc_task_item(5, block, kc_task_statement(block, 11) - 1))
}

// Layout estimates used by constants and ABI decisions share one source rule.
struct CeLayout {
    size, align: int
}

@safe extern fun kc_ce_type(type, field: int) -> int

@safe extern fun kc_ce_field(type, index, field: int) -> int

@safe extern fun kc_ce_layout_write(output, size, align: int)

@safe extern fun kc_ce_text_length(node, field: int) -> int

@safe extern fun kc_ce_text_byte(node, field, index, length: int) -> u8

fun ce_text_matches(node, field: int, text: &string) -> bool {
    if kc_ce_text_length(node, field) != text.len {
        return false
    }
    for index in 0..text.len {
        if u8(kc_ce_text_byte(node, field, index, text.len)) != text[index] {
            return false
        }
    }
    return true
}

fun ce_align(size, alignment: int) -> int {
    value := (size + alignment - 1) / alignment * alignment
    return value > 2147483647 ? 2147483647 : value
}

// One forward pass for sequential queries. Private fields still contribute
// their size and alignment, even when reflect.fields omits them.
struct CeMember {
    offset, size, align: int
}

fun ce_member(type, index, cursor: int) -> CeMember {
    layout := ce_layout(kc_ce_field(type, index, 0))
    declared := kc_ce_field(type, index, 1)
    align := kc_tc_type(type, 20) != 0 ? 1 : declared > layout.align ? declared : layout.align
    return CeMember{offset: ce_align(cursor, align), size: layout.size, align: align}
}

fun ce_after(member: &CeMember) -> int = ce_align(member.offset + member.size, 1)

fun ce_layout(type: int) -> CeLayout {
    pointer := ce_text_matches(0, 2, "wasm32") ? 4 : 8
    if type == 0 {
        return CeLayout{size: pointer, align: pointer}
    }
    if kc_tc_type(type, 13) != 0 {
        return ce_layout(kc_tc_type(type, 13))
    }
    if kc_tc_type(type, 3) != 0 {
        return CeLayout{size: 4 * kc_tc_type(type, 3), align: 4}
    }
    if kc_tc_type(type, 4) != 0 {
        return CeLayout{size: 4 * kc_tc_type(type, 4) * kc_tc_type(type, 4), align: 4}
    }
    switch tc_kind(type) {
    case TcTypeKind.Int, TcTypeKind.Float:
        width := kc_tc_type(type, 14) != 0 ? kc_tc_type(type, 14) / 8 : 8
        return CeLayout{size: width, align: width}
    case TcTypeKind.Bool:
        return CeLayout{size: 1, align: 1}
    case TcTypeKind.Enum:
        return kc_ce_type(type, 2) != 0 ? ce_layout(kc_ce_type(type, 2)) : CeLayout{size: 4, align: 4}
    case TcTypeKind.Pointer, TcTypeKind.Procedure, TcTypeKind.Box, TcTypeKind.Channel, TcTypeKind.Mutex, TcTypeKind.View, TcTypeKind.Atomic, TcTypeKind.Shared, TcTypeKind.Future, TcTypeKind.Arena:
        return CeLayout{size: pointer, align: pointer}
    case TcTypeKind.Str:
        return CeLayout{size: 16, align: 8}
    case TcTypeKind.String:
        return CeLayout{size: 24, align: 8}
    case TcTypeKind.List:
        size := kc_ce_type(type, 1) != 0 ? ce_align(pointer, 8) + 16 : kc_tc_type(type, 18) != 0 ? ce_align(pointer * kc_tc_type(kc_tc_type(type, 1), 23), 8) + 16 : ce_align(ce_align(pointer, 8) + 16 + pointer, 8)
        return CeLayout{size: size, align: 8}
    case TcTypeKind.Map:
        return CeLayout{size: ce_align(ce_align(pointer, 8) + 32 + 2 * pointer, 8), align: 8}
    case TcTypeKind.Pool:
        return CeLayout{size: ce_align(pointer + 32, 8), align: 8}
    case TcTypeKind.Handle:
        return CeLayout{size: 8, align: 4}
    case TcTypeKind.Set:
        return CeLayout{size: 8, align: 8}
    case TcTypeKind.Array:
        layout := ce_layout(kc_tc_type(type, 1))
        layout.size = ce_align(layout.size * (kc_tc_type(type, 8) != 0 ? kc_tc_type(type, 8) : 1), 1)
        return layout
    case TcTypeKind.Option:
        layout := ce_layout(kc_tc_type(type, 1))
        layout.size = ce_align(layout.size + 1, layout.align)
        return layout
    case TcTypeKind.Result:
        yes := kc_tc_type(type, 1) == builtins.void_id ? CeLayout{size: 0, align: 1} : ce_layout(kc_tc_type(type, 1))
        no := ce_layout(kc_tc_type(type, 2))
        alignment := yes.align > no.align ? yes.align : no.align
        payload := yes.size > no.size ? yes.size : no.size
        return CeLayout{size: ce_align(ce_align(1, alignment) + payload, alignment), align: alignment}
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        size := 0
        packed := kc_tc_type(type, 20) != 0
        alignment := packed ? 1 : kc_ce_type(type, 0) != 0 ? kc_ce_type(type, 0) : 1
        for index in 0..kc_tc_type(type, 23) {
            member := ce_member(type, index, size)
            if member.align > alignment {
                alignment = member.align
            }
            size = ce_after(&member)
        }
        if kc_tc_type(type, 26) != 0 {
            size = ce_align(size + 1, 1)
        }
        return CeLayout{size: ce_align(size != 0 ? size : 1, alignment), align: alignment}
    case TcTypeKind.Union:
        size, alignment := 0, 8
        for index in 0..kc_tc_type(type, 19) {
            layout := ce_layout(kc_tc_item(6, type, index))
            if layout.size > size {
                size = layout.size
            }
            if layout.align > alignment {
                alignment = layout.align
            }
        }
        return CeLayout{size: ce_align(ce_align(8, alignment) + size, alignment), align: alignment}
    default:
        return CeLayout{size: 64, align: 8}
    }
}

export fun kc_const_type_layout(type, output: int) {
    layout := ce_layout(type)
    kc_ce_layout_write(output, layout.size, layout.align)
}

fun ce_field_offset(type, index: int) -> int {
    if index < 0 {
        return 0
    }
    cursor := 0
    for at in 0..index {
        cursor = ce_after(ce_member(type, at, cursor))
    }
    return ce_member(type, index, cursor).offset
}

@safe extern fun kc_ce_name(expression: int) -> int

// A chain of constants may use the preceding name on both sides of an
// operator. Expanding every use independently creates an exponential tree.
struct CeInitializer {
    literal: int
    exact: bool
}

ce_initializers: map[int, CeInitializer]

fun ce_initializer(symbol: int, strict: bool = false) -> int {
    if cached := ce_initializers.get(symbol) {
        if cached.literal == 0 || cached.exact || !strict {
            return cached.literal
        }
    }
    return kc_tc_symbol(symbol, 20)
}

fun kc_const_width(type, value: int) -> int {
    bits := kc_tc_type(type, 14)
    if type == 0 || !tc_integer(type) || bits >= 64 || bits <= 0 {
        return value
    }
    mask := (u64(1) << bits) -% u64(1)
    narrowed := (value as u64) & mask
    if kc_tc_type(type, 7) != 0 && (narrowed & (u64(1) << (bits - 1))) != 0 {
        narrowed |= ~mask
    }
    return narrowed as int
}

// Keep the bit operation identical for the fast query and the interpreter.
// The interpreter also enforces its checked arithmetic and evaluation budget.
fun ce_integer_binary(type: int, op: LexKind, a, b: int) -> int? {
    if type != 0 && !tc_integer(type) {
        return none
    }
    value: int
    switch op {
    case LexKind.Plus, LexKind.PlusWrap:
        value = a +% b
    case LexKind.Minus, LexKind.MinusWrap:
        value = a -% b
    case LexKind.Star, LexKind.StarWrap:
        value = a *% b
    case LexKind.Slash, LexKind.Percent:
        if b == 0 {
            return none
        }
        if type != 0 && kc_tc_type(type, 7) == 0 {
            x, y := a as u64, b as u64
            value = (op == LexKind.Slash ? x / y : x % y) as int
        } else if b == -1 {
            value = op == LexKind.Slash ? 0 -% a : 0
        } else {
            value = op == LexKind.Slash ? a / b : a % b
        }
    case LexKind.Amp:
        value = a & b
    case LexKind.Pipe:
        value = a | b
    case LexKind.Caret:
        value = a ^ b
    case LexKind.Shl, LexKind.Shr:
        if type == 0 {
            return none
        }
        shift := b & (kc_tc_type(type, 14) - 1)
        if op == LexKind.Shl {
            value = ((a as u64) << shift) as int
        } else if kc_tc_type(type, 7) != 0 && a < 0 {
            value = ~((~a as u64) >> shift) as int
        } else {
            value = ((a as u64) >> shift) as int
        }
    default:
        return none
    }
    return kc_const_width(type, value)
}

// A cheap query for diagnostics and proofs. It never executes a procedure.
fun ce_integer(expression: int, depth: int = 0) -> int? {
    if expression == 0 || depth > 256 {
        return none
    }
    type := kc_tc_expr(expression, 2)
    left := kc_tc_expr(expression, 3)
    switch tc_expr_kind(expression) {
    case ExprKind.Integer:
        return kc_tc_expr(expression, 17)
    case ExprKind.Cast:
        if tc_integer(type) && tc_integer(kc_tc_expr(left, 2)) {
            return kc_const_width(type, ce_integer(left, depth + 1) or return none)
        }
        return none
    case ExprKind.Call:
        if tc_call_kind(expression) == CallKind.Convert && tc_integer(type) && kc_tc_expr(expression, 12) == 1 {
            argument := kc_tc_item(0, expression, 0)
            if tc_integer(kc_tc_expr(argument, 2)) {
                if value := ce_integer(argument, depth + 1) {
                    return kc_const_width(type, value)
                }
            }
        }
        if type == 0 && left != 0 && tc_expr_kind(left) == ExprKind.Ident &&
        (ce_text_matches(left, 0, "size_of") || ce_text_matches(left, 0, "align_of") || ce_text_matches(left, 0, "offset_of")) &&
        tc_lookup_name(kc_ce_name(left), tc_context(18), false) == 0 {_ = kc_typecheck_expr(expression, 0)}
        target := kc_tc_expr(expression, 24)
        if tc_call_kind(expression) == CallKind.SizeOf && target != 0 && tc_constant_layout(target) {
            layout := ce_layout(target)
            if layout.size == 2147483647 {
                return none
            }
            if ce_text_matches(left, 0, "size_of") {
                return layout.size
            }
            if ce_text_matches(left, 0, "align_of") {
                return layout.align
            }
            if kc_tc_expr(expression, 26) >= 0 {
                return ce_field_offset(target, kc_tc_expr(expression, 26))
            }
        }
        return none
    case ExprKind.Ident:
        symbol := kc_tc_expr(expression, 8)
        if symbol == 0 {
            symbol = kc_typecheck_lookup_ident(expression)
        }
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant {
            return ce_integer(ce_initializer(symbol), depth + 1)
        }
        return none
    case ExprKind.Unary:
        a := ce_integer(left, depth + 1) or return none
        value := 0
        switch LexKind(kc_tc_expr(expression, 1)) {
        case LexKind.Plus:
            value = a
        case LexKind.Minus:
            value = (u64(0) -% (a as u64)) as int
        case LexKind.Tilde:
            value = ~a
        default:
            return none
        }
        return kc_const_width(type, value)
    case ExprKind.Binary:
        a := ce_integer(left, depth + 1) or return none
        b := ce_integer(kc_tc_expr(expression, 4), depth + 1) or return none
        return ce_integer_binary(type, LexKind(kc_tc_expr(expression, 1)), a, b)
    default:
        return none
    }
}

fun ce_text_same(left, right: int) -> bool {
    length := kc_ce_text_length(left, 1)
    if length != kc_ce_text_length(right, 1) {
        return false
    }
    for index in 0..length {
        if u8(kc_ce_text_byte(left, 1, index, length)) != u8(kc_ce_text_byte(right, 1, index, length)) {
            return false
        }
    }
    return true
}

// 0 unknown, 1 false, 2 true. A known outcome is enough for flow analysis.
// Erasing the test also requires every evaluated operand to be constant.
fun ce_bool(expression: int, flow_only: bool = false) -> int {
    if expression == 0 {
        return 0
    }
    switch tc_expr_kind(expression) {
    case ExprKind.Boolean:
        return kc_tc_expr(expression, 31) != 0 ? 2 : 1
    case ExprKind.Unary:
        if LexKind(kc_tc_expr(expression, 1)) == LexKind.Bang {
            value := ce_bool(kc_tc_expr(expression, 3), flow_only)
            return value == 0 ? 0 : 3 - value
        }
        return 0
    case ExprKind.Binary:
        left, right := kc_tc_expr(expression, 3), kc_tc_expr(expression, 4)
        op := LexKind(kc_tc_expr(expression, 1))
        switch op {
        case LexKind.AndAnd, LexKind.OrOr:
            stop := op == LexKind.AndAnd ? 1 : 2
            a := ce_bool(left, flow_only)
            if a == stop || (a == 0 && !flow_only) {
                return a
            }
            b := ce_bool(right, flow_only)
            return a != 0 || b == stop ? b : 0
        case LexKind.Eq, LexKind.Ne:
            if tc_expr_kind(left) == ExprKind.String && tc_expr_kind(right) == ExprKind.String &&
            kc_tc_expr(left, 9) == 0 && kc_tc_expr(right, 9) == 0 {
                return ce_text_same(left, right) == (op == LexKind.Eq) ? 2 : 1
            }
            return 0
        default:
            return 0
        }
    default:
        return 0
    }
}

// Constant values and evaluation budgets; native callbacks expose storage only.
struct CeValue {
    type, integer, text, items, count: int
    real: f64
}

@safe extern fun kc_cv_read(value, field: int) -> int

@safe extern fun kc_cv_real(value: int) -> f64

@safe extern fun kc_cv_write(value, field, data: int)

@safe extern fun kc_cv_write_real(value: int, data: f64)

@safe extern fun kc_cv_context(context, field: int) -> int

@safe extern fun kc_cv_context_write(context, field, data: int)

@safe extern fun kc_cv_diagnostic(context, position, text: int)

@safe extern fun kc_cv_allocate(bytes: int) -> int

@safe extern fun kc_cv_scratch(bytes, offset: int) -> int

@safe extern fun kc_cv_item(array, index, count: int) -> int

@safe extern fun kc_cv_value_size() -> int

@safe extern fun kc_cv_empty_text() -> int

@safe extern fun kc_cv_binding_count(bindings: int) -> int

@safe extern fun kc_cv_binding_symbol(bindings, index: int) -> int

@safe extern fun kc_cv_binding_value(bindings, index: int) -> int

@safe extern fun kc_cv_binding_append(bindings, symbol: int) -> int

fun ce_read(value: int) -> CeValue = CeValue{type: kc_cv_read(value, 0), integer: kc_cv_read(value, 1), text: kc_cv_read(value, 2), items: kc_cv_read(value, 3), count: kc_cv_read(value, 4), real: kc_cv_real(value)}

fun ce_write(output: int, value: CeValue) {
    kc_cv_write(output, 0, value.type)
    kc_cv_write(output, 1, value.integer)
    kc_cv_write(output, 2, value.text)
    kc_cv_write(output, 3, value.items)
    kc_cv_write(output, 4, value.count)
    kc_cv_write_real(output, value.real)
}

fun ce_error(context, position: int, message: &string) {
    if kc_cv_context(context, 3) == 0 && kc_cv_context(context, 4) != 0 {
        kc_cv_diagnostic(context, position, tc_native_text(message))
    }
    kc_cv_context_write(context, 3, 1)
}

fun ce_step(context, position: int) -> bool {
    if kc_cv_context(context, 3) != 0 {
        return false
    }
    steps := kc_cv_context(context, 0) + 1
    kc_cv_context_write(context, 0, steps)
    if steps > (kc_cv_context(context, 4) != 0 ? 1000000 : 4096) {
        ce_error(context, position, (kc_english() ? "exceeded 1,000,000 evaluation steps. Check the loop condition" : "превышен предел 1000000 шагов; проверьте условие цикла"))
        return false
    }
    return true
}

fun ce_allocate(context, count, size, position: int) -> int {
    required := kc_cv_context(context, 4) != 0
    limit := required ? 16777216 : 65536
    memory := kc_cv_context(context, 2)
    if size != 0 && (count < 0 || size < 0 || count > limit / size || memory > limit - count * size) {
        ce_error(context, position, (kc_english() ? "compile-time evaluation exceeded its 16 MiB memory limit" : "превышен предел 16 МиБ памяти вычисления"))
        return 0
    }
    bytes := count * size
    kc_cv_context_write(context, 2, memory + bytes)
    return required ? kc_cv_allocate(bytes) : kc_cv_scratch(bytes, memory)
}

fun ce_value_type(type: int) -> bool {
    if type == 0 || kc_tc_type(type, 5) != 0 || (tc_kind(type) == TcTypeKind.Float && kc_tc_type(type, 14) == 16) || kc_tc_type(type, 12) != 0 || kc_tc_type(type, 26) != 0 || kc_tc_type(type, 27) != 0 || kc_tc_type(type, 3) != 0 || kc_tc_type(type, 4) != 0 || kc_tc_type(type, 6) != 0 {
        return false
    }
    switch tc_kind(type) {
    case TcTypeKind.Void, TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.Bool, TcTypeKind.Enum, TcTypeKind.Str:
        return true
    case TcTypeKind.Array:
        return ce_value_type(kc_tc_type(type, 1))
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_tc_type(type, 23) {
            if kc_ce_field(type, index, 2) != 0 || !ce_value_type(kc_ce_field(type, index, 0)) {
                return false
            }
        }
        return true
    default:
        return false
    }
}

fun ce_zero(context, type, position: int) -> CeValue {
    value := CeValue{type: type, text: kc_cv_empty_text()}
    if !ce_value_type(type) {
        name := type != 0 ? tc_name(type) : (kc_english() ? "unknown" : "неизвестен")
        ce_error(context, position, (kc_english() ? "type {name} is unsupported at compile time. Use numbers, bool, enums, string views, fixed arrays or structs of those types" : "тип {name} не поддерживается при сборке; нужны числа, bool, enum, строковый вид, фиксированные массивы или структуры из них"))
        return value
    }
    if tc_kind(type) == TcTypeKind.Enum && kc_tc_type(type, 30) == 0 && kc_tc_type(type, 34) != 0 {
        has_zero := false
        for index in 0..kc_tc_type(type, 34) {
            has_zero = has_zero || kc_tc_item(7, type, index) == 0
        }
        value.integer = has_zero ? 0 : kc_tc_item(7, type, 0)
    }
    if tc_kind(type) == TcTypeKind.Array || tc_kind(type) == TcTypeKind.Struct || tc_kind(type) == TcTypeKind.Tuple {
        value.count = tc_kind(type) == TcTypeKind.Array ? kc_tc_type(type, 8) : kc_tc_type(type, 23)
        value.items = ce_allocate(context, value.count, kc_cv_value_size(), position)
        if value.items == 0 {
            return value
        }
        for index in 0..value.count {
            if kc_cv_context(context, 3) != 0 {
                break
            }
            ce_write(kc_cv_item(value.items, index, value.count), ce_zero(context, tc_kind(type) == TcTypeKind.Array ? kc_tc_type(type, 1) : kc_ce_field(type, index, 0), position))
        }
    }
    return value
}

fun ce_copy(context: int, value: CeValue, position: int) -> CeValue {
    out := value
    if value.count != 0 && kc_cv_context(context, 3) == 0 {
        items := ce_allocate(context, value.count, kc_cv_value_size(), position)
        if items == 0 {
            return CeValue{}
        }
        for index in 0..value.count {
            if kc_cv_context(context, 3) != 0 {
                break
            }
            ce_write(kc_cv_item(items, index, value.count), ce_copy(context, ce_read(kc_cv_item(value.items, index, value.count)), position))
        }
        out.items = items
    }
    return out
}

fun ce_local(bindings, symbol: int) -> int {
    index := kc_cv_binding_count(bindings)
    for index > 0 {
        index -= 1
        if kc_cv_binding_symbol(bindings, index) == symbol {
            return kc_cv_binding_value(bindings, index)
        }
    }
    return 0
}

fun ce_bind(context, bindings, symbol: int, value: CeValue, position: int) {
    if symbol == 0 || tc_text(4, symbol) == "_" {
        return
    }
    old := ce_local(bindings, symbol)
    copy := ce_copy(context, value, position)
    target := old != 0 ? old : kc_cv_binding_append(bindings, symbol)
    ce_write(target, copy)
}

@safe extern fun kc_cv_build_debug() -> bool

@safe extern fun kc_cv_float_bits(value: f64) -> u64

@safe extern fun kc_cv_float_from_bits(bits: u64) -> f64

@safe extern fun kc_cv_text_size(text: int) -> int

@safe extern fun kc_cv_text_byte(text, offset, length: int) -> int

@safe extern fun kc_cv_expression_position(expression: int) -> int

fun ce_round(type: int, value: f64) -> f64 {
    if type != 0 && tc_kind(type) == TcTypeKind.Float {
        width := kc_tc_type(type, 14)
        if width == 16 {
            // Match the generated conversion, including subnormals and ties to even.
            return f64(f32(f16(f32(value))))
        }
        if width == 32 {
            return f64(f32(value))
        }
    }
    return value
}

// Convert to the destination precision first. An intermediate f64 can round
// a 64-bit integer onto the midpoint between two different f32 values.
fun ce_integer_float(type, bits: int, unsigned: bool) -> f64 {
    width := kc_tc_type(type, 14)
    if width == 16 || width == 32 {
        value := unsigned ? f32(bits as u64) : f32(bits)
        return width == 16 ? f64(f32(f16(value))) : f64(value)
    }
    return unsigned ? f64(bits as u64) : f64(bits)
}

fun ce_signed_high(bits: int) -> int = bits == 64 ? 9223372036854775807 : ((u64(1) << (bits - 1)) -% u64(1)) as int

fun ce_unsigned_high(bits: int) -> u64 = bits == 64 ? 18446744073709551615 : (u64(1) << bits) -% u64(1)

fun ce_coerce(context: int, value: CeValue, type, position: int, wrap: bool) -> CeValue {
    out := value
    if value.type == 0 || type == 0 || kc_cv_context(context, 3) != 0 {
        return out
    }
    source := value.type
    kind, from := tc_kind(type), tc_kind(source)
    if kind == TcTypeKind.Float && (from == TcTypeKind.Int || from == TcTypeKind.Enum || from == TcTypeKind.Bool) {
        out.real = ce_integer_float(type, value.integer, kc_tc_type(source, 7) == 0)
    } else if (kind == TcTypeKind.Int || kind == TcTypeKind.Enum) && from == TcTypeKind.Float {
        storage := kind == TcTypeKind.Enum ? (kc_ce_type(type, 2) != 0 ? kc_ce_type(type, 2) : builtins.i32_id) : type
        if kc_tc_type(storage, 7) != 0 {
            high := ce_signed_high(kc_tc_type(storage, 14))
            low := -high - 1
            out.integer = value.real != value.real ? 0 : value.real <= f64(low) ? low : value.real >= f64(high) ? high : int(value.real)
        } else {
            high := ce_unsigned_high(kc_tc_type(storage, 14))
            out.integer = value.real != value.real || value.real <= 0.0 ? 0 : value.real >= f64(high) ? high as int : u64(value.real) as int
        }
    } else if kind == TcTypeKind.Int && (from == TcTypeKind.Int || from == TcTypeKind.Enum || from == TcTypeKind.Bool) {
        if !wrap && (kc_cv_build_debug() || kc_cv_context(context, 5) != 0) && from == TcTypeKind.Int {
            fits := false
            if kc_tc_type(type, 7) != 0 {
                high := ce_signed_high(kc_tc_type(type, 14))
                low := -high - 1
                fits = kc_tc_type(source, 7) != 0 ? value.integer >= low && value.integer <= high : (value.integer as u64) <= (high as u64)
            } else {
                high := ce_unsigned_high(kc_tc_type(type, 14))
                fits = !(kc_tc_type(source, 7) != 0 && value.integer < 0) && (value.integer as u64) <= high
            }
            if !fits {
                ce_error(context, position, (kc_english() ? "integer outside the conversion range. Use value as T to wrap" : "целое число вне диапазона преобразования; по кругу — value as T"))
            }
        }
        out.integer = kc_const_width(type, value.integer)
    } else if kind == TcTypeKind.Enum && from == TcTypeKind.Int {
        if tc_enum_checked(type) && !tc_enum_member(type, source, value.integer) {
            ce_error(context, position, (kc_english() ? "no enum variant has this value" : "у enum нет такого значения"))
            return out
        }
        storage := kc_ce_type(type, 2) != 0 ? kc_ce_type(type, 2) : builtins.i32_id
        out.integer = kc_const_width(storage, value.integer)
    } else if kind == TcTypeKind.Float && from == TcTypeKind.Float {
        out.real = ce_round(type, value.real)
    }
    out.type = type
    return out
}

struct CeCursor {
    text, offset, length: int
}

fun ce_cursor(text: int) -> CeCursor = CeCursor{text: text, length: kc_cv_text_size(text)}

fun ce_next(cursor: *CeCursor) -> int {
    byte := kc_cv_text_byte(cursor.text, cursor.offset, cursor.length)
    if byte == 0 {
        return -1
    }
    cursor.offset += 1
    next := kc_cv_text_byte(cursor.text, cursor.offset, cursor.length)
    if byte == 192 && (next == 192 || next == 128) {
        byte = next == 128 ? 0 : 192
        cursor.offset += 1
    }
    return byte
}

fun ce_text_length(text: int) -> int {
    cursor := ce_cursor(text)
    count := 0
    for ce_next(*cursor) >= 0 {
        count += 1
    }
    return count
}

fun ce_text_byte(text, index: int) -> int {
    cursor := ce_cursor(text)
    at := index
    for {
        byte := ce_next(*cursor)
        if !(at > 0 && byte >= 0) {
            return byte
        }
        at -= 1
    }
}

fun ce_text_compare(left, right: int) -> int {
    a := ce_cursor(left)
    b := ce_cursor(right)
    for {
        first := ce_next(*a)
        second := ce_next(*b)
        if first != second {
            return first < second ? -1 : 1
        }
        if first < 0 {
            return 0
        }
    }
}

fun ce_equal(a, b: CeValue) -> bool {
    if a.type == 0 || b.type == 0 || a.count != b.count {
        return false
    }
    // A failed aggregate allocation has no readable payload.
    if a.count > 0 && (a.items == 0 || b.items == 0) {
        return false
    }
    if a.items != 0 || b.items != 0 {
        for index in 0..a.count {
            if !ce_equal(ce_read(kc_cv_item(a.items, index, a.count)), ce_read(kc_cv_item(b.items, index, b.count))) {
                return false
            }
        }
        return true
    }
    if tc_string(a.type) {
        if a.text == 0 || b.text == 0 {
            return false
        }
        return ce_text_compare(a.text, b.text) == 0
    }
    return tc_kind(a.type) == TcTypeKind.Float ? a.real == b.real : a.integer == b.integer
}

fun ce_binary(context, expression: int, a, b: CeValue) -> CeValue {
    return ce_binary_values(context, kc_tc_expr(expression, 2), LexKind(kc_tc_expr(expression, 1)), kc_cv_expression_position(expression), a, b)
}

fun ce_binary_values(context, type: int, op: LexKind, position: int, a, b: CeValue) -> CeValue {
    value := CeValue{type: type}
    if a.type == 0 || b.type == 0 || kc_cv_context(context, 3) != 0 {
        return value
    }
    compare := op == LexKind.Eq || op == LexKind.Ne || op == LexKind.Lt || op == LexKind.Le || op == LexKind.Gt || op == LexKind.Ge
    if op == LexKind.AndAnd || op == LexKind.OrOr {
        yes := op == LexKind.AndAnd ? a.integer != 0 && b.integer != 0 : a.integer != 0 || b.integer != 0
        value.integer = yes ? 1 : 0
        return value
    }
    if compare {
        yes := false
        if op == LexKind.Eq || op == LexKind.Ne {
            yes = ce_equal(a, b) == (op == LexKind.Eq)
        }
        else if tc_string(a.type) {
            order := ce_text_compare(a.text, b.text)
            yes = op == LexKind.Lt ? order < 0 : op == LexKind.Le ? order <= 0 : op == LexKind.Gt ? order > 0 : order >= 0
        } else if tc_kind(a.type) == TcTypeKind.Float {
            yes = op == LexKind.Lt ? a.real < b.real : op == LexKind.Le ? a.real <= b.real : op == LexKind.Gt ? a.real > b.real : a.real >= b.real
        }
        else if (tc_kind(a.type) == TcTypeKind.Int || tc_kind(a.type) == TcTypeKind.Enum) && kc_tc_type(a.type, 7) == 0 {
            left, right := a.integer as u64, b.integer as u64
            yes = op == LexKind.Lt ? left < right : op == LexKind.Le ? left <= right : op == LexKind.Gt ? left > right : left >= right
        } else {
            yes = op == LexKind.Lt ? a.integer < b.integer : op == LexKind.Le ? a.integer <= b.integer : op == LexKind.Gt ? a.integer > b.integer : a.integer >= b.integer
        }
        value.integer = yes ? 1 : 0
        return value
    }
    if tc_kind(value.type) == TcTypeKind.Float {
        if op == LexKind.Slash && b.real == 0.0 {
            nan := a.real == 0.0 || a.real != a.real
            negative := ((kc_cv_float_bits(a.real) ^ kc_cv_float_bits(b.real)) >> 63) != 0
            value.real = kc_cv_float_from_bits(nan ? u64(9221120237041090560) : negative ? u64(18442240474082181120) : u64(9218868437227405312))
            return value
        }
        switch op {
        case LexKind.Plus:
            value.real = a.real + b.real
        case LexKind.Minus:
            value.real = a.real - b.real
        case LexKind.Star:
            value.real = a.real * b.real
        case LexKind.Slash:
            value.real = a.real / b.real
        default:
            ce_error(context, position, (kc_english() ? "this floating-point operation is unavailable at compile time" : "эта дробная операция недоступна при сборке"))
        }
        value.real = ce_round(value.type, value.real)
        return value
    }
    if !tc_integer(value.type) {
        ce_error(context, position, (kc_english() ? "arithmetic on this type is unavailable during constant evaluation" : "арифметика этого типа недоступна при вычислении константы"))
        return value
    }
    strict := kc_cv_context(context, 5) != 0 || kc_cv_build_debug()
    checked := strict && kc_tc_type(value.type, 7) != 0
    high := ce_signed_high(kc_tc_type(value.type, 14))
    low := -high - 1
    switch op {
    case LexKind.Plus:
        if checked && ((b.integer > 0 && a.integer > high - b.integer) || (b.integer < 0 && a.integer < low - b.integer)) {
            ce_error(context, position, (kc_english() ? "addition overflow. Use +% for wrapping addition" : "переполнение сложения; для арифметики по кругу есть +%"))
        }
    case LexKind.Minus:
        if checked && ((b.integer < 0 && a.integer > high + b.integer) || (b.integer > 0 && a.integer < low + b.integer)) {
            ce_error(context, position, (kc_english() ? "subtraction overflow. Use -% for wrapping subtraction" : "переполнение вычитания; для арифметики по кругу есть -%"))
        }
    case LexKind.Star:
        if checked && a.integer != 0 && b.integer != 0 {
            overflow := a.integer > 0 ? (b.integer > 0 ? a.integer > high / b.integer : b.integer < low / a.integer) : (b.integer > 0 ? a.integer < low / b.integer : a.integer < high / b.integer)
            if overflow {
                ce_error(context, position, (kc_english() ? "multiplication overflow. Use *% for wrapping multiplication" : "переполнение умножения; для арифметики по кругу есть *%"))
            }
        }
    case LexKind.Slash, LexKind.Percent:
        if b.integer == 0 {
            ce_error(context, position, (kc_english() ? "division by zero" : "деление на ноль"))
            return value
        }
        if checked && op == LexKind.Slash && a.integer == low && b.integer == -1 {
            ce_error(context, position, (kc_english() ? "overflow in MIN / -1" : "переполнение MIN / -1"))
        }
    case LexKind.Shl, LexKind.Shr:
        if strict && (b.integer < 0 || b.integer >= kc_tc_type(value.type, 14)) {
            ce_error(context, position, (kc_english() ? "shift count outside the integer width" : "сдвиг вне диапазона ширины целого типа"))
            return value
        }
    default:
    }
    if result := ce_integer_binary(value.type, op, a.integer, b.integer) {
        value.integer = result
    } else {
        ce_error(context, position, (kc_english() ? "operation unavailable at compile time" : "операция недоступна при сборке"))
    }
    return value
}

fun ce_pointer_text(pointer: int) -> string {
    length := kc_ce_text_length(pointer, 3)
    out: string
    out.reserve(length)
    for index in 0..length {
        out.push(u8(kc_ce_text_byte(pointer, 3, index, length)))
    }
    return out
}

struct CeFlow {
    kind, target: int
    value: CeValue
}

@safe extern fun kc_cv_statement(statement, field: int) -> int

@safe extern fun kc_cv_procedure_position(procedure: int) -> int

@safe extern fun kc_cv_statement_position(statement: int) -> int

@safe extern fun kc_cv_expression_real(expression: int) -> f64

@safe extern fun kc_cv_expression_text(expression: int) -> int

@safe extern fun kc_cv_binding_new() -> int

@safe extern fun kc_cv_binding_free(bindings: int)

@safe extern fun kc_cv_binding_truncate(bindings, count: int)

@safe extern fun kc_cv_proc_problem(procedure: int) -> int

// Save indices, never pointers into the old aggregate. An earlier store can
// replace that aggregate, e.g. a, a[i] = other, x.
struct CeIndices {
    items: list[int]
    cursor: int
}

fun ce_capture_indices(context, bindings, expression: int, saved: *CeIndices) {
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Index || kind == ExprKind.Field {
        ce_capture_indices(context, bindings, kc_tc_expr(expression, 3), *saved)
        if kind == ExprKind.Index && kc_cv_context(context, 3) == 0 {
            index := ce_expression(context, bindings, kc_tc_expr(expression, 4))
            saved.items.push(index.integer)
        }
    }
}

fun ce_place(context, bindings, expression: int, saved: *CeIndices) -> int {
    position := kc_cv_expression_position(expression)
    if !ce_step(context, position) {
        return 0
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Ident {
        value := ce_local(bindings, kc_tc_expr(expression, 8))
        if value == 0 {
            ce_error(context, position, (kc_english() ? "a compile-time function may only modify its own locals" : "при сборке функция может менять только свои локальные переменные"))
        }
        return value
    }
    if kind == ExprKind.Field || kind == ExprKind.Index {
        base := ce_place(context, bindings, kc_tc_expr(expression, 3), *saved)
        if base == 0 || kc_cv_context(context, 3) != 0 {
            return 0
        }
        index := kc_tc_expr(expression, 26)
        if kind == ExprKind.Index {
            if saved.items.len == 0 {
                index = ce_expression(context, bindings, kc_tc_expr(expression, 4)).integer
            } else {
                index = saved.items[saved.cursor]
                saved.cursor += 1
            }
        }
        value := ce_read(base)
        if index < 0 || (index as u64) >= (value.count as u64) {
            ce_error(context, position, (kc_english() ? "index {index} outside bounds 0..{value.count - 1}" : "индекс {index} вне границ 0..{value.count - 1}"))
            return 0
        }
        return kc_cv_item(value.items, index, value.count)
    }
    ce_error(context, position, (kc_english() ? "cannot modify this location during constant evaluation" : "это место нельзя менять при вычислении константы"))
    return 0
}

fun ce_call(context, bindings, expression: int) -> CeValue {
    value := CeValue{type: kc_tc_expr(expression, 2)}
    position := kc_cv_expression_position(expression)
    call := tc_call_kind(expression)
    if call == CallKind.Convert || call == CallKind.TypeIs {
        if call == CallKind.TypeIs {
            for index in 0..kc_tc_expr(expression, 12) {
                if kc_cv_context(context, 3) != 0 {
                    break
                }
                _ = ce_expression(context, bindings, kc_tc_item(0, expression, index))
            }
            value.integer = kc_tc_expr(expression, 31)
            return value
        }
        if value.type == builtins.text_view && kc_tc_expr(expression, 12) == 1 && !tc_string(kc_tc_expr(kc_tc_item(0, expression, 0), 2)) {
            ce_error(context, position, (kc_english() ? "converting an array or pointer to a string requires runtime evaluation" : "преобразование массива или указателя в строку требует выполнения программы"))
            return value
        }
        if kc_tc_expr(expression, 12) == 1 {
            return ce_coerce(context, ce_expression(context, bindings, kc_tc_item(0, expression, 0)), value.type, position, false)
        }
    }
    if call == CallKind.SizeOf {
        if integer := ce_integer(expression, 0) {
            value.integer = integer
        } else {
            ce_error(context, position, (kc_english() ? "size or alignment unknown at compile time" : "размер или выравнивание этого типа не известны при сборке"))
        }
        return value
    }
    if call == CallKind.Len && kc_tc_expr(expression, 12) == 1 {
        argument := ce_expression(context, bindings, kc_tc_item(0, expression, 0))
        value.integer = argument.type != 0 && tc_string(argument.type) ? ce_text_length(argument.text) : argument.count
        return value
    }
    if call == CallKind.Assert && kc_tc_expr(expression, 12) != 0 {
        if ce_expression(context, bindings, kc_tc_item(0, expression, 0)).integer == 0 {
            ce_error(context, position, (kc_english() ? "compile-time assertion failed" : "assert не выполнен при сборке"))
        }
        return value
    }
    procedure := kc_tc_expr(expression, 7)
    if call != CallKind.Proc || procedure == 0 || kc_tc_proc(procedure, 5) != 0 || kc_tc_expr(expression, 37) != kc_tc_proc(procedure, 6) {
        ce_error(context, position, (kc_english() ? "expected a pure Kontur function. I/O and extern calls are unavailable" : "нужна чистая функция Kontur; I/O и extern недоступны"))
        return value
    }
    count := kc_tc_proc(procedure, 6)
    arguments := ce_allocate(context, count, kc_cv_value_size(), position)
    if arguments == 0 {
        return value
    }
    order := tc_call_argument_order(expression, procedure)
    for index in &order {
        if kc_cv_context(context, 3) != 0 {
            break
        }
        if index >= kc_tc_expr(expression, 37) || kc_tc_item(1, expression, index) == 0 {
            ce_error(context, position, (kc_english() ? "missing function argument" : "не хватает аргумента функции"))
            return value
        }
        ce_write(kc_cv_item(arguments, index, count), ce_expression(context, bindings, kc_tc_item(1, expression, index)))
    }
    order = {}
    if kc_cv_context(context, 3) != 0 {
        return value
    }
    depth := kc_cv_context(context, 1) + 1
    kc_cv_context_write(context, 1, depth)
    if depth > 128 {
        ce_error(context, position, (kc_english() ? "exceeded the limit of 128 nested calls" : "превышен предел 128 вложенных вызовов"))
        return value
    }
    if !ce_prepare_procedure(procedure) {
        problem := kc_cv_proc_problem(procedure) != 0 ? ce_pointer_text(kc_cv_proc_problem(procedure)) : (kc_english() ? "cannot evaluate this function at compile time" : "функция не может быть вычислена при сборке")
        ce_error(context, position, kc_cv_context(context, 4) != 0 ? "{tc_text(6, procedure)}: {problem}" : problem)
        kc_cv_context_write(context, 1, kc_cv_context(context, 1) - 1)
        return value
    }
    frame := kc_cv_binding_new()
    for index in 0..count {
        if kc_cv_context(context, 3) != 0 {
            break
        }
        ce_bind(context, frame, kc_tc_item(4, procedure, index), ce_coerce(context, ce_read(kc_cv_item(arguments, index, count)), kc_tc_parameter(procedure, index, 0), position, true), position)
    }
    flow := ce_statement(context, frame, kc_task_procedure(procedure, 0))
    kc_cv_binding_free(frame)
    kc_cv_context_write(context, 1, kc_cv_context(context, 1) - 1)
    result := kc_tc_proc(procedure, 1)
    if flow.kind != 1 && result != builtins.void_id {
        ce_error(context, kc_cv_procedure_position(procedure), (kc_english() ? "function ended without return" : "функция завершилась без return"))
    }
    return ce_coerce(context, flow.value, result, position, true)
}

fun ce_expression(context, bindings, expression: int) -> CeValue {
    value: CeValue
    if expression == 0 || !ce_step(context, kc_cv_expression_position(expression)) {
        return value
    }
    value.type = kc_tc_expr(expression, 2)
    position := kc_cv_expression_position(expression)
    left, right := kc_tc_expr(expression, 3), kc_tc_expr(expression, 4)
    switch tc_expr_kind(expression) {
    case ExprKind.Integer:
        value.integer = kc_tc_expr(expression, 17)
        if value.type != 0 && tc_kind(value.type) == TcTypeKind.Float {
            value.real = ce_integer_float(value.type, value.integer, true)
        }
        return value
    case ExprKind.Float:
        value.real = ce_round(value.type, kc_cv_expression_real(expression))
        return value
    case ExprKind.Boolean:
        value.integer = kc_tc_expr(expression, 31)
        return value
    case ExprKind.String:
        if kc_tc_expr(expression, 9) != 0 {
            ce_error(context, position, (kc_english() ? "string formatting is unavailable at compile time" : "форматирование строки недоступно при сборке"))
        }
        value.text = kc_cv_expression_text(expression)
        return value
    case ExprKind.Ident:
        local := ce_local(bindings, kc_tc_expr(expression, 8))
        if local != 0 {
            return ce_read(local)
        }
        if kc_tc_expr(expression, 15) >= 0 && value.type != 0 && tc_kind(value.type) == TcTypeKind.Enum {
            value.integer = kc_tc_item(7, value.type, kc_tc_expr(expression, 15))
            return value
        }
        symbol := kc_tc_expr(expression, 8)
        if symbol == 0 {
            symbol = kc_typecheck_lookup_ident(expression)
        }
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant && kc_tc_symbol(symbol, 20) != 0 {
            initializer := ce_initializer(symbol, kc_cv_context(context, 5) != 0)
            if initializer == 0 {
                // A failed declaration already has its primary diagnostic.
                kc_cv_context_write(context, 3, 1)
                return value
            }
            depth := kc_cv_context(context, 1) + 1
            kc_cv_context_write(context, 1, depth)
            if depth > 128 {
                ce_error(context, position, (kc_english() ? "constant nesting limit exceeded" : "превышен предел вложенных констант"))
                return value
            }
            value = ce_expression(context, bindings, initializer)
            kc_cv_context_write(context, 1, kc_cv_context(context, 1) - 1)
            return value
        }
        ce_error(context, position, symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global ? (kc_english() ? "cannot read a mutable global at compile time" : "чтение изменяемой глобальной переменной запрещено при сборке") : (kc_english() ? "variable value unknown at compile time" : "значение переменной не известно при сборке"))
        return value
    case ExprKind.Call:
        return ce_call(context, bindings, expression)
    case ExprKind.Cast:
        return ce_coerce(context, ce_expression(context, bindings, left), value.type, position, true)
    case ExprKind.Unary:
        value = ce_expression(context, bindings, left)
        if kc_cv_context(context, 3) != 0 {
            return value
        }
        value.type = kc_tc_expr(expression, 2)
        op := LexKind(kc_tc_expr(expression, 1))
        if op == LexKind.Bang {
            value.integer = value.integer == 0 ? 1 : 0
        }
        else if op == LexKind.Tilde {
            value.integer = kc_const_width(value.type, ~value.integer)
        }
        else if op == LexKind.Minus {
            if tc_kind(value.type) == TcTypeKind.Float {
                value.real = -value.real
            }
            else {
                minimum := -ce_signed_high(kc_tc_type(value.type, 14)) - 1
                if (kc_cv_context(context, 5) != 0 || kc_cv_build_debug()) && kc_tc_type(value.type, 7) != 0 && value.integer == minimum && tc_expr_kind(left) != ExprKind.Integer {
                    ce_error(context, position, (kc_english() ? "unary negation overflow" : "переполнение унарного минуса"))
                }
                value.integer = kc_const_width(value.type, (u64(0) -% (value.integer as u64)) as int)
            }
        } else if op != LexKind.Plus {
            ce_error(context, position, (kc_english() ? "addresses and pointers are unavailable at compile time" : "адреса и указатели недоступны при сборке"))
        }
        return value
    case ExprKind.Binary:
        first := ce_expression(context, bindings, left)
        if kc_cv_context(context, 3) != 0 {
            return value
        }
        op := LexKind(kc_tc_expr(expression, 1))
        if (op == LexKind.AndAnd && first.integer == 0) || (op == LexKind.OrOr && first.integer != 0) {
            value.integer = first.integer != 0 ? 1 : 0
            return value
        }
        second := ce_expression(context, bindings, right)
        return ce_binary(context, expression, first, second)
    case ExprKind.Switch:
        count := kc_cv_binding_count(bindings)
        symbol := kc_tc_expr(expression, 8)
        ce_bind(context, bindings, symbol, ce_zero(context, value.type, position), position)
        _ = ce_statement(context, bindings, kc_tc_expr(expression, 16))
        selected := ce_local(bindings, symbol)
        if selected != 0 {
            value = ce_read(selected)
        }
        kc_cv_binding_truncate(bindings, count)
        return value
    case ExprKind.Conditional:
        condition := ce_expression(context, bindings, kc_tc_expr(expression, 5))
        return ce_expression(context, bindings, condition.integer != 0 ? left : right)
    case ExprKind.Literal:
        value = ce_zero(context, value.type, position)
        if kc_cv_context(context, 3) != 0 {
            return value
        }
        for index in 0..kc_tc_expr(expression, 12) {
            if kc_cv_context(context, 3) != 0 {
                break
            }
            field := index
            argument := kc_tc_item(0, expression, index)
            if tc_kind(value.type) == TcTypeKind.Struct || tc_kind(value.type) == TcTypeKind.Tuple {
                for full in 0..kc_tc_expr(expression, 37) {
                    if kc_tc_item(1, expression, full) == argument {
                        field = full
                    }
                }
            }
            if field >= value.count {
                ce_error(context, position, (kc_english() ? "too many elements in constant value" : "слишком много элементов постоянного значения"))
                return value
            }
            item := ce_expression(context, bindings, argument)
            type := tc_kind(value.type) == TcTypeKind.Array ? kc_tc_type(value.type, 1) : kc_ce_field(value.type, field, 0)
            ce_write(kc_cv_item(value.items, field, value.count), ce_copy(context, ce_coerce(context, item, type, position, true), position))
        }
        return value
    case ExprKind.Field:
        if kc_tc_expr(expression, 15) >= 0 && value.type != 0 && tc_kind(value.type) == TcTypeKind.Enum {
            value.integer = kc_tc_item(7, value.type, kc_tc_expr(expression, 15))
            return value
        }
        base := ce_expression(context, bindings, left)
        if kc_cv_context(context, 3) != 0 {
            return value
        }
        field := kc_tc_expr(expression, 26)
        if field >= 0 && field < base.count {
            return ce_read(kc_cv_item(base.items, field, base.count))
        }
        if ce_text_matches(expression, 0, "len") {
            value.integer = base.type != 0 && tc_string(base.type) ? ce_text_length(base.text) : base.count
            return value
        }
        ce_error(context, position, (kc_english() ? "field unavailable during constant evaluation" : "это поле недоступно при вычислении константы"))
        return value
    case ExprKind.Index:
        base := ce_expression(context, bindings, left)
        index := ce_expression(context, bindings, right)
        if kc_cv_context(context, 3) != 0 {
            return value
        }
        count := tc_string(base.type) ? ce_text_length(base.text) : base.count
        if index.integer < 0 || (index.integer as u64) >= (count as u64) {
            ce_error(context, position, (kc_english() ? "index {index.integer} outside bounds 0..{count - 1}" : "индекс {index.integer} вне границ 0..{count - 1}"))
            return value
        }
        if tc_string(base.type) {
            value.integer = ce_text_byte(base.text, index.integer)
            return value
        }
        return ce_read(kc_cv_item(base.items, index.integer, base.count))
    default:
        ce_error(context, position, (kc_english() ? "unsupported construct during constant evaluation" : "эта конструкция не поддерживается при вычислении константы"))
        return value
    }
}

fun ce_assignment_operator(op: LexKind) -> LexKind {
    switch op {
    case LexKind.PlusAssign:
        return LexKind.Plus
    case LexKind.MinusAssign:
        return LexKind.Minus
    case LexKind.StarAssign:
        return LexKind.Star
    case LexKind.SlashAssign:
        return LexKind.Slash
    case LexKind.PercentAssign:
        return LexKind.Percent
    case LexKind.AmpAssign:
        return LexKind.Amp
    case LexKind.PipeAssign:
        return LexKind.Pipe
    case LexKind.CaretAssign:
        return LexKind.Caret
    case LexKind.ShlAssign:
        return LexKind.Shl
    case LexKind.ShrAssign:
        return LexKind.Shr
    case LexKind.PlusWrapAssign:
        return LexKind.PlusWrap
    case LexKind.MinusWrapAssign:
        return LexKind.MinusWrap
    default:
        return LexKind.StarWrap
    }
}

fun ce_statement(context, bindings, statement: int) -> CeFlow {
    flow: CeFlow
    if statement == 0 || !ce_step(context, kc_cv_statement_position(statement)) {
        return flow
    }
    position := kc_cv_statement_position(statement)
    kind := StmtKind(kc_task_statement(statement, 0))
    expression := kc_task_statement(statement, 1)
    switch kind {
    case StmtKind.Block:
        count := kc_cv_binding_count(bindings)
        for index in 0..kc_task_statement(statement, 11) {
            if kc_cv_context(context, 3) != 0 || flow.kind != 0 {
                break
            }
            flow = ce_statement(context, bindings, kc_task_item(5, statement, index))
        }
        kc_cv_binding_truncate(bindings, count)
        return flow
    case StmtKind.Variable, StmtKind.Assign:
        count := kind == StmtKind.Variable ? kc_task_statement(statement, 3) : kc_task_statement(statement, 4)
        operation := LexKind(kc_cv_statement(statement, 1))
        shift := kind == StmtKind.Assign && (operation == LexKind.ShlAssign || operation == LexKind.ShrAssign)
        tuple := count > 1 && kc_task_statement(statement, 2) == 1 && tc_kind(kc_tc_expr(kc_task_item(1, statement, 0), 2)) == TcTypeKind.Tuple
        values := ce_allocate(context, count, kc_cv_value_size(), position)
        if values == 0 {
            return flow
        }
        saved: CeIndices
        if kind == StmtKind.Assign && count > 1 {
            for index in 0..count {
                ce_capture_indices(context, bindings, kc_task_item(2, statement, index), *saved)
                if kc_cv_context(context, 3) != 0 {
                    return flow
                }
            }
        }
        combined: CeValue
        if tuple {
            combined = ce_expression(context, bindings, kc_task_item(1, statement, 0))
        }
        for index in 0..count {
            if kc_cv_context(context, 3) != 0 {
                break
            }
            type := kind == StmtKind.Variable ? kc_tc_symbol(kc_task_item(13, statement, index), 1) : kc_tc_expr(kc_task_item(2, statement, index), 2)
            value := tuple ? ce_read(kc_cv_item(combined.items, index, combined.count)) : index < kc_task_statement(statement, 2) ? ce_expression(context, bindings, kc_task_item(1, statement, index)) : ce_zero(context, type, position)
            if !shift {
                value = ce_coerce(context, value, type, position, true)
            }
            ce_write(kc_cv_item(values, index, count), ce_copy(context, value, position))
        }
        for index in 0..count {
            if kc_cv_context(context, 3) != 0 {
                break
            }
            value := ce_read(kc_cv_item(values, index, count))
            if kind == StmtKind.Variable {
                ce_bind(context, bindings, kc_task_item(13, statement, index), value, position)
            }
            else {
                place := kc_task_item(2, statement, index)
                if tc_expr_kind(place) == ExprKind.Ident && ce_text_matches(place, 0, "_") {
                    continue
                }
                destination := ce_place(context, bindings, place, *saved)
                if destination == 0 {
                    break
                }
                if operation != LexKind.Assign {
                    value = ce_binary_values(context, kc_cv_read(destination, 0), ce_assignment_operator(operation), position, ce_read(destination), value)
                }
                ce_write(destination, value)
            }
        }
        return flow
    case StmtKind.Expression:
        _ = ce_expression(context, bindings, expression)
        return flow
    case StmtKind.If:
        condition := ce_expression(context, bindings, expression)
        if kc_cv_context(context, 3) == 0 {
            return ce_statement(context, bindings, condition.integer != 0 ? kc_task_statement(statement, 12) : kc_task_statement(statement, 13))
        }
        return flow
    case StmtKind.While:
        for kc_cv_context(context, 3) == 0 && ce_step(context, position) {
            if expression != 0 && ce_expression(context, bindings, expression).integer == 0 {
                break
            }
            flow = ce_statement(context, bindings, kc_task_statement(statement, 8))
            if flow.kind == 1 || ((flow.kind == 2 || flow.kind == 3) && flow.target != 0 && flow.target != statement) {
                return flow
            }
            if flow.kind == 2 {
                break
            }
            flow = CeFlow{}
        }
        return CeFlow{}
    case StmtKind.Range:
        iterator := kc_task_statement(statement, 7)
        range := iterator != 0 && tc_expr_kind(iterator) == ExprKind.Range
        collection, lower, upper: CeValue
        if range {
            lower = ce_expression(context, bindings, kc_tc_expr(iterator, 3))
            upper = ce_expression(context, bindings, kc_tc_expr(iterator, 4))
        }
        else {
            collection = ce_expression(context, bindings, iterator)
        }
        count := kc_cv_binding_count(bindings)
        index := range ? lower.integer : 0
        unsigned := range && lower.type != 0 && tc_kind(lower.type) == TcTypeKind.Int && kc_tc_type(lower.type, 7) == 0
        for kc_cv_context(context, 3) == 0 && ce_step(context, position) {
            inclusive := kc_tc_expr(iterator, 40) != 0
            inside := range ? unsigned ? ((index as u64) < (upper.integer as u64) || (inclusive && index == upper.integer)) : (index < upper.integer || (inclusive && index == upper.integer)) : (index as u64) < (collection.count as u64)
            if !inside {
                break
            }
            item := CeValue{type: range ? lower.type : kc_tc_type(collection.type, 1), integer: index}
            if !range {
                item = ce_read(kc_cv_item(collection.items, index, collection.count))
            }
            ce_bind(context, bindings, kc_cv_statement(statement, 2), item, position)
            ce_bind(context, bindings, kc_cv_statement(statement, 3), CeValue{type: builtins.int_id, integer: index}, position)
            flow = ce_statement(context, bindings, kc_task_statement(statement, 8))
            if flow.kind == 1 || ((flow.kind == 2 || flow.kind == 3) && flow.target != 0 && flow.target != statement) {
                kc_cv_binding_truncate(bindings, count)
                return flow
            }
            if flow.kind == 2 || (range && inclusive && index == upper.integer) {
                break
            }
            flow = CeFlow{}
            index = ((index as u64) +% u64(1)) as int
        }
        kc_cv_binding_truncate(bindings, count)
        return CeFlow{}
    case StmtKind.Switch:
        subject := ce_expression(context, bindings, expression)
        selected, fallback := 0, 0
        for index in 0..kc_task_statement(statement, 6) {
            if kc_cv_context(context, 3) != 0 || selected != 0 {
                break
            }
            clause := kc_task_item(3, statement, index)
            if kc_task_clause(clause, 1) == 0 {
                fallback = clause
            }
            for choice in 0..kc_task_clause(clause, 1) {
                if selected != 0 {
                    break
                }
                test := kc_task_item(6, clause, choice)
                if tc_expr_kind(test) == ExprKind.Range {
                    start := ce_expression(context, bindings, kc_tc_expr(test, 3))
                    end := ce_expression(context, bindings, kc_tc_expr(test, 4))
                    unsigned := tc_kind(subject.type) == TcTypeKind.Int && kc_tc_type(subject.type, 7) == 0
                    inclusive := kc_tc_expr(test, 40) != 0
                    inside := unsigned ? (subject.integer as u64) >= (start.integer as u64) && ((subject.integer as u64) < (end.integer as u64) || (inclusive && subject.integer == end.integer)) : subject.integer >= start.integer && (subject.integer < end.integer || (inclusive && subject.integer == end.integer))
                    if inside {
                        selected = clause
                    }
                } else if ce_equal(subject, ce_expression(context, bindings, test)) {
                    selected = clause
                }
            }
        }
        if selected == 0 {
            selected = fallback
        }
        count := kc_cv_binding_count(bindings)
        if selected != 0 {
            for index in 0..kc_task_clause(selected, 2) {
                if kc_cv_context(context, 3) != 0 || flow.kind != 0 {
                    break
                }
                flow = ce_statement(context, bindings, kc_task_item(7, selected, index))
            }
        }
        kc_cv_binding_truncate(bindings, count)
        return flow
    case StmtKind.Return:
        flow.kind = 1
        count := kc_task_statement(statement, 10)
        if count == 1 {
            flow.value = ce_expression(context, bindings, kc_task_item(4, statement, 0))
        }
        else if count > 1 {
            types: list[int]
            for index in 0..count {
                types.push(kc_tc_expr(kc_task_item(4, statement, index), 2))
            }
            type := ti_tuple(&types)
            flow.value = ce_zero(context, type, position)
            for index in 0..count {
                if kc_cv_context(context, 3) != 0 {
                    break
                }
                ce_write(kc_cv_item(flow.value.items, index, flow.value.count), ce_expression(context, bindings, kc_task_item(4, statement, index)))
            }
        } else {
            flow.value.type = builtins.void_id
        }
        return flow
    case StmtKind.Break, StmtKind.Continue:
        flow.kind = kind == StmtKind.Break ? 2 : 3
        flow.target = kc_cv_statement(statement, 4)
        return flow
    default:
        ce_error(context, position, (kc_english() ? "statement unavailable at compile time" : "эта инструкция недоступна при сборке"))
        return flow
    }
}

@safe extern fun kc_cv_proc(procedure, field: int) -> int

@safe extern fun kc_cv_proc_write(procedure, field, value: int)

@safe extern fun kc_cv_parameter_position(procedure, index: int) -> int

@safe extern fun kc_cv_problem(procedure, position, text: int)

fun ce_invalid(procedure, position: int, message: &string) -> bool {
    if procedure != 0 && kc_cv_proc_problem(procedure) == 0 {
        kc_cv_problem(procedure, position, tc_native_text(message))
    }
    return false
}

fun ce_validate_expression(procedure, expression: int) -> bool {
    if expression == 0 {
        return true
    }
    type := kc_tc_expr(expression, 2)
    kind := tc_expr_kind(expression)
    position := kc_cv_expression_position(expression)
    valid := true
    if type != 0 && !ce_value_type(type) && kind != ExprKind.Range {
        return ce_invalid(procedure, position, (kc_english() ? "expected numbers, bool, enums, string views, fixed arrays or structs of those types" : "значения должны быть числами, bool, enum, строковыми видами, фиксированными массивами или структурами из них"))
    }
    switch kind {
    case ExprKind.Switch:
        return ce_validate_statement(procedure, kc_tc_expr(expression, 16))
    case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean:
        return true
    case ExprKind.String:
        return kc_tc_expr(expression, 9) == 0 || ce_invalid(procedure, position, (kc_english() ? "string formatting unavailable" : "форматирование строк недоступно"))
    case ExprKind.Ident:
        symbol := kc_tc_expr(expression, 8)
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global {
            return ce_invalid(procedure, position, (kc_english() ? "cannot read or write a global variable" : "чтение или изменение глобальной переменной запрещено"))
        }
        if procedure == 0 && kc_tc_expr(expression, 15) < 0 && (symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Constant) {
            return false
        }
        return true
    case ExprKind.Unary:
        if LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp {
            return ce_invalid(procedure, position, (kc_english() ? "addresses and mutable borrows are unavailable" : "адреса и изменяемые заимствования недоступны"))
        }
    case ExprKind.Call:
        call := tc_call_kind(expression)
        if call == CallKind.Proc {
            callee := kc_tc_expr(expression, 7)
            if callee == 0 || kc_tc_proc(callee, 5) != 0 {
                return ce_invalid(procedure, position, (kc_english() ? "extern calls are unavailable" : "вызов extern недоступен"))
            }
            for index in 0..kc_tc_expr(expression, 37) {
                valid = ce_validate_expression(procedure, kc_tc_item(1, expression, index)) && valid
            }
            return valid
        }
        if call == CallKind.SizeOf {
            return true
        }
        if call == CallKind.Convert && type == builtins.text_view && kc_tc_expr(expression, 12) == 1 && !tc_string(kc_tc_expr(kc_tc_item(0, expression, 0), 2)) {
            return ce_invalid(procedure, position, (kc_english() ? "converting an array or pointer to a string requires runtime evaluation" : "преобразование массива или указателя в строку требует выполнения программы"))
        }
        if call != CallKind.Convert && call != CallKind.Len && call != CallKind.TypeIs && call != CallKind.Assert {
            return ce_invalid(procedure, position, (kc_english() ? "unsupported built-in operation. I/O, allocation and external calls are forbidden" : "эта встроенная операция недоступна; I/O, выделение памяти и внешние вызовы запрещены"))
        }
        for index in 0..kc_tc_expr(expression, 12) {
            valid = ce_validate_expression(procedure, kc_tc_item(0, expression, index)) && valid
        }
        return valid
    case ExprKind.Field:
        if kc_tc_expr(expression, 15) >= 0 {
            return true
        }
    case ExprKind.Index:
        right := kc_tc_expr(expression, 4)
        if right != 0 && tc_expr_kind(right) == ExprKind.Range {
            return ce_invalid(procedure, position, (kc_english() ? "slices unavailable. Index a fixed array instead" : "срезы недоступны: используйте индексы фиксированного массива"))
        }
    case ExprKind.Binary, ExprKind.Conditional, ExprKind.Cast, ExprKind.Literal, ExprKind.Range:
    default:
        return ce_invalid(procedure, position, (kc_english() ? "construct unavailable during constant evaluation" : "эта конструкция недоступна при вычислении констант"))
    }
    valid = ce_validate_expression(procedure, kc_tc_expr(expression, 3)) && valid
    valid = ce_validate_expression(procedure, kc_tc_expr(expression, 4)) && valid
    valid = ce_validate_expression(procedure, kc_tc_expr(expression, 5)) && valid
    for index in 0..kc_tc_expr(expression, 12) {
        valid = ce_validate_expression(procedure, kc_tc_item(0, expression, index)) && valid
    }
    return valid
}

fun ce_validate_statement(procedure, statement: int) -> bool {
    if statement == 0 {
        return true
    }
    position := kc_cv_statement_position(statement)
    if kc_task_statement(statement, 9) != 0 || kc_cv_statement(statement, 10) != 0 || kc_cv_statement(statement, 11) != 0 || kc_task_statement(statement, 5) != 0 {
        return ce_invalid(procedure, position, (kc_english() ? "parallel, unsafe, lock and arenas are unavailable" : "parallel, unsafe, lock и арены недоступны"))
    }
    valid := true
    expression := kc_task_statement(statement, 1)
    switch StmtKind(kc_task_statement(statement, 0)) {
    case StmtKind.Block:
        for index in 0..kc_task_statement(statement, 11) {
            valid = ce_validate_statement(procedure, kc_task_item(5, statement, index)) && valid
        }
        return valid
    case StmtKind.If:
        if kc_cv_statement(statement, 6) != 0 {
            return ce_invalid(procedure, position, (kc_english() ? "if with a value binding is unavailable" : "if с извлечением значения недоступен"))
        }
        valid = ce_validate_expression(procedure, expression)
        condition := kc_cv_statement(statement, 5)
        if condition != 0 {
            return ce_validate_statement(procedure, condition == 2 ? kc_task_statement(statement, 12) : kc_task_statement(statement, 13)) && valid
        }
        return ce_validate_statement(procedure, kc_task_statement(statement, 12)) && ce_validate_statement(procedure, kc_task_statement(statement, 13)) && valid
    case StmtKind.Range:
        iterator := kc_task_statement(statement, 7)
        if kc_cv_statement(statement, 7) != 0 || kc_cv_statement(statement, 8) != 0 || iterator == 0 || (tc_expr_kind(iterator) != ExprKind.Range && (kc_tc_expr(iterator, 2) == 0 || tc_kind(kc_tc_expr(iterator, 2)) != TcTypeKind.Array)) {
            return ce_invalid(procedure, position, (kc_english() ? "iterate over an integer range or a fixed array without &" : "цикл — по целому диапазону или фиксированному массиву, без &"))
        }
        valid = ce_validate_expression(procedure, iterator)
        return ce_validate_statement(procedure, kc_task_statement(statement, 8)) && valid
    case StmtKind.While:
        valid = ce_validate_expression(procedure, expression)
        return ce_validate_statement(procedure, kc_task_statement(statement, 8)) && valid
    case StmtKind.Switch:
        if kc_cv_statement(statement, 6) != 0 || kc_cv_statement(statement, 13) != 0 || kc_cv_statement(statement, 14) != 0 {
            return ce_invalid(procedure, position, (kc_english() ? "switch supports only numbers, bool, enums and strings" : "switch поддерживает только числа, bool, enum и строки"))
        }
        valid = ce_validate_expression(procedure, expression)
        for index in 0..kc_task_statement(statement, 6) {
            clause := kc_task_item(3, statement, index)
            for choice in 0..kc_task_clause(clause, 1) {
                valid = ce_validate_expression(procedure, kc_task_item(6, clause, choice)) && valid
            }
            for child in 0..kc_task_clause(clause, 2) {
                valid = ce_validate_statement(procedure, kc_task_item(7, clause, child)) && valid
            }
        }
        return valid
    case StmtKind.Variable:
        for index in 0..kc_task_statement(statement, 3) {
            if !ce_value_type(kc_tc_symbol(kc_task_item(13, statement, index), 1)) {
                valid = ce_invalid(procedure, position, (kc_english() ? "local type unsupported during constant evaluation" : "локальный тип не поддерживается при вычислении констант")) && valid
            }
        }
    case StmtKind.Assign:
        for index in 0..kc_task_statement(statement, 4) {
            valid = ce_validate_expression(procedure, kc_task_item(2, statement, index)) && valid
        }
    case StmtKind.Expression:
        return ce_validate_expression(procedure, expression)
    case StmtKind.Return:
        for index in 0..kc_task_statement(statement, 10) {
            valid = ce_validate_expression(procedure, kc_task_item(4, statement, index)) && valid
        }
        return valid
    case StmtKind.Break, StmtKind.Continue:
        return true
    default:
        return ce_invalid(procedure, position, (kc_english() ? "defer, select and other effects are unavailable" : "defer, select и другие действия недоступны"))
    }
    for index in 0..kc_task_statement(statement, 2) {
        valid = ce_validate_expression(procedure, kc_task_item(1, statement, index)) && valid
    }
    return valid
}

fun ce_validate_procedure(procedure: int) -> bool {
    position := kc_cv_procedure_position(procedure)
    if kc_tc_proc(procedure, 5) != 0 || kc_task_procedure(procedure, 0) == 0 {
        return ce_invalid(procedure, position, (kc_english() ? "expected a Kontur function body. Extern declarations are forbidden" : "нужно тело процедуры Kontur, extern запрещён"))
    }
    valid := true
    if !ce_value_type(kc_tc_proc(procedure, 1)) {
        valid = ce_invalid(procedure, position, (kc_english() ? "return type unsupported during constant evaluation" : "тип результата не поддерживается при вычислении констант"))
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        if ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Mutate || kc_tc_parameter(procedure, index, 2) != 0 || !ce_value_type(kc_tc_parameter(procedure, index, 0)) {
            valid = ce_invalid(procedure, kc_cv_parameter_position(procedure, index), (kc_english() ? "expected a supported value or view parameter without & or .." : "параметр — поддерживаемое значение или view, без & и ..")) && valid
        }
    }
    valid = ce_validate_statement(procedure, kc_task_procedure(procedure, 0)) && valid
    return valid
}

@safe extern fun kc_cv_checker_snapshot() -> int

@safe extern fun kc_cv_checker_clear(field: int)

@safe extern fun kc_cv_checker_keep(snapshot, field: int)

@safe extern fun kc_cv_checker_restore(snapshot: int)

@safe extern fun kc_cv_proc_problem_position(procedure: int) -> int

fun ce_check_body(procedure: int) {
    saved := kc_cv_checker_snapshot()
    previous_loan := loan_frame
    previous_moves := mv_active.take()
    for field in 3..15 {
        kc_cv_checker_clear(field)
    }
    sp_enter(kc_tc_proc(procedure, 4))
    scope := kc_tc_proc(procedure, 18)
    if scope != 0 {
        tc_set_context(19, scope)
    }
    if kc_tc_proc(procedure, 1) == 0 {
        kc_typecheck_signature(procedure)
    }
    if kc_cv_proc(procedure, 2) == 3 {
        kc_cv_proc_write(procedure, 2, 0)
    }
    incremental := ir_settings.check_leaves
    required := ir_settings.require_body
    ir_settings.check_leaves = false
    ir_settings.require_body = true
    // Shared checker body pass; its hosted entry is owned by the statement port.
    kc_check_procedure_body(procedure)
    ir_settings.check_leaves = incremental
    ir_settings.require_body = required
    for field in 0..26 {
        kc_cv_checker_keep(saved, field)
    }
    kc_cv_checker_restore(saved)
    loan_frame = previous_loan
    mv_active = previous_moves.take()
}

fun ce_problem_copy(destination, position: int, message: &string) {
    kc_cv_problem(destination, position, tc_native_text(message))
}

fun ce_prepare_procedure(procedure: int) -> bool {
    if procedure == 0 {
        return false
    }
    if kc_cv_proc(procedure, 0) >= 2 {
        return kc_cv_proc(procedure, 0) == 2
    }
    pending: list[int] = {procedure}
    seen: map[int, bool]
    seen[procedure] = true
    valid := true
    index := 0
    for index < pending.len {
        current := pending[index]
        index += 1
        if kc_cv_proc(current, 0) == 2 {
            continue
        }
        if kc_cv_proc(current, 2) == 1 || kc_tc_proc(current, 4) == 0 {
            valid = false
            break
        }
        if kc_cv_proc(current, 2) != 2 {
            ce_check_body(current)
        }
        if kc_cv_proc(current, 0) == 0 {
            kc_cv_proc_write(current, 0, ce_validate_procedure(current) ? 1 : 3)
        }
        if kc_cv_proc(current, 0) == 3 {
            problem := kc_cv_proc_problem(current)
            if procedure != current && problem != 0 {
                ce_problem_copy(procedure, kc_cv_proc_problem_position(current), "{tc_text(6, current)}: {ce_pointer_text(problem)}")
            }
            kc_cv_proc_write(procedure, 0, 3)
            valid = false
            break
        }
        for callee in 0..kc_task_procedure(current, 4) {
            target := kc_task_item(10, current, callee)
            if kc_cv_proc(target, 0) != 2 && !seen.has(target) {
                seen[target] = true
                pending.push(target)
            }
        }
    }
    if valid {
        for current in &pending {
            kc_cv_proc_write(current, 0, 2)
        }
    }
    return valid
}

@safe extern fun kc_cv_new_expression(kind, type, position: int) -> int

@safe extern fun kc_cv_expression_real_write(expression: int, real: f64)

@safe extern fun kc_cv_expression_text_write(expression, text: int)

@safe extern fun kc_cv_expression_static(expression: int, value: bool)

@safe extern fun kc_cv_real_text(real: f64) -> int

@safe extern fun kc_cv_literal_push(expression, item: int, full: bool)

@safe extern fun kc_cv_expression_end(expression, origin: int)

@safe extern fun kc_cv_context_new(origin: int, required, strict: bool) -> int

@safe extern fun kc_cv_context_free(context: int)

@safe extern fun kc_cv_fold(field, value: int, write: bool) -> int

fun ce_literal(value: CeValue, position: int) -> int {
    expression := kc_cv_new_expression(int(ExprKind.Integer), value.type, position)
    static := ti_is_field(value.type) || (tc_kind(value.type) == TcTypeKind.Array && ti_is_field(kc_tc_type(value.type, 1)))
    kc_cv_expression_static(expression, static)
    switch tc_kind(value.type) {
    case TcTypeKind.Int, TcTypeKind.Enum:
        kc_tc_expr_set(expression, 17, value.integer)
    case TcTypeKind.Float:
        kc_tc_expr_set(expression, 0, int(ExprKind.Float))
        kc_cv_expression_real_write(expression, value.real)
        kc_cv_expression_text_write(expression, kc_cv_real_text(value.real))
    case TcTypeKind.Bool:
        kc_tc_expr_set(expression, 0, int(ExprKind.Boolean))
        kc_tc_expr_set(expression, 31, value.integer != 0 ? 1 : 0)
    case TcTypeKind.Str:
        kc_tc_expr_set(expression, 0, int(ExprKind.String))
        kc_cv_expression_text_write(expression, value.text)
    case TcTypeKind.Array, TcTypeKind.Struct, TcTypeKind.Tuple:
        kc_tc_expr_set(expression, 0, int(ExprKind.Literal))
        for index in 0..value.count {
            item := ce_literal(ce_read(kc_cv_item(value.items, index, value.count)), position)
            kc_cv_literal_push(expression, item, tc_kind(value.type) != TcTypeKind.Array)
        }
    default:
    }
    return expression
}

fun ce_materialize(expression: int, required: bool) -> int {
    type := kc_tc_expr(expression, 2)
    if expression == 0 || type == 0 || !ce_value_type(type) {
        return 0
    }
    context := kc_cv_context_new(expression, required, !required)
    bindings := kc_cv_binding_new()
    value := ce_expression(context, bindings, expression)
    kc_cv_binding_free(bindings)
    if !required {
        _ = kc_cv_fold(0, kc_cv_fold(0, 0, false) + kc_cv_context(context, 0), true)
    }
    failed := kc_cv_context(context, 3) != 0
    kc_cv_context_free(context)
    if failed || value.type != type {
        return 0
    }
    literal := ce_literal(value, kc_cv_expression_position(expression))
    kc_cv_expression_end(literal, expression)
    return literal
}

fun ce_evaluate_integer(expression: int, invalid: int? = none) -> int? {
    if expression == 0 || !tc_integer(kc_tc_expr(expression, 2)) {
        return invalid
    }
    context := kc_cv_context_new(expression, true, true)
    bindings := kc_cv_binding_new()
    value := ce_expression(context, bindings, expression)
    kc_cv_binding_free(bindings)
    failed := kc_cv_context(context, 3) != 0
    kc_cv_context_free(context)
    if failed && kc_error_count() != 0 {
        return none
    }
    if failed || value.type == 0 || !tc_integer(value.type) || (kc_tc_type(value.type, 7) == 0 && (value.integer as u64) > u64(9223372036854775807)) {
        return invalid
    }
    return value.integer
}

fun ce_fold_call(call: int) -> int {
    type := kc_tc_expr(call, 2)
    procedure := kc_tc_expr(call, 7)
    if kc_cv_build_debug() || kc_cv_fold(1, 0, false) != 0 || procedure == 0 || kc_cv_proc(procedure, 0) == 3 || kc_tc_proc(procedure, 1) != type || kc_cv_proc(procedure, 2) != 2 {
        return 0
    }
    kind := tc_kind(type)
    if (kind != TcTypeKind.Int && kind != TcTypeKind.Float && kind != TcTypeKind.Bool && kind != TcTypeKind.Enum) || kc_cv_fold(0, 0, false) >= 1000000 || !ce_validate_expression(0, call) {
        return 0
    }
    return ce_materialize(call, false)
}

