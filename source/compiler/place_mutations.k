@safe extern fun kc_vm_require_empty(type_id, position, context: int)

fun vm_error(position: int, message: &string) {
    sp_error(position, message)
}

fun vm_path(path: int) -> string = borrow_path_text(path)

fun kc_prepare_mutable_map_place(expression, position: int) {
    current := expression
    for current != 0 {
        kind := tc_expr_kind(current)
        left := kc_tc_expr(current, 3)
        left_type := kc_tc_expr(left, 2)
        if kind == ExprKind.Index && left_type != 0 && tc_kind(left_type) == TcTypeKind.Map {
            kc_tc_expr_set(current, 56, 1)
            container := vc_place(left)
            if container != 0 {
                if kc_vm_read(0, 0, 3) != 0 {
                    kc_typecheck_parallel_mutation(left, container, position)
                }
                _ = kc_note_path_mutation(container, position)
            }
            statement := kc_sc_context(0, 0, false)
            replaces := false
            if current == expression && statement != 0 && ast_statement_kind(statement) == StmtKind.Assign && LexKind(kc_sc_statement(statement, 30)) == LexKind.Assign {
                for index in 0..kc_sc_statement(statement, 36) {
                    if kc_vs_item(2, statement, index) == current {
                        replaces = true
                    }
                }
            }
            if !replaces {
                kc_vm_require_empty(kc_tc_type(left_type, 1), position, tc_native_text((kc_english() ? "cannot modify a missing map entry" : "изменение отсутствующего значения map")))
            }
        }
        if kind != ExprKind.Index && kind != ExprKind.Field && kind != ExprKind.Unbox {
            break
        }
        current = left
    }
}

fun kc_note_mutation(expression, position: int) {
    kc_prepare_mutable_map_place(expression, position)
    path := vc_place(expression)
    if path == 0 {
        return
    }
    if kc_vm_read(0, 0, 3) != 0 {
        kc_typecheck_parallel_mutation(expression, path, position)
    }
    _ = kc_note_path_mutation(path, position)
}

