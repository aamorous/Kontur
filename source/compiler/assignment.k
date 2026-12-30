fun da_binary_token(operation: LexKind) -> LexKind {
    switch operation {
    case LexKind.PlusAssign:
        return LexKind.Plus
    case LexKind.MinusAssign:
        return LexKind.Minus
    case LexKind.StarAssign:
        return LexKind.Star
    case LexKind.SlashAssign:
        return LexKind.Slash
    case LexKind.PipeAssign:
        return LexKind.Pipe
    case LexKind.AmpAssign:
        return LexKind.Amp
    case LexKind.CaretAssign:
        return LexKind.Caret
    case LexKind.PercentAssign:
        return LexKind.Percent
    default:
        return LexKind.Invalid
    }
}

fun kc_check_assign(statement: int) {
    position := kc_sc_position(1, statement)
    operation := LexKind(kc_sc_statement(statement, 30))
    places := kc_ob_read(4, statement, 2)
    values := kc_ob_read(4, statement, 1)
    if operation == LexKind.Assign && places == 1 && values == 1 {
        destination := kc_ob_item(3, statement, 0)
        value := kc_ob_item(2, statement, 0)
        if tc_expr_kind(destination) == ExprKind.Index && tc_expr_kind(kc_tc_expr(destination, 4)) == ExprKind.Range {
            actual := kc_typecheck_expr(value, 0)
            part := tc_check_slice(destination)
            kc_tc_expr_set(destination, 2, part)
            if kc_tc_type(actual, 5) == 0 || tc_kind(part) != TcTypeKind.List || kc_tc_type(part, 1) != kc_tc_type(actual, 1) || kc_tc_type(kc_tc_expr(kc_tc_expr(destination, 3), 2), 18) != 0 {
                tc_error(destination, (kc_english() ? "slice assignment requires a SIMD vector with the same element type" : "присваивание срезу — пакет simd с таким же типом элементов"))
                return
            }
            base := kc_tc_expr(destination, 3)
            _ = tc_check_place(base, true)
            kc_note_mutation(base, kc_sc_position(0, destination))
            kc_use_value(value, false)
            kc_da_write(1, destination, 1, 1)
            return
        }
    }
    if operation != LexKind.Assign {
        op_text := da_tok_text(operation)
        if places != 1 || values != 1 {
            vm_error(position, (kc_english() ? "{op_text} requires one operand on each side" : "{op_text} — по одному слева и справа"))
            return
        }
        destination := kc_ob_item(3, statement, 0)
        value := kc_ob_item(2, statement, 0)
        type_id := tc_check_place(destination, true)
        symbol := kc_tc_expr(destination, 8)
        if tc_context(2) != 0 && operation == LexKind.PlusAssign && tc_expr_kind(destination) == ExprKind.Ident && symbol != 0 && tc_parallel_outside(symbol) && tc_numeric(type_id) {
            kc_typecheck_parallel_reduction(symbol, 1, position)
            kc_da_write(0, statement, 0, 1)
        } else {
            kc_note_mutation(destination, kc_sc_position(0, destination))
        }
        if tc_kind(type_id) == TcTypeKind.Set || tc_algebra(type_id) || kc_tc_type(type_id, 5) != 0 {
            binary := ast_expression(ExprKind.Binary, position)
            kc_tc_expr_set(binary, 1, int(da_binary_token(operation)))
            kc_tc_expr_set(binary, 3, kc_vm_clone_expr(destination))
            kc_tc_expr_set(binary, 4, value)
            actual := kc_typecheck_expr(binary, type_id)
            kc_tc_expr_set(binary, 2, actual)
            if actual != type_id {
                vm_error(position, (kc_english() ? "{op_text} produces {tc_name(actual)}, expected {tc_name(type_id)}" : "{op_text}: получится {tc_name(actual)}, а здесь {tc_name(type_id)}"))
            }
            // Keep the checked RHS, but never execute the cloned LHS.
            kc_da_value(statement, 0, kc_tc_expr(binary, 4))
            return
        }
        if operation == LexKind.ShlAssign || operation == LexKind.ShrAssign {
            actual := kc_typecheck_expr(value, 0)
            kc_use_value(value, false)
            if !tc_integer(type_id) || !tc_integer(actual) {
                vm_error(position, (kc_english() ? "bit shifts require integers" : "сдвиг — для целых чисел"))
            }
            tc_shift_count(type_id, value)
            return
        }
        _ = kc_typecheck_expr(value, type_id)
        kc_use_value(value, false)
        if tc_string(type_id) {
            vm_error(position, (kc_english() ? "concatenating strings with {op_text} would allocate implicitly. Use s.push(x) or interpolation" : "строки не складываются через {op_text}: это скрытое выделение памяти; s.push(x) или temp.format"))
            return
        }
        wrapping := operation == LexKind.PlusWrapAssign || operation == LexKind.MinusWrapAssign || operation == LexKind.StarWrapAssign
        if (operation == LexKind.PercentAssign || operation == LexKind.AmpAssign ||
            operation == LexKind.PipeAssign || operation == LexKind.CaretAssign) && !tc_integer(type_id) {
            vm_error(position, (kc_english() ? "this operation requires integers, got {tc_name(type_id)}" : "эта операция — для целых, а здесь {tc_name(type_id)}"))
        } else if wrapping && !tc_integer(type_id) {
            hint := tc_numeric(type_id) ? (kc_english() ? " (use +=, -= or *= for floating point)" : " (у дробных переполнения нет: просто +=, -=, *=)") : ""
            vm_error(position, (kc_english() ? "{op_text} wraps integers, got {tc_name(type_id)}{hint}" : "{op_text} — по кругу, для целых, а здесь {tc_name(type_id)}{hint}"))
        } else if !tc_numeric(type_id) {
            vm_error(position, (kc_english() ? "{op_text} requires numbers, got {tc_name(type_id)}" : "{op_text} — только для чисел, а здесь {tc_name(type_id)}"))
        }
        else if tc_half(type_id) {
            vm_error(position, (kc_english() ? "f16 is for storage only. Use h = f16(f32(h) + x)" : "f16 только хранят: h = f16(f32(h) + x)"))
        }
        else {
            tc_expect_assignable(value, type_id)
        }
        if tc_integer(type_id) && (operation == LexKind.SlashAssign || operation == LexKind.PercentAssign) {
            da_integer_divisor(value, position)
        }
        return
    }
    if values == 1 && places > 1 {
        kc_check_assign_places(statement)
        value := kc_ob_item(2, statement, 0)
        actual := kc_typecheck_expr(value, 0)
        kc_use_value(value, true)
        parts := da_parts(actual, places)
        if !parts.valid {
            vm_error(position, (kc_english() ? "{places} targets on the left but just one value of type {tc_name(actual)} on the right" : "слева {places} мест, а справа одно значение типа {tc_name(actual)}"))
            return
        }
        for index in 0..places {
            destination := kc_ob_item(3, statement, index)
            at := kc_sc_position(0, destination)
            if da_discard(destination) {
                kc_tc_expr_set(destination, 2, parts.types[index])
                kc_warn_discard(parts.types[index], at)
                kc_record_cleanup(parts.types[index], at)
                continue
            }
            type_id := kc_tc_expr(destination, 2)
            kc_record_cleanup(type_id, at)
            base := kc_tc_expr(destination, 3)
            if tc_expr_kind(destination) == ExprKind.Field && base != 0 {
                tc_record_script_binding(kc_tc_expr(base, 2), kc_tc_expr(destination, 26), value)
            }
            if type_id != parts.types[index] && !(kc_arena_string_memory(destination) != 0 && tc_string(parts.types[index])) {
                tc_error(destination, (kc_english() ? "expected {tc_name(type_id)}, got result of type {tc_name(parts.types[index])}" : "сюда нужен {tc_name(type_id)}, а результат — {tc_name(parts.types[index])}"))
            }
            kc_note_mutation(destination, at)
            kc_typecheck_note_resize(destination, "=")
            if kc_arena_string_memory(destination) == 0 {
                kc_stored_into_part(destination, value, index)
            }
            kc_given_back(destination)
        }
        return
    }
    if values != places {
        vm_error(position, (kc_english() ? "{places} targets on the left, {values} values on the right" : "слева {places}, справа {values}"))
        return
    }
    if places > 1 {
        kc_check_assign_places(statement)
    }
    for index in 0..places {
        destination := kc_ob_item(3, statement, index)
        value := kc_ob_item(2, statement, index)
        at := kc_sc_position(0, destination)
        if da_discard(destination) {
            _ = kc_typecheck_expr(value, 0)
            kc_use_value(value, false)
            kc_tc_expr_set(destination, 2, kc_tc_expr(value, 2))
            kc_warn_discard(kc_tc_expr(value, 2), at)
            continue
        }
        type_id := kc_tc_expr(destination, 2)
        if places == 1 {
            tc_set_context(0, tc_expr_kind(destination) == ExprKind.Ident ? 1 : 0)
            type_id = tc_check_place(destination, true)
            tc_set_context(0, 0)
            kc_arena_assign(destination, type_id)
        }
        symbol := kc_tc_expr(destination, 8)
        if tc_expr_kind(destination) == ExprKind.Ident && symbol != 0 && kc_da_read(2, symbol, 0) != 0 && type_id == builtins.text_view {
            kc_da_write(1, value, 2, kc_da_read(2, symbol, 0))
        }
        memory := kc_arena_string_memory(destination)
        kc_da_write(1, value, 3, memory)
        base := kc_tc_expr(destination, 3)
        loan := memory != 0 ? kc_borrow_call_argument(base) : 0
        _ = kc_typecheck_expr(value, type_id)
        if loan != 0 {
            kc_view_used(loan, kc_vs_read(3, value, 0))
        }
        tc_expect_assignable(value, type_id)
        if tc_expr_kind(destination) == ExprKind.Field && base != 0 {
            tc_record_script_binding(kc_tc_expr(base, 2), kc_tc_expr(destination, 26), value)
        }
        kc_use_value_into(value, type_id)
        kc_record_cleanup(type_id, at)
        value_symbol := kc_tc_expr(value, 8)
        if kc_str_like(kc_tc_expr(value, 2)) && tc_expr_kind(value) == ExprKind.Ident && value_symbol != 0 && kc_tc_symbol(value_symbol, 4) != 0 && tc_expr_kind(destination) == ExprKind.Ident && symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Variable {
            da_moved_into(value, tc_native_text(tc_text(0, destination)), 0, kc_vs_read(4, position, 1), "=")
        }
        if places > 1 {
            continue
        }
        reduction := kc_typecheck_minmax_reduction(destination, value)
        kc_da_write(0, statement, 0, reduction)
        if reduction != 0 {
            kc_typecheck_parallel_reduction(symbol, reduction, position)
        }
        else {
            kc_note_mutation(destination, da_after(value))
        }
        kc_typecheck_note_resize(destination, "=")
        if memory == 0 {
            kc_stored_into(destination, value)
        }
        kc_given_back(destination)
    }
    if places > 1 {
        after := da_after(kc_ob_item(2, statement, values - 1))
        for index in 0..places {
            destination := kc_ob_item(3, statement, index)
            value := kc_ob_item(2, statement, index)
            if da_discard(destination) {
                continue
            }
            kc_note_mutation(destination, after)
            kc_typecheck_note_resize(destination, "=")
            if kc_da_read(1, value, 3) == 0 {
                kc_stored_into(destination, value)
            }
            kc_given_back(destination)
        }
    }
}

