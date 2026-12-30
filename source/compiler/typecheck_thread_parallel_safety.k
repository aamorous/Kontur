@safe extern fun kc_sf_current_parallel() -> int

@safe extern fun kc_sf_parallel(parallel_handle, field: int) -> int

@safe extern fun kc_sf_symbol(symbol, field: int) -> int

@safe extern fun kc_sf_path_via(path: int) -> int

@safe extern fun kc_sf_map(map_handle, key, value, mode: int) -> int

@safe extern fun kc_sf_capture(parallel_handle, symbol: int)

@safe extern fun kc_sf_statement(statement, field: int) -> int

@safe extern fun kc_sf_procedure(procedure, field, index: int) -> int

@safe extern fun kc_sf_seen(type_id: int, value, write: bool) -> bool

@safe extern fun kc_sf_transfer(index, field: int) -> int

@safe extern fun kc_sf_transfer_at(index: int) -> int

@safe extern fun kc_sf_transfer_clear()

@safe extern fun kc_sf_thread(record_handle, field: int) -> int

fun tc_parallel_outside(symbol: int) -> bool {
    parallel_handle := kc_sf_current_parallel()
    kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
    return parallel_handle != 0 && (kind == TcSymbolKind.Variable || kind == TcSymbolKind.Parameter) && kc_sf_symbol(symbol, 0) < kc_sf_parallel(parallel_handle, 1)
}

fun kc_typecheck_parallel_use(symbol, origin: int) {
    if TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global && kc_tc_symbol(symbol, 6) != 0 {
        tc_error(origin, (kc_english() ? "{tc_text(4, symbol)} is a mutable global. Pass a local value to avoid sharing it across parallel iterations" : "{tc_text(4, symbol)} — изменяемая глобальная: в parallel for её делили бы ядра; передайте значение в переменной"))
        return
    }
    parallel_handle := kc_sf_current_parallel()
    if tc_parallel_outside(symbol) && kc_sf_map(kc_sf_parallel(parallel_handle, 3), symbol, 0, 1) == 0 {
        _ = kc_sf_map(kc_sf_parallel(parallel_handle, 3), symbol, symbol, 2)
        kc_sf_capture(parallel_handle, symbol)
    }
}

fun kc_typecheck_parallel_mutation(expression, path, origin: int) {
    parallel_handle := kc_sf_current_parallel()
    root := kc_ep_read(0, path, 0)
    via := kc_sf_path_via(path)
    by_reference := kc_sf_parallel(parallel_handle, 7) != 0
    element_alias := via != 0 && via == kc_sf_parallel(parallel_handle, 8) && by_reference
    written := kc_sf_parallel(parallel_handle, 4)
    if root == 0 || !tc_parallel_outside(root) {
        if element_alias {
            _ = kc_sf_map(written, root, root, 2)
        }
        return
    }
    if element_alias {
        _ = kc_sf_map(written, root, root, 2)
        return
    }
    first := 0
    cursor := expression
    for cursor != 0 && (tc_expr_kind(cursor) == ExprKind.Field || tc_expr_kind(cursor) == ExprKind.Index) {
        if tc_expr_kind(cursor) == ExprKind.Index && tc_expr_kind(kc_tc_expr(cursor, 3)) == ExprKind.Ident {
            first = cursor
        }
        cursor = kc_tc_expr(cursor, 3)
    }
    type_id := kc_tc_symbol(root, 1)
    index := kc_sf_parallel(parallel_handle, 2)
    list_like := type_id != 0 && (tc_kind(type_id) == TcTypeKind.List || tc_kind(type_id) == TcTypeKind.Array)
    if first != 0 && kc_tc_expr(kc_tc_expr(first, 3), 8) == root && list_like && index != 0 && tc_expr_kind(kc_tc_expr(first, 4)) == ExprKind.Ident && kc_tc_expr(kc_tc_expr(first, 4), 8) == index {
        _ = kc_sf_map(written, root, root, 2)
        return
    }
    index_name := index != 0 ? tc_text(4, index) : "i"
    list_name := list_like ? tc_text(4, root) : "xs"
    sp_error(origin, (kc_english() ? "cannot modify {borrow_path_text(path)} across parallel iterations. Write only to {list_name}[{index_name}] (loop variable {index_name}), the current x in for x in *xs, or a private reduction such as sum +=" : "{borrow_path_text(path)} меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — {list_name}[{index_name}] ({index_name} — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)"))
}