// An index stays valid when the mutation table grows during effect replay.
fun kc_note_path_mutation(path, position: int) -> int {
    for index in 0..loan_tables[loan_frame].guards.len {
        held_lock := loan_tables[loan_frame].guards[index]
        type_id := held_lock.type_id
        symbol := held_lock.symbol
        if type_id != 0 && tc_kind(type_id) == TcTypeKind.Pool && symbol == kc_vm_read(0, 0, 1) {
            continue
        }
        locked_path := held_lock.path
        if !borrow_paths_overlap(path, locked_path) || kc_via_through(kc_vc_read(1, path, 0), symbol) {
            continue
        }
        name := symbol != 0 ? tc_text(4, symbol) : ""
        line := held_lock.line
        if held_lock.from_get {
            hint := kc_tc_symbol(symbol, 6) != 0 ? (kc_english() ? " (you can modify it through {name})" : " (через {name} — можно)") : ""
            vm_error(position, (kc_english() ? "{vm_path(locked_path)} is modified while {name} borrows it (line {line}). Inserting or removing elements could invalidate {name}. Move the change after if{hint}" : "{vm_path(locked_path)} меняется, пока {name} смотрит в него (строка {line}): добавление или удаление могли бы переложить элементы, и {name} смотрел бы на чужое; меняйте после if{hint}"))
        } else if held_lock.from_call {
            if kc_tc_symbol(symbol, 1) != 0 && tc_kind(kc_tc_symbol(symbol, 1)) == TcTypeKind.Struct {
                vm_error(position, (kc_english() ? "{vm_path(path)} is modified while {name} borrows it on every iteration (line {line}). The data may move or be freed. Make the change after the loop" : "{vm_path(path)} меняется, а {name} (строка {line}) смотрит в неё — каждый круг цикла: то, на что он смотрит, могло бы освободиться или переехать; меняйте после цикла"))
            } else {
                vm_error(position, (kc_english() ? "{vm_path(path)} is modified while {name} borrows it on every iteration (line {line}). The data may move or be freed. Make the change after the loop or use {name}.clone()" : "{vm_path(path)} меняется, а {name} (строка {line}) смотрит в неё — каждый круг цикла: то, на что он смотрит, могло бы освободиться или переехать; меняйте после цикла (или возьмите копию: {name}.clone())"))
            }
        } else if held_lock.variant {
            vm_error(position, (kc_english() ? "changing {vm_path(path)} in a case reading its variant (line {line}) could invalidate {name}. Make the change after switch or use switch v in *x" : "{vm_path(path)} меняется внутри case, который читает его вариант (строка {line}): вариант мог бы смениться, и {name} смотрел бы на чужое; меняйте после switch (или через switch v in *x)"))
        } else if type_id != 0 && tc_kind(type_id) == TcTypeKind.Map {
            hint := symbol != 0 && kc_vm_read(1, symbol, 1) == 0 && name.len != 0 && name != "_" ? (kc_english() ? " (for the same key use for k, &{name} in {vm_path(locked_path)})" : " (значение того же ключа — через for k, &{name} in {vm_path(locked_path)})") : ""
            vm_error(position, (kc_english() ? "changing {vm_path(path)} during iteration over {vm_path(locked_path)} (line {line}) could reallocate the map. Collect changes and apply them after the loop{hint}" : "{vm_path(path)} меняется, пока по {vm_path(locked_path)} идёт цикл (строка {line}): новый ключ мог бы переложить map, и цикл читал бы чужое; соберите изменения и примените после цикла{hint}"))
        } else if kc_ep_read(0, path, 1) > kc_ep_read(0, locked_path, 1) {
            own := symbol != 0 && kc_vm_read(1, symbol, 1) == 0 && name.len != 0 && name != "_"
            rest: string
            for part in kc_ep_read(0, locked_path, 1) + 1..kc_ep_read(0, path, 1) {
                text := tc_text(11, kc_ep_item(0, path, part))
                rest.push(text == "[]" ? "[...]" : ".{text}")
            }
            hint := own ? "for {name} in *{vm_path(locked_path)} {{ {name}{rest} = ... }}" : (kc_english() ? "through {name.len != 0 ? name : \"элемент цикла\"}" : "через {name.len != 0 ? name : \"элемент цикла\"}")
            vm_error(position, (kc_english() ? "changing {vm_path(path)} during iteration over {vm_path(locked_path)} (line {line}). Modify the current element {hint} or apply changes after the loop" : "{vm_path(path)} меняется, пока по {vm_path(locked_path)} идёт цикл (строка {line}): элемент, который сейчас читают, меняют через него самого — {hint}; или соберите изменения и примените после цикла"))
        } else {
            vm_error(position, (kc_english() ? "cannot modify {vm_path(path)} during iteration over {vm_path(locked_path)} (line {line}). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop" : "{vm_path(path)} меняется, пока по {vm_path(locked_path)} идёт цикл (строка {line}): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла"))
        }
        break
    }
    at := position
    in_defer := kc_sc_context(1, 0, false) != 0
    deferred := in_defer ? kc_sc_context(7, 0, false) : 0
    if deferred != 0 {
        block := kc_sc_defer(deferred, 1)
        if block != 0 && kc_ep_read(15, block, 0) != 0 {
            at = kc_ep_read(15, block, 1)
        }
    }
    order := vs_next_order()
    loan_tables[loan_frame].mutations.push(LoanMutation{
        path: borrow_path_snapshot(path), position: borrow_position(at), statement: kc_sc_context(0, 0, false),
        order: order, loop_id: loan_tables[loan_frame].loop_id, defer_id: deferred,
        via: kc_vm_read(0, 0, 2), deferred: in_defer
    })
    return loan_tables[loan_frame].mutations.len - 1
}

fun kc_lock_push(expression, position, symbol: int, variant: bool) -> bool {
    path := vc_place(expression)
    if path == 0 {
        return false
    }
    borrow_guard(path, position, symbol, variant, false, kc_tc_expr(expression, 2))
    return true
}

fun kc_lock_pop() {
    _ = loan_tables[loan_frame].guards.pop()
}

fun kc_lock_origin_push(expression, position, symbol: int) -> int {
    origin := vc_origin(expression)
    count := kc_vc_read(2, origin, 0)
    for index in 0..count {
        borrow_guard(kc_vc_item(2, origin, index), position, symbol, false, true, 0)
    }
    return count
}

fun kc_locks_drop(count: int) {
    for _ in 0..count {
        kc_lock_pop()
    }
}

fun kc_lock_mark_get() {
    last := loan_tables[loan_frame].guards.len - 1
    loan_tables[loan_frame].guards[last].from_get = true
}

