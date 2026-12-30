@safe extern fun kc_mv_move_position(expression: int)

@safe extern fun kc_mv_temp_append(statement, type_id, count: int)

@safe extern fun kc_mv_cleanup_append(type_id, position: int)

// The checker and the MIR verifier share the bit operations. Snapshot handles
// are offsets into this procedure's packed list. They survive list growth.
// The word before each handle stores its logical symbol count. Zero denotes
// the active state as a merge destination, never a saved snapshot.
struct MoveState {
    symbols, positions: list[int]
    words, saved: list[u64]
}

mv_active: MoveState

fun mv_begin() {
    mv_active.symbols.clear()
    mv_active.positions.clear()
    mv_active.words.clear()
    mv_active.saved.clear()
}

fun mv_append(symbol: int) {
    if (mv_active.symbols.len & 63) == 0 {
        mv_active.words.push(0)
    }
    mv_active.symbols.push(symbol)
    mv_active.positions.push(0)
}

fun mv_remove_last() {
    _ = mv_active.symbols.pop()
    _ = mv_active.positions.pop()
    count := mv_active.symbols.len
    if (count & 63) == 0 {
        _ = mv_active.words.pop()
    } else {
        ownership_set(*mv_active.words, count, false)
    }
}

fun mv_tail(count: int) -> u64 {
    bits := count & 63
    return bits == 0 ? ~u64(0) : (u64(1) << bits) - u64(1)
}

fun kc_mv_moved_set(index: int, value: bool) {
    assert(index >= 0 && index < mv_active.symbols.len)
    ownership_set(*mv_active.words, index, value)
}

fun mv_moved(index: int) -> bool {
    assert(index >= 0 && index < mv_active.symbols.len)
    return ownership_bit(mv_active.words, index)
}

fun mv_symbol_moved(symbol: int) -> bool = mv_moved(kc_tc_symbol(symbol, 8))

fun mv_symbol_line(symbol: int) -> int = kc_vs_read(4, mv_active.positions[kc_tc_symbol(symbol, 8)], 1)

fun kc_move_snapshot() -> int {
    mv_active.saved.push(u64(mv_active.symbols.len))
    start := mv_active.saved.len
    for word in &mv_active.words {
        mv_active.saved.push(word)
    }
    return start
}

fun kc_sc_snapshot_size(snapshot: int) -> int = int(mv_active.saved[snapshot - 1])

fun mv_snapshot_bit(snapshot, index: int) -> bool {
    return (mv_active.saved[snapshot + index / 64] & (u64(1) << (index & 63))) != 0
}

fun kc_move_restore(snapshot: int) {
    count := mv_active.symbols.len
    n := (kc_sc_snapshot_size(snapshot) + 63) / 64
    for i in 0..mv_active.words.len {
        mv_active.words[i] = i < n ? mv_active.saved[snapshot + i] : u64(0)
    }
    // A restore into a shorter scope must not resurrect its high bits when
    // a later variable reuses the same slot.
    if count != 0 {
        mv_active.words[(count - 1) / 64] &= mv_tail(count)
    }
}

fun kc_move_merge(target, source: int) {
    size := target == 0 ? mv_active.symbols.len : kc_sc_snapshot_size(target)
    other := kc_sc_snapshot_size(source)
    count := other < size ? other : size
    words := (count + 63) / 64
    for i in 0..words {
        bits := mv_active.saved[source + i]
        if i + 1 == words {
            bits &= mv_tail(count)
        }
        if target == 0 {
            mv_active.words[i] |= bits
        } else {
            mv_active.saved[target + i] |= bits
        }
    }
}

fun mv_restore_positions(saved: &list[int]) {
    for i, position in &saved {
        mv_active.positions[i] = position
    }
}

fun kc_switch_arm(statement, clause: int) -> int {
    count := kc_sc_count(2, clause)
    if statement == 0 || kc_sc_statement(statement, 24) == 0 || count == 0 {
        return 0
    }
    arm := ast_case_statement(clause, count - 1)
    kind := StmtKind(kc_sc_statement(arm, 0))
    if kind == StmtKind.Expression {
        return kc_sc_statement(arm, 1)
    }
    if kind == StmtKind.Assign && kc_sc_statement(arm, 37) == 1 {
        return ast_value(arm, 0)
    }
    return 0
}