fun kc_typecheck_parallel_reduction(symbol, kind, origin: int) {
    parallel_handle := kc_sf_current_parallel()
    kinds := kc_sf_parallel(parallel_handle, 6)
    previous := kc_sf_map(kinds, symbol, 0, 0)
    if previous != 0 && previous != kind {
        sp_error(origin, (kc_english() ? "{tc_text(4, symbol)} combines different reductions (+=, min, max) in the same parallel for" : "{tc_text(4, symbol)}: разные сборки (+=, min, max) в одном parallel for"))
    }
    _ = kc_sf_map(kc_sf_parallel(parallel_handle, 5), symbol, symbol, 2)
    _ = kc_sf_map(kinds, symbol, kind, 2)
}

fun kc_typecheck_minmax_reduction(place, value: int) -> int {
    symbol := kc_tc_expr(place, 8)
    procedure := kc_tc_expr(value, 7)
    if kc_sf_current_parallel() == 0 || tc_expr_kind(place) != ExprKind.Ident || symbol == 0 || !tc_parallel_outside(symbol) || !tc_numeric(kc_tc_expr(place, 2)) || tc_expr_kind(value) != ExprKind.Call || kc_tc_expr(value, 12) != 2 || procedure == 0 || kc_tc_proc(procedure, 4) == 0 || kc_call_package(kc_tc_proc(procedure, 4), 0, 0) == 0 {
        return 0
    }
    name := tc_text(6, procedure)
    kind := name == "min" ? 2 : (name == "max" ? 3 : 0)
    if kind == 0 {
        return 0
    }
    for index in 0..2 {
        argument := kc_tc_item(0, value, index)
        if tc_expr_kind(argument) == ExprKind.Ident && kc_tc_expr(argument, 8) == symbol {
            return kind
        }
    }
    return 0
}

fun tc_parallel_scan_statement(parallel_handle, statement: int) {
    if statement == 0 {
        return
    }
    for index in 0..kc_ca_statement(statement, 0, -1) {
        tc_parallel_scan_statement(parallel_handle, kc_ca_statement(statement, 0, index))
    }
    reduction := kc_sf_statement(statement, 0)
    for index in 0..kc_ca_statement(statement, 1, -1) {
        value := kc_ca_statement(statement, 1, index)
        if reduction > 1 && index == 0 {
            target := kc_tc_expr(kc_ca_statement(statement, 2, 0), 8)
            for child in 0..kc_tc_expr(value, 12) {
                argument := kc_tc_item(0, value, child)
                if tc_expr_kind(argument) != ExprKind.Ident || kc_tc_expr(argument, 8) != target {
                    tc_parallel_scan_expression(parallel_handle, argument, 0)
                }
            }
        } else {
            tc_parallel_scan_expression(parallel_handle, value, 0)
        }
    }
    for index in 0..kc_ca_statement(statement, 2, -1) {
        place := kc_ca_statement(statement, 2, index)
        symbol := kc_tc_expr(place, 8)
        reduced := StmtKind(kc_sc_statement(statement, 0)) == StmtKind.Assign && (LexKind(kc_sc_statement(statement, 30)) == LexKind.PlusAssign || reduction > 1)
        if !reduced {
            tc_parallel_scan_expression(parallel_handle, place, 0)
        }
    }
    for index in 0..kc_ca_statement(statement, 3, -1) {
        tc_parallel_scan_expression(parallel_handle, kc_ca_statement(statement, 3, index), 0)
    }
    tc_parallel_scan_expression(parallel_handle, kc_ca_statement(statement, 5, 0), 0)
    tc_parallel_scan_expression(parallel_handle, kc_ca_statement(statement, 6, 0), 0)
    for field in 7..10 {
        tc_parallel_scan_statement(parallel_handle, kc_ca_statement(statement, field, 0))
    }
    for index in 0..kc_ca_statement(statement, 10, -1) {
        clause := kc_ca_statement(statement, 10, index)
        for item in 0..kc_ca_statement(clause, 11, -1) {
            tc_parallel_scan_expression(parallel_handle, kc_ca_statement(clause, 11, item), 0)
        }
        tc_parallel_scan_expression(parallel_handle, kc_ca_statement(clause, 12, 0), 0)
        for item in 0..kc_ca_statement(clause, 13, -1) {
            tc_parallel_scan_statement(parallel_handle, kc_ca_statement(clause, 13, item))
        }
    }
}

