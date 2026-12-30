@safe extern fun kc_lc_read(kind, node, field: int) -> int

@safe extern fun kc_lc_write(kind, node, field, value: int)

@safe extern fun kc_lc_item(kind, node, index: int) -> int

@safe extern fun kc_lc_loop_new() -> int

@safe extern fun kc_lc_loop_append(loop: int)

fun kc_enter_borrow_loop() {
    loan_parents.push(loan_tables[loan_frame].loop_id)
    loan_tables[loan_frame].loop_id = loan_parents.len - 1
}

fun kc_note_borrow_loop(statement: int) {
    kc_lc_write(2, statement, 4, loan_tables[loan_frame].loop_id)
    loan_tables[loan_frame].loop_statements.push(statement)
}

fun kc_leave_borrow_loop() {
    current := loan_tables[loan_frame].loop_id
    loan_tables[loan_frame].loop_id = loan_parents[current]
}

fun lc_consume_deferred(deferred: int) {
    position := kc_lc_read(4, deferred, 0)
    for index in 0..kc_sc_defer(deferred, 7) {
        symbol := kc_sc_defer_item(deferred, index, true)
        slot := kc_tc_symbol(symbol, 8)
        kc_mv_moved_set(slot, true)
        mv_active.positions[slot] = position
    }
}

fun kc_run_deferred_ownership(depth: int) {
    if sc_context(11) == 0 {
        return
    }
    before := kc_move_snapshot()
    positions := mv_active.positions.clone()
    count := sc_context(11)
    index := count
    for index > 0 {
        index -= 1
        deferred := kc_lc_item(0, 0, index)
        if kc_sc_defer(deferred, 5) < depth {
            continue
        }
        for item in 0..kc_sc_defer(deferred, 6) {
            symbol := kc_sc_defer_item(deferred, item, false)
            identifier := kc_tc_symbol(symbol, 8)
            if identifier >= mv_active.symbols.len || !mv_moved(identifier) {
                continue
            }
            name := tc_text(4, symbol)
            line := mv_symbol_line(symbol)
            vm_error(kc_lc_read(4, deferred, 0), (kc_english() ? "defer reads {name} at the end of the block, but it was moved on line {line}. Move a copy with {name}.clone() or keep the value alive until defer runs" : "defer читает {name}, а он забран раньше (строка {line}): defer сработает в конце блока и увидел бы пустое; забирайте копию — {name}.clone(), или после defer не забирайте"))
        }
        lc_consume_deferred(deferred)
    }
    kc_move_restore(before)
    mv_restore_positions(&positions)
    index = count
    for index > 0 {
        index -= 1
        deferred := kc_lc_item(0, 0, index)
        if kc_sc_defer(deferred, 5) < depth || kc_sc_defer(deferred, 0) != 0 {
            continue
        }
        lc_consume_deferred(deferred)
    }
}

fun kc_check_loop_body(statement: int, forever: bool) {
    before := kc_move_snapshot()
    loop := kc_lc_loop_new()
    kc_lc_write(1, loop, 0, sc_context(4) + 1)
    kc_lc_write(1, loop, 4, sc_context(9) + 1)
    kc_lc_write(1, loop, 3, statement)
    label := kc_lc_read(2, statement, 0)
    if label != 0 {
        for index in 0..sc_context(4) {
            outer := kc_sc_loop_value(kc_sc_loop(index), 0)
            outer_label := outer != 0 ? kc_lc_read(2, outer, 0) : 0
            if outer_label != 0 && kc_bf_text_equal(outer_label, label) {
                line := kc_vs_read(4, kc_sc_position(1, outer), 1)
                vm_error(kc_sc_position(1, statement), (kc_english() ? "the enclosing loop already uses label {tc_text(11, label)} on line {line}" : "метка {tc_text(11, label)} уже есть у цикла снаружи (строка {line})"))
            }
        }
        if kc_lc_read(2, statement, 1) != 0 {
            vm_error(kc_sc_position(1, statement), (kc_english() ? "parallel for cannot have a label because iterations run concurrently" : "у parallel for метки нет: его круги идут на разных ядрах сразу"))
        }
    }
    kc_lc_loop_append(loop)
    kc_enter_borrow_loop()
    kc_note_borrow_loop(statement)
    for field in 2..4 {
        symbol := kc_lc_read(2, statement, field)
        if symbol != 0 {
            kc_sc_symbol_loops(symbol)
        }
    }
    kc_sc_context(2, 0, true)
    kc_check_block(kc_sc_statement(statement, 2))
    kc_leave_borrow_loop()
    ends: list[int]
    if sc_context(2) == 0 {
        ends.push(kc_move_snapshot())
    }
    for index in 0..kc_lc_read(1, loop, 2) {
        ends.push(kc_lc_item(3, loop, index))
    }
    kc_lc_write(0, 0, 2, sc_context(4) - 1)
    for state in &ends {
        for index, symbol in &mv_active.symbols {
            if index < kc_sc_snapshot_size(state) && index < kc_sc_snapshot_size(before) &&
            mv_snapshot_bit(state, index) && !mv_snapshot_bit(before, index) &&
            kc_lc_read(3, symbol, 0) < kc_lc_read(1, loop, 0) {
                vm_error(mv_active.positions[index], (kc_english() ? "{tc_text(4, symbol)} was moved inside the loop without being reassigned before the next iteration" : "{tc_text(4, symbol)} забран внутри цикла и не получил нового значения до следующего круга"))
            }
        }
    }
    kc_move_restore(before)
    for index in 0..kc_lc_read(1, loop, 1) {
        kc_move_merge(0, kc_lc_item(4, loop, index))
    }
    kc_sc_context(2, int(forever && kc_lc_read(1, loop, 1) == 0), true)
}