fun kc_record_cleanup(type_id, position: int) {
    if tc_context(3) == 0 || type_id == 0 || kc_tc_type(type_id, 12) == 0 ||
    type_id == builtins.string_id || type_id == builtins.error_id || type_id == builtins.arena_id {
        return
    }
    kc_mv_cleanup_append(type_id, position)
}

fun move_use(ast: *EfContext, expression: int, take: bool) {
    if kc_tc_expr(expression, 32) != 0 {
        return
    }
    e := ef_expr(*ast, expression)
    if e.type_id == 0 || kc_tc_type(e.type_id, 12) == 0 {
        return
    }
    if take && kc_tc_expr(expression, 65) != 0 {
        tc_error(expression, (kc_english() ? "& grants read access. Remove & to transfer ownership or pass a copy with .clone()" : "& даёт доступ для чтения. Чтобы передать владение, уберите & или передайте копию через .clone()"))
        return
    }
    if !take && e.kind == ExprKind.Call && kc_tc_expr(expression, 38) != 0 && tc_get_call(tc_call_kind(expression)) {
        return
    }
    part switch e.kind {
    case ExprKind.Nil, ExprKind.None:
        return
    case ExprKind.Switch:
        before := kc_move_snapshot()
        merged := kc_move_snapshot()
        for i in 0..kc_sc_statement(e.block, 19) {
            kc_move_restore(before)
            value := kc_switch_arm(e.block, ast_case(e.block, i))
            if value != 0 {
                move_use(*ast, value, take)
            }
            current := kc_move_snapshot()
            kc_move_merge(merged, current)
        }
        kc_move_restore(merged)
        return
    case ExprKind.Conditional:
        move_use(*ast, e.left, take)
        move_use(*ast, e.right, take)
        return
    case ExprKind.Ident:
        symbol := e.symbol
        if symbol == 0 || !take {
            return
        }
        name := tc_text(4, symbol)
        memory_arena := kc_da_read(2, symbol, 0)
        if memory_arena != 0 {
            tc_error(expression, (kc_english() ? "{name} belongs to arena {tc_text(4, memory_arena)} and will be released with it. Use {name}.clone() for a heap copy" : "{name} живёт в арене {tc_text(4, memory_arena)}: отдать его нельзя (он освободится вместе с ней); копия в куче — {name}.clone()"))
            return
        }
        type_id := kc_tc_symbol(symbol, 1)
        if type_id == builtins.arena_id && kc_md_symbol(symbol, 1, 0) > 0 {
            tc_error(expression, (kc_english() ? "cannot move arena {name} while {tc_text(4, kc_md_symbol(symbol, 2, 0))} depends on it" : "арену {name} не отдать: в ней {tc_text(4, kc_md_symbol(symbol, 2, 0))} — он живёт здесь, пока жива она"))
            return
        }
        if tc_auto_copy(e.type_id) && kc_tc_expr(expression, 64) == 0 {
            kc_tc_expr_set(expression, 53, 1)
            return
        }
        if kc_tc_symbol(symbol, 4) != 0 {
            kc_tc_expr_set(expression, 55, 1)
            index := kc_tc_symbol(symbol, 8)
            kc_mv_moved_set(index, true)
            mv_active.positions[index] = kc_cv_expression_position(expression)
            kc_mv_move_position(expression)
            kc_note_mutation(expression, kc_tc_expr(expression, 54))
            return
        }
        if kc_tc_symbol(symbol, 38) != 0 {
            tc_error(expression, (kc_english() ? "cannot move {name} out of the mutex. Use {name}.clone() to copy or {name}.take() to leave an empty value" : "{name} нельзя забрать: это значение mutex — оно остаётся в нём; копия — {name}.clone(), забрать, оставив пустое, — {name}.take()"))
            return
        }
        parameter := ast_symbol_kind(symbol) == TcSymbolKind.Parameter
        read_only := parameter && kc_da_read(2, symbol, 2) == int(ParameterMode.Read)
        if read_only {
            type_name := borrow_type_name(type_id)
            tc_error(expression, (kc_english() ? "cannot move {name} out of a read-only parameter. Copy it with {name}.clone() or take ownership with {name}: {type_name}" : "{name} нельзя забрать: это параметр только для чтения; нужна копия — {name}.clone(), или забрать без копии — {name}: {type_name}"))
        } else {
            what := parameter ? (kc_english() ? "a borrowed * parameter" : "*-параметр (он не ваш)") : ast_symbol_kind(symbol) == TcSymbolKind.Global ? (kc_english() ? "a global variable" : "глобальная переменная") : (kc_english() ? "an item being iterated over" : "элемент, по которому идёт цикл")
            tc_error(expression, (kc_english() ? "cannot move {name} because it is {what}. Use {name}.clone() to copy it" : "{name} нельзя забрать: это {what}; нужна копия — {name}.clone()"))
        }
        return
    case ExprKind.Field, ExprKind.Index, ExprKind.Unbox:
        if take && tc_auto_copy(e.type_id) && kc_tc_expr(expression, 64) == 0 {
            kc_tc_expr_set(expression, 53, 1)
        }
        else if take {
            tc_error(expression, (kc_english() ? "cannot move part of a value. Use .clone() to copy or .take() to leave an empty value" : "часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take()"))
        }
        return
    }
    if !take {
        count := tc_context(17) + 1
        tc_set_context(17, count)
        kc_tc_expr_set(expression, 48, count)
        statement := sc_context(0)
        if statement != 0 {
            kc_mv_temp_append(statement, e.type_id, count)
            kc_record_cleanup(e.type_id, kc_tc_expr(expression, 54))
        } else {
            tc_error(expression, (kc_english() ? "internal error: temporary outside a statement" : "(внутреннее) временное значение вне оператора"))
        }
    }
}