fun tc_parallel_scan_expression(parallel_handle, expression, parent: int) {
    if expression == 0 {
        return
    }
    symbol := kc_tc_expr(expression, 8)
    if tc_expr_kind(expression) == ExprKind.Ident && symbol != 0 {
        if kc_sf_map(kc_sf_parallel(parallel_handle, 5), symbol, 0, 1) != 0 {
            tc_error(expression, (kc_english() ? "{tc_text(4, symbol)} is a partial sum inside parallel for. Each worker has a separate part. Read the total after the loop" : "{tc_text(4, symbol)} складывается по частям (+=): внутри parallel for у каждого ядра своя часть — читать её нельзя; полная сумма — после цикла"))
        } else if kc_sf_map(kc_sf_parallel(parallel_handle, 4), symbol, 0, 1) != 0 {
            index := kc_sf_parallel(parallel_handle, 2)
            right := kc_tc_expr(parent, 4)
            own_index := parent != 0 && tc_expr_kind(parent) == ExprKind.Index && kc_tc_expr(parent, 3) == expression && index != 0 && tc_expr_kind(right) == ExprKind.Ident && kc_tc_expr(right, 8) == index
            length := parent != 0 && tc_expr_kind(parent) == ExprKind.Field && kc_tc_expr(parent, 3) == expression && kc_tc_expr(parent, 26) < 0 && tc_text(0, parent) == "len"
            by_reference := kc_sf_parallel(parallel_handle, 7) != 0
            if !own_index && !length && !by_reference {
                index_name := index != 0 ? tc_text(4, index) : "i"
                tc_error(expression, (kc_english() ? "{tc_text(4, symbol)} is modified at [{index_name}]. Only read it at [{index_name}] during this parallel loop because other workers may modify other elements" : "{tc_text(4, symbol)} меняется по [{index_name}] — и читать его в parallel for можно только по [{index_name}]: другие элементы в это время меняют другие ядра"))
            } else if by_reference && !own_index && !length {
                tc_error(expression, (kc_english() ? "{tc_text(4, symbol)} is modified via the loop variable. Access it only through that variable inside parallel for" : "{tc_text(4, symbol)} меняется через x цикла — внутри parallel for его не трогают иначе: другие элементы в это время меняют другие ядра"))
            }
        }
    }
    for field in 3..6 {
        tc_parallel_scan_expression(parallel_handle, kc_tc_expr(expression, field), expression)
    }
    for index in 0..kc_tc_expr(expression, 12) {
        tc_parallel_scan_expression(parallel_handle, kc_tc_item(0, expression, index), expression)
    }
    tc_parallel_scan_statement(parallel_handle, kc_tc_expr(expression, 16))
}

struct CallStep {
    procedure, next: int
}

// Keep the diagnostic in source call order. An explicit stack also handles
// long chains and cycles without recursing through the compiler's C stack.
fun tc_find_global_use(procedure: int, path: *list[CallStep]) -> int {
    if procedure == 0 || kc_tc_proc(procedure, 8) != 0 {
        return procedure
    }
    seen: map[int, bool]
    seen[procedure] = true
    path.push(CallStep{procedure: procedure})
    for path.len > 0 {
        top := path.len - 1
        current := path[top].procedure
        index := path[top].next
        if index >= kc_sf_procedure(current, 0, 0) {
            _ = path.pop()
            continue
        }
        path[top].next += 1
        callee := kc_sf_procedure(current, 1, index)
        if callee == 0 || seen.has(callee) {
            continue
        }
        seen[callee] = true
        path.push(CallStep{procedure: callee})
        if kc_tc_proc(callee, 8) != 0 {
            return callee
        }
    }
    return 0
}

fun tc_transfer_problem(type_id: int, visited: *list[int]) -> string {
    if type_id == 0 || ti_is_field(type_id) || kc_sf_seen(type_id, false, false) {
        return ""
    }
    _ = kc_sf_seen(type_id, true, true)
    visited.push(type_id)
    if kc_tc_type(type_id, 30) != 0 || kc_tc_type(type_id, 27) != 0 {
        return (kc_english() ? "C type {tc_name(type_id)} has a representation or lifetime controlled by an external library" : "C-тип {tc_name(type_id)}: его представление или освобождение задаёт внешняя библиотека").clone()
    }
    destructor := kc_tc_type(type_id, 26)
    if destructor != 0 {
        path: list[CallStep]
        found := tc_find_global_use(destructor, *path)
        if found != 0 {
            return (kc_english() ? "destructor {tc_text(6, destructor)} accesses mutable global {tc_text(4, kc_tc_proc(found, 8))}" : "деструктор {tc_text(6, destructor)} обращается к изменяемой глобальной переменной {tc_text(4, kc_tc_proc(found, 8))}").clone()
        }
    }
    kind := tc_kind(type_id)
    switch kind {
    case TcTypeKind.Pointer:
        return (kc_english() ? "raw pointer {tc_name(type_id)}" : "сырой указатель {tc_name(type_id)}").clone()
    case TcTypeKind.View, TcTypeKind.Str:
        return (kc_english() ? "borrowed view {tc_name(type_id)}" : "заимствованный вид {tc_name(type_id)}").clone()
    case TcTypeKind.Procedure:
        return kc_tc_type(type_id, 10) != 0 ? (kc_english() ? "C function pointer" : "C-тип указателя на функцию") : ""
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        owner := kc_tc_type(type_id, 24)
        if owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == "os" && kc_tc_type(type_id, 25) != 0 && tc_text(16, type_id) == "File" {
            return ""
        }
        for index in 0..kc_tc_type(type_id, 23) {
            field_type := kc_tc_field(type_id, index, 0)
            if kc_tc_field(type_id, index, 2) != 0 && field_type == builtins.text_view {
                continue
            }
            reason := tc_transfer_problem(field_type, *visited)
            if reason.len != 0 {
                return "{tc_name(type_id)}.{tc_text(15, type_id, index)} → {reason}"
            }
        }
        return ""
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            variant := kc_tc_item(6, type_id, index)
            reason := tc_transfer_problem(variant, *visited)
            if reason.len != 0 {
                return "{tc_name(type_id)} ({tc_name(variant)}) → {reason}"
            }
        }
        return ""
    case TcTypeKind.Map, TcTypeKind.Result:
        reason := tc_transfer_problem(kc_tc_type(type_id, 2), *visited)
        if reason.len != 0 {
            label := kind == TcTypeKind.Map ? (kc_english() ? "key" : "ключ") : "fail"
            return "{tc_name(type_id)} ({label}) → {reason}"
        }
        reason = tc_transfer_problem(kc_tc_type(type_id, 1), *visited)
        label := kind == TcTypeKind.Map ? (kc_english() ? "value" : "значение") : "ok"
        if reason.len != 0 {
            return "{tc_name(type_id)} ({label}) → {reason}"
        }
        return ""
    case TcTypeKind.List:
        if kc_tc_type(type_id, 17) != 0 {
            return (kc_english() ? "borrowed slice {tc_name(type_id)}" : "заимствованный срез {tc_name(type_id)}").clone()
        }
        reason := tc_transfer_problem(kc_tc_type(type_id, 1), *visited)
        if reason.len != 0 {
            return "{tc_name(type_id)} → {reason}"
        }
        return ""
    case TcTypeKind.Array, TcTypeKind.Box, TcTypeKind.Option, TcTypeKind.Pool, TcTypeKind.Thread, TcTypeKind.Future, TcTypeKind.Channel, TcTypeKind.Shared, TcTypeKind.Mutex, TcTypeKind.Atomic:
        reason := tc_transfer_problem(kc_tc_type(type_id, 1), *visited)
        if reason.len != 0 {
            return "{tc_name(type_id)} → {reason}"
        }
        return ""
    case TcTypeKind.Void, TcTypeKind.Bool, TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.String, TcTypeKind.Enum, TcTypeKind.Error, TcTypeKind.Set, TcTypeKind.Arena, TcTypeKind.Handle:
        return ""
    default:
        return (kc_english() ? "unknown type in cross-thread transfer" : "неизвестный тип при передаче между потоками").clone()
    }
}