fun kc_use_value(expression: int, take: bool) {
    ast: EfContext
    move_use(*ast, expression, take)
}

fun kc_use_value_into(expression, destination: int) {
    source := kc_tc_expr(expression, 2)
    borrowed := kc_contains_view(destination) && source != 0 && kc_tc_type(source, 12) != 0 && !kc_contains_view(source)
    kc_use_value(expression, !borrowed)
}

fun move_readonly_record(type_id: int) -> int {
    kind := tc_kind(type_id)
    base := kind == TcTypeKind.View || kind == TcTypeKind.Pointer ? kc_tc_type(type_id, 1) : type_id
    return base == builtins.reflect_field || base == builtins.shader_program ? base : 0
}

fun kc_place_mutable(expression: int) -> bool {
    if kc_tc_expr(expression, 65) != 0 {
        return false
    }
    kind := ExprKind(kc_tc_expr(expression, 0))
    symbol := kc_tc_expr(expression, 8)
    left := kc_tc_expr(expression, 3)
    type_id := left != 0 ? kc_tc_expr(left, 2) : 0
    type_kind := tc_kind(type_id)
    part switch kind {
    case ExprKind.Ident:
        owner := kc_tc_symbol(symbol, 14)
        current := tc_context(12)
        if symbol != 0 && ast_symbol_kind(symbol) == TcSymbolKind.Global && owner != 0 && current != 0 && owner != current && !(kc_sp_package(owner, 1) != 0 && tc_context(11) != 0) {
            return false
        }
        return symbol != 0 && kc_tc_symbol(symbol, 6) != 0
    case ExprKind.Field:
        if type_id != 0 && move_readonly_record(type_id) != 0 {
            return false
        }
        if type_id != 0 && type_kind == TcTypeKind.Pointer {
            return true
        }
        return kc_place_mutable(left)
    case ExprKind.Unbox:
        if type_id != 0 && (type_kind == TcTypeKind.Shared || type_kind == TcTypeKind.View) {
            return false
        }
        return kc_place_mutable(left)
    case ExprKind.Index:
        if type_id != 0 && type_kind == TcTypeKind.Pointer {
            return true
        }
        if type_id != 0 && kc_tc_type(type_id, 17) != 0 {
            return false
        }
        return tc_place(left) && kc_place_mutable(left)
    }
    return false
}

fun move_why_immutable(expression: int) -> string {
    root := expression
    ast: EfContext
    for {
        e := ef_expr(*ast, root)
        if e.kind != ExprKind.Field && e.kind != ExprKind.Index && e.kind != ExprKind.Unbox {
            break
        }
        type_id := kc_tc_expr(e.left, 2)
        if e.kind == ExprKind.Field && type_id != 0 && move_readonly_record(type_id) != 0 {
            return move_readonly_record(type_id) == builtins.shader_program ? (kc_english() ? "embed.Program stages are read-only" : "embed.Program — стадии только для чтения") : (kc_english() ? "reflect.Field metadata is read-only" : "reflect.Field — метаданные только для чтения")
        }
        if e.kind == ExprKind.Unbox && type_id != 0 && tc_kind(type_id) == TcTypeKind.Shared {
            return (kc_english() ? "{tc_expr_name(e.left)} is shared by tasks and threads. Use .clone() for an independent copy or mutex[T] for synchronized writes" : "{tc_expr_name(e.left)} — shared: его читают все задачи и потоки сразу, менять нельзя (своя копия — .clone(), менять вместе — mutex[T])").clone()
        }
        root = e.left
    }
    e := ef_expr(*ast, root)
    if e.kind == ExprKind.Ident && e.symbol != 0 {
        symbol := e.symbol
        name := tc_text(4, symbol)
        kind := ast_symbol_kind(symbol)
        type_id := kc_tc_symbol(symbol, 1)
        type_kind := tc_kind(type_id)
        list_view := type_id != 0 && type_kind == TcTypeKind.List && kc_tc_type(type_id, 17) != 0
        if kind == TcSymbolKind.Parameter && kc_da_read(2, symbol, 2) == int(ParameterMode.Read) {
            return (kc_english() ? "{name} is a read-only parameter. Use {name}: *{borrow_type_name(type_id)} to allow changes" : "{name} — параметр только для чтения ({name}: *{borrow_type_name(type_id)} — чтобы менять)").clone()
        }
        if kc_tc_symbol(symbol, 32) != 0 && !list_view {
            return (kc_english() ? "{name} is borrowed with & and can only be read. Use .clone() for a copy" : "{name} заимствован через &, его можно только читать; самостоятельное значение — .clone()").clone()
        }
        if list_view {
            return (kc_english() ? "{name} is a read-only slice of a borrowed list" : "{name} — вид на часть чужого списка: его только читают").clone()
        }
        if kind == TcSymbolKind.Variable && kc_tc_symbol(symbol, 31) != 0 {
            source := kc_vs_read(1, symbol, 4)
            target := source != 0 ? borrow_expression_source(*ast, source) : (kc_english() ? "a borrowed value" : "чужое значение")
            factory := source != 0 ? target.clone() : name.clone()
            return (kc_english() ? "{name} borrows {target} without copying. Use {factory}.clone() to copy or {factory}.take() to move" : "{name} только смотрит на {target} (вид, без копии); своя — {factory}.clone(), забрать — {factory}.take()").clone()
        }
        if kind == TcSymbolKind.Variable && kc_tc_symbol(symbol, 6) == 0 && kc_tc_symbol(symbol, 39) != 0 {
            return (kc_english() ? "{name} borrows the item for reading. Use if {name} := *...get(...) to modify it" : "{name} только смотрит на элемент (if {name} := *...get(...) — чтобы менять)").clone()
        }
        if kind == TcSymbolKind.Variable && kc_tc_symbol(symbol, 6) == 0 {
            return (kc_english() ? "{name} is a loop item. Use for {name} in *... to modify it" : "{name} — элемент цикла (for {name} in *... — чтобы менять)").clone()
        }
        if kind == TcSymbolKind.Constant {
            return (kc_english() ? "cannot change a constant" : "это константа").clone()
        }
        owner := kc_tc_symbol(symbol, 14)
        current := tc_context(12)
        if kind == TcSymbolKind.Global && owner != 0 && current != 0 && owner != current {
            package_name := tc_text(10, owner)
            return (kc_english() ? "{name} is a global in package {package_name}. To modify it, call a function from {package_name}" : "{name} — глобальная пакета {package_name}: снаружи её только читают (менять — процедурой самого {package_name})").clone()
        }
        if list_view {
            return (kc_english() ? "{name} is a read-only slice. Modify the list directly with xs[i] = ..." : "{name} — вид на часть чужого списка: его только читают (менять — сам список: xs[i] = ...)").clone()
        }
    }
    return (kc_english() ? "expected a variable" : "это не переменная").clone()
}

fun kc_str_like(type_id: int) -> bool {
    owned := builtins.string_id
    return type_id == owned || (type_id != 0 && tc_kind(type_id) == TcTypeKind.Option && kc_tc_type(type_id, 1) == owned)
}