fun kc_typecheck_transfer_uses() {
    visited: list[int]
    for index in 0..kc_sf_transfer(-1, 0) {
        start := visited.len
        type_id := kc_sf_transfer(index, 0)
        reason := tc_transfer_problem(type_id, *visited)
        if reason.len != 0 {
            kind := tc_kind(type_id)
            borrowed := kind == TcTypeKind.Pointer || kind == TcTypeKind.Str || kind == TcTypeKind.View || (kind == TcTypeKind.List && kc_tc_type(type_id, 17) != 0)
            explanation := borrowed ? (kc_english() ? "borrows memory from another owner" : "смотрит на чужую память") : (kc_english() ? "cannot be transferred between threads" : "нельзя передать между потоками")
            sp_error(kc_sf_transfer_at(index), "{tr_text(kc_sf_transfer(index, 1))}{tc_name(type_id)} {explanation} ({reason})")
            for visited.len > start {
                t := visited.pop() or break
                _ = kc_sf_seen(t, false, true)
            }
        }
    }
    for t in &visited {
        _ = kc_sf_seen(t, false, true)
    }
    kc_sf_transfer_clear()
}

fun tc_worker_globals(use: int, parallel_loop: bool) {
    procedure := kc_sf_thread(use, 0)
    path: list[CallStep]
    found := tc_find_global_use(procedure, *path)
    if found == 0 {
        return
    }
    via: string
    if path.len > 1 {
        chain: string
        for i in 1..path.len {
            if i > 1 {
                chain.push(" → ")
            }
            chain.push(tc_text(6, path[i].procedure))
        }
        via = (kc_english() ? " (via {chain})" : " (через {chain})").clone()
    }
    name := tc_text(4, kc_tc_proc(found, 8))
    line := kc_sf_procedure(found, 2, 0)
    if parallel_loop {
        sp_error(kc_sp_position(4, use), (kc_english() ? "{tc_text(6, procedure)} in parallel for accesses{via} mutable global {name} (line {line}). Pass the value as an argument to avoid sharing it across workers" : "{tc_text(6, procedure)} в parallel for, а{via} берёт изменяемую глобальную {name} (строка {line}): её делили бы ядра; передайте значение аргументом"))
    } else {
        into := kc_sf_thread(use, 1) != 0 ? (kc_english() ? "to a task" : "в задачу") : (kc_english() ? "to a thread" : "в поток")
        sp_error(kc_sp_position(4, use), (kc_english() ? "passing {tc_text(6, procedure)} {into} accesses{via} global variable {name} (line {line}). To avoid a data race, pass the value as an argument and return the result" : "{tc_text(6, procedure)} идёт {into}, а{via} берёт глобальную переменную {name} (строка {line}): два потока — гонка данных; передайте значение аргументом и верните результат"))
    }
}
