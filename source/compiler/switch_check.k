@safe extern fun kc_sc_case_binding_from_statement(clause, statement: int)

fun sc_declare_case(clause, statement, type_id: int, bare: bool) -> int {
    position := bare ? kc_sc_position(6, statement) : kc_sc_position(2, clause)
    return kc_declare_local(kc_sc_text(3, clause), position, type_id)
}

@safe extern fun kc_sc_position(kind, owner: int) -> int

@safe extern fun kc_sc_case_variant(clause, variant: int)

@safe extern fun kc_sc_alias_part(symbol, path, part: int)

fun kc_switch_dynamic_patterns(statement: int) -> bool {
    subject := kc_tc_expr(kc_sc_statement(statement, 1), 2)
    for index in 0..kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        for item in 0..kc_sc_count(1, clause) {
            pattern := kc_sc_item(3, clause, item)
            if subject != 0 && tc_kind(subject) == TcTypeKind.Enum && tc_expr_kind(pattern) == ExprKind.Ident {
                variant := false
                for entry in 0..kc_tc_type(subject, 11) {
                    variant = variant || tc_text(0, pattern) == tc_text(7, subject, entry)
                }
                if variant {
                    continue
                }
            }
            if kc_tc_expr(pattern, 15) >= 0 {
                continue
            }
            if tc_expr_kind(pattern) == ExprKind.Range {
                if !tc_is_constant(kc_tc_expr(pattern, 3)) || !tc_is_constant(kc_tc_expr(pattern, 4)) {
                    return true
                }
            } else if !tc_is_constant(pattern) {
                return true
            }
        }
    }
    return false
}

fun sc_switch_body(statement, clause: int) {
    if kc_sc_statement(statement, 24) == 0 {
        index := 0
        for index < kc_sc_count(2, clause) {
            kc_check_statement(kc_sc_item(4, clause, index))
            index += 1
        }
        return
    }
    index := 0
    for index + 1 < kc_sc_count(2, clause) {
        kc_check_statement(kc_sc_item(4, clause, index))
        index += 1
    }
    value := kc_switch_arm(statement, clause)
    if value == 0 {
        sc_error(1, clause, (kc_english() ? "each arm of a switch expression must contain one expression" : "ветка switch-выражения содержит одно выражение"))
        return
    }
    wanted := kc_sc_statement(statement, 22)
    context := wanted != 0 ? wanted : kc_sc_statement(statement, 21)
    sample := kc_sc_statement(statement, 23)
    if wanted == 0 && sample != 0 && tc_literal(sample) && tc_literal(value) {
        context = 0
    }
    type_id := kc_typecheck_expr(value, context)
    if kc_sc_statement(statement, 23) == 0 {
        kc_sc_statement_set(statement, 23, value)
        kc_sc_statement_set(statement, 21, type_id)
    } else if wanted == 0 && type_id != kc_sc_statement(statement, 21) {
        previous := kc_sc_statement(statement, 21)
        if tc_literal(kc_sc_statement(statement, 23)) && tc_numeric(type_id) {
            kc_sc_statement_set(statement, 21, type_id)
        }
        else if tc_numeric_widen(previous, type_id) {
            kc_sc_statement_set(statement, 21, type_id)
        }
        else if tc_numeric_widen(type_id, previous) {}
        else if tc_numeric_widen(previous, builtins.int_id) && tc_numeric_widen(type_id, builtins.int_id) {
            kc_sc_statement_set(statement, 21, builtins.int_id)
        }
        else if tc_string(type_id) && tc_string(previous) {
            kc_sc_statement_set(statement, 21, builtins.text_view)
        }
        else {
            tc_error(value, (kc_english() ? "switch branches have different types: {tc_name(previous)} and {tc_name(type_id)}" : "ветки switch разного типа: {tc_name(previous)} и {tc_name(type_id)}"))
        }
    }
    if !tc_literal(value) {
        kc_sc_statement_set(statement, 23, value)
    }
}

fun sc_result_switch(statement, result: int) {
    kc_sc_statement_set(statement, 27, 1)
    if kc_sc_statement(statement, 6) != 0 || kc_sc_statement(statement, 26) != 0 {
        sc_error(0, statement, (kc_english() ? "match the complete result with switch value in operation() {{ case ok: ... case fail: ... }}" : "результат разбирают целиком: switch value in operation() {{ case ok: ... case fail: ... }}"))
    }
    expression := kc_sc_statement(statement, 1)
    kc_use_value(expression, true)
    kc_record_cleanup(result, kc_sc_position(0, expression))
    covered: list[bool] = {false, false, false}
    before, merged := kc_move_snapshot(), kc_move_snapshot()
    any_open := false
    index := 0
    for index < kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        kc_sc_case_set(clause, 2, 0)
        if kc_sc_case(clause, 1) != 0 && kc_sc_case(clause, 0) == 0 {
            branch := tc_text(0, kc_sc_item(3, clause, 0)) == "ok" ? 1 : 2
            kc_sc_case_set(clause, 0, branch)
            kc_sc_case_set(clause, 5, 0)
            kc_sc_case_binding_from_statement(clause, statement)
        } else if kc_sc_statement(statement, 29) != 0 && kc_sc_case(clause, 0) != 0 {
            sc_error(1, clause, (kc_english() ? "the switch already binds a name. Use case ok: or case fail:" : "имя уже объявлено у switch: используйте case ok: или case fail:"))
        }
        branch := kc_sc_case(clause, 0)
        if branch != 1 && branch != 2 {
            sc_error(1, clause, (kc_english() ? "{tc_name(result)} has two cases, case ok: and case fail:" : "у {tc_name(result)} две ветки: case ok: и case fail:"))
            branch = 1
        }
        else if covered[branch] {
            name := branch == 1 ? "ok" : "fail"
            sc_error(1, clause, (kc_english() ? "duplicate case {name}" : "case {name} уже есть"))
        }
        covered[branch] = true
        kc_move_restore(before)
        sc_set_context(2, 0)
        kc_sc_case_set(clause, 3, kc_sc_push_scope())
        payload := branch == 1 ? kc_tc_type(result, 1) : kc_tc_type(result, 2)
        bare := kc_sc_case(clause, 1) != 0
        if payload != builtins.void_id && kc_sc_case(clause, 4) == 0 && !bare {
            name := branch == 1 ? "ok" : "fail"
            sc_error(1, clause, (kc_english() ? "case {name} of {tc_name(result)} holds a value. Bind it or explicitly discard it with {name}(_)" : "case {name} у {tc_name(result)} содержит значение: назовите его или явно отбросьте через {name}(_)"))
        }
        if kc_sc_case(clause, 4) != 0 && sc_text(3, clause) != "_" {
            if payload == builtins.void_id && !bare {
                sc_error(1, clause, (kc_english() ? "ok() in {tc_name(result)} has no value" : "ok() у {tc_name(result)} не содержит значения"))
            }
            else if payload != builtins.void_id {
                symbol := sc_declare_case(clause, statement, payload, bare)
                kc_sc_case_set(clause, 2, symbol)
                if kc_contains_view(payload) {
                    kc_view_stored_part(symbol, expression, -1)
                }
            }
        }
        sc_switch_body(statement, clause)
        kc_tc_scope(false)
        if sc_context(2) == 0 {
            kc_move_merge(merged, kc_move_snapshot())
            any_open = true
        }
        index += 1
    }
    if !covered[1] {
        sc_error(0, statement, (kc_english() ? "switch over {tc_name(result)} is missing case ok:" : "switch по {tc_name(result)}: нет case ok:"))
    }
    if !covered[2] {
        sc_error(0, statement, (kc_english() ? "switch over {tc_name(result)} is missing case fail:" : "switch по {tc_name(result)}: нет case fail:"))
    }
    all_named := covered[1] && covered[2]
    kc_sc_statement_set(statement, 25, all_named ? 1 : 0)
    kc_move_restore(merged)
    sc_set_context(2, all_named && !any_open ? 1 : 0)
}

fun kc_check_switch(statement: int) {
    expression := kc_sc_statement(statement, 1)
    subject := kc_typecheck_expr(expression, 0)
    if tc_boxed(subject) {
        subject = tc_unbox(expression)
    }
    if tc_kind(subject) == TcTypeKind.Result {
        sc_result_switch(statement, subject)
        return
    }
    kc_use_value(expression, false)
    if tc_kind(subject) == TcTypeKind.Union {
        kc_check_union_switch(statement, subject)
        return
    }
    if kc_sc_statement(statement, 29) != 0 {
        sc_error(0, statement, (kc_english() ? "switch {sc_text(0, statement)} in x requires a union, got {tc_name(subject)}. Use switch x {{ ... }}" : "switch {sc_text(0, statement)} in x — по union, а здесь {tc_name(subject)}: switch x {{ ... }}"))
    }
    by_string := tc_string(subject)
    if !tc_integer(subject) && tc_kind(subject) != TcTypeKind.Enum && subject != builtins.bool_id && !by_string {
        tc_error(expression, (kc_english() ? "switch expects an integer, enum, bool or string, got {tc_name(subject)}" : "switch — по целому числу, перечислению, bool или строке; здесь {tc_name(subject)}"))
    }
    seen: map[string, bool]
    before, merged := kc_move_snapshot(), kc_move_snapshot()
    any_open, has_default := false, false
    patterns := kc_sc_statement(statement, 24) != 0 || kc_switch_dynamic_patterns(statement)
    unmatched := before
    fallback := 0
    index := 0
    for index < kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        if patterns {
            kc_move_restore(unmatched)
        }
        if kc_sc_case(clause, 0) != 0 {
            sc_error(1, clause, (kc_english() ? "case ok: and case fail: require T or E, got {tc_name(subject)}" : "case ok: и case fail: — у результата T or E, а здесь {tc_name(subject)}"))
        }
        if kc_sc_count(1, clause) == 0 {
            if has_default {
                sc_error(1, clause, (kc_english() ? "duplicate default branch" : "default уже есть"))
            }
            has_default = true
            if patterns {
                fallback = clause
                index += 1
                continue
            }
        }
        for item in 0..kc_sc_count(1, clause) {
            value := kc_sc_item(3, clause, item)
            if tc_expr_kind(value) == ExprKind.Range {
                if !tc_integer(subject) {
                    tc_error(value, (kc_english() ? "case ranges require integers, got {tc_name(subject)}" : "диапазон case — только для целых чисел; здесь {tc_name(subject)}"))
                }
                left, right := kc_tc_expr(value, 3), kc_tc_expr(value, 4)
                lo, hi := kc_typecheck_expr(left, subject), kc_typecheck_expr(right, subject)
                kc_use_value(left, false)
                kc_use_value(right, false)
                if lo != subject || hi != subject {
                    tc_error(value, (kc_english() ? "case bounds must have type {tc_name(subject)}" : "границы case должны иметь тип {tc_name(subject)}"))
                }
                if low := ce_integer(left) {
                    if high := ce_integer(right) {
                        descending := kc_tc_type(subject, 7) != 0 ? low > high : (low as u64) > (high as u64)
                        if descending || (low == high && kc_tc_expr(value, 40) == 0) {
                            tc_error(value, (kc_english() ? "empty case range. a..b excludes b and a..=b includes b" : "пустой диапазон case: a..b исключает b, a..=b включает b"))
                        }
                    }
                }
                kc_tc_expr_set(value, 2, subject)
                continue
            }
            if tc_kind(subject) == TcTypeKind.Enum && tc_expr_kind(value) == ExprKind.Ident {
                found := false
                for variant in 0..kc_tc_type(subject, 11) {
                    if tc_text(7, subject, variant) == tc_text(0, value) {
                        kc_tc_expr_set(value, 15, variant)
                        kc_tc_expr_set(value, 2, subject)
                        found = true
                    }
                }
                if found {
                    number := kc_tc_item(7, subject, kc_tc_expr(value, 15))
                    key := "n:{number as u64}"
                    if seen.has(key) {
                        tc_error(value, (kc_english() ? "duplicate case {tc_text(0, value)}" : "case {tc_text(0, value)} уже есть"))
                    }
                    seen[key] = true
                    continue
                }
            }
            if by_string {
                value_type := kc_typecheck_expr(value, builtins.text_view)
                kc_use_value(value, false)
                if !tc_string(value_type) {
                    tc_error(value, (kc_english() ? "case {tc_name(value_type)} cannot match a string switch" : "case {tc_name(value_type)}, а switch по строке"))
                }
                if tc_expr_kind(value) == ExprKind.String {
                    text := tc_text(2, value)
                    if seen.has(text) {
                        tc_error(value, (kc_english() ? "duplicate case '{text}'" : "case «{text}» уже есть"))
                    }
                    seen[text] = true
                }
                continue
            }
            value_type := kc_typecheck_expr(value, subject)
            if value_type != subject {
                tc_error(value, (kc_english() ? "case {tc_name(value_type)} cannot match a switch over {tc_name(subject)}" : "case {tc_name(value_type)}, а switch по {tc_name(subject)}"))
            }
            known := tc_kind(subject) == TcTypeKind.Enum && kc_tc_expr(value, 15) >= 0
            number: i64
            if known {
                number = kc_tc_item(7, subject, kc_tc_expr(value, 15))
            }
            else if tc_expr_kind(value) == ExprKind.Boolean {
                number = kc_tc_expr(value, 31)
                known = true
            }
            else if constant := ce_integer(value) {
                known = true
                number = constant
            }
            if !known && kc_sc_statement(statement, 24) != 0 && subject == builtins.bool_id {
                literal := ce_materialize(value, false)
                if literal != 0 && tc_expr_kind(literal) == ExprKind.Boolean {
                    number = kc_tc_expr(literal, 31)
                    known = true
                }
            }
            if known {
                key := "n:{number as u64}"
                if seen.has(key) {
                    tc_error(value, (kc_english() ? "duplicate case {expression_source_text(value)}" : "case {expression_source_text(value)} уже есть"))
                }
                seen[key] = true
            }
        }
        if patterns {
            unmatched = kc_move_snapshot()
        }
        kc_move_restore(patterns ? unmatched : before)
        sc_set_context(2, 0)
        kc_sc_case_set(clause, 3, kc_sc_push_scope())
        sc_switch_body(statement, clause)
        kc_tc_scope(false)
        if sc_context(2) == 0 {
            kc_move_merge(merged, kc_move_snapshot())
            any_open = true
        }
        index += 1
    }
    if fallback != 0 {
        kc_move_restore(unmatched)
        sc_set_context(2, 0)
        kc_sc_case_set(fallback, 3, kc_sc_push_scope())
        sc_switch_body(statement, fallback)
        kc_tc_scope(false)
        if sc_context(2) == 0 {
            kc_move_merge(merged, kc_move_snapshot())
            any_open = true
        }
    }
    all_named := false
    partial := kc_sc_statement(statement, 26) != 0
    if tc_kind(subject) == TcTypeKind.Enum && !has_default && !partial {
        count := kc_tc_type(subject, 11)
        covered: list[bool]
        for entry in 0..count + 1 {
            covered.push(false)
        }
        for clause_index in 0..kc_sc_statement(statement, 19) {
            clause := kc_sc_item(2, statement, clause_index)
            for item in 0..kc_sc_count(1, clause) {
                variant := kc_tc_expr(kc_sc_item(3, clause, item), 15)
                if variant >= 0 && variant < count {
                    covered[variant] = true
                }
            }
        }
        missing: string
        missing_count := 0
        for variant in 0..count {
            if !covered[variant] {
                if missing_count > 0 {
                    missing = "{missing}, "
                }
                missing = "{missing}{tc_text(7, subject, variant)}"
                missing_count += 1
            }
        }
        if missing_count > 0 {
            sc_error(0, statement, (kc_english() ? "switch over {tc_name(subject)} is missing case {missing}. Add it, use default or opt into part switch" : "switch по {tc_name(subject)}: нет case {missing} (или default; не все нарочно — part switch)"))
        }
        all_named = missing_count == 0
        kc_sc_statement_set(statement, 25, all_named ? 1 : 0)
    }
    if partial && tc_kind(subject) != TcTypeKind.Enum {
        sc_error(0, statement, (kc_english() ? "part switch requires an enum or union. A switch over {tc_name(subject)} already allows omitting default" : "part switch — по перечислению или union: у {tc_name(subject)} всех значений не перечислить, default и так не нужен"))
    }
    if !has_default && !all_named {
        if patterns {
            kc_move_merge(merged, unmatched)
        }
        any_open = true
    }
    kc_move_restore(merged)
    sc_set_context(2, any_open ? 0 : 1)
}

fun kc_check_union_switch(statement, union_type: int) {
    expression := kc_sc_statement(statement, 1)
    if !tc_place(expression) {
        tc_error(expression, (kc_english() ? "bind the union to a variable or field before switch v in x {{ ... }}" : "switch по union — у переменной или поля: x := ...; switch v in x {{ ... }}"))
    }
    else if kc_sc_statement(statement, 6) != 0 && !kc_place_mutable(expression) {
        tc_error(expression, (kc_english() ? "cannot modify {tc_expr_name(expression)}: {move_why_immutable(expression)}" : "{tc_expr_name(expression)} нельзя менять: {move_why_immutable(expression)}"))
    }
    count := kc_tc_type(union_type, 19)
    covered: list[bool]
    for index in 0..count + 1 {
        covered.push(false)
    }
    before, merged := kc_move_snapshot(), kc_move_snapshot()
    any_open, has_default, nil_seen := false, false, false
    index := 0
    for index < kc_sc_statement(statement, 19) {
        clause := kc_sc_item(2, statement, index)
        kc_sc_case_set(clause, 6, -1)
        types: list[int]
        for item in 0..kc_sc_count(1, clause) {
            value := kc_sc_item(3, clause, item)
            if tc_expr_kind(value) == ExprKind.Nil {
                if nil_seen {
                    tc_error(value, (kc_english() ? "duplicate case nil" : "case nil уже есть"))
                }
                nil_seen = true
                kc_sc_case_set(clause, 7, 1)
                kc_tc_expr_set(value, 2, union_type)
                continue
            }
            type_node := tc_type_of_expr(value)
            if type_node != 0 {
                types.push(type_node)
            }
            else {
                tc_error(value, (kc_english() ? "use a member type in a union case, as in case {tc_name(kc_tc_item(6, union_type, 0))}:" : "case у union — его тип: case {tc_name(kc_tc_item(6, union_type, 0))}:"))
            }
        }
        if kc_sc_count(1, clause) == 0 {
            if has_default {
                sc_error(1, clause, (kc_english() ? "duplicate default branch" : "default уже есть"))
            }
            has_default = true
        }
        for type_node in &types {
            case_type := kc_typecheck_resolve_type(type_node)
            variant := tc_union_case(union_type, case_type)
            if variant < 0 {
                sc_error(2, type_node, (kc_english() ? "{tc_name(union_type)} has no variant {tc_name(case_type)}" : "в {tc_name(union_type)} нет {tc_name(case_type)}"))
                continue
            }
            if covered[variant] {
                sc_error(2, type_node, (kc_english() ? "duplicate case {tc_name(case_type)}" : "case {tc_name(case_type)} уже есть"))
            }
            covered[variant] = true
            kc_sc_case_variant(clause, variant)
        }
        if kc_sc_case(clause, 7) != 0 && kc_sc_case(clause, 8) > 0 {
            sc_error(1, clause, (kc_english() ? "put case nil in a separate branch" : "case nil — отдельно от типов"))
        }
        kc_move_restore(before)
        sc_set_context(2, 0)
        kc_sc_case_set(clause, 3, kc_sc_push_scope())
        locked := false
        if kc_sc_statement(statement, 29) != 0 && kc_sc_case(clause, 8) == 1 && kc_sc_case(clause, 7) == 0 {
            variant := kc_sc_item(5, clause, 0)
            kc_sc_case_set(clause, 6, variant)
            symbol := ast_variable(kc_sc_text(0, statement), kc_sc_position(2, clause), kc_tc_item(6, union_type, variant))
            kc_sc_symbol_set(symbol, 1, kc_sc_statement(statement, 6))
            kc_sc_symbol_set(symbol, 4, 1)
            sc_assign_local_name(symbol)
            kc_sc_symbol_set(symbol, 3, tc_context(8))
            kc_sc_symbol_set(symbol, 2, sc_context(10))
            kc_sc_symbol_loops(symbol)
            path := vc_place(expression)
            if path != 0 {
                kc_sc_alias_part(symbol, path, tc_native_text("|{variant}"))
            }
            kc_sc_scope_bind(symbol, statement)
            kc_sc_case_set(clause, 2, symbol)
            locked = kc_lock_push(expression, kc_sc_position(2, clause), symbol, true)
        }
        sc_switch_body(statement, clause)
        if locked {
            kc_lock_pop()
        }
        kc_tc_scope(false)
        if sc_context(2) == 0 {
            kc_move_merge(merged, kc_move_snapshot())
            any_open = true
        }
        index += 1
    }
    if !has_default {
        missing: string
        missing_count := 0
        for variant in 0..count {
            if !covered[variant] {
                if missing_count > 0 {
                    missing = "{missing}, "
                }
                missing = "{missing}{tc_name(kc_tc_item(6, union_type, variant))}"
                missing_count += 1
            }
        }
        if missing_count > 0 && kc_sc_statement(statement, 26) == 0 {
            sc_error(0, statement, (kc_english() ? "switch over {tc_name(union_type)} is missing case {missing}. Add it, use default or opt into part switch" : "switch по {tc_name(union_type)}: нет case {missing} (или default; не все нарочно — part switch)"))
        }
        if kc_sc_statement(statement, 24) != 0 && missing_count == 0 {
            kc_sc_statement_set(statement, 25, 1)
            kc_sc_statement_set(statement, 35, nil_seen ? 0 : 1)
        }
        if !nil_seen && missing_count == 0 && !any_open {
            kc_sc_statement_set(statement, 35, 1)
        }
        else if !nil_seen {
            any_open = true
        }
    }
    kc_move_restore(merged)
    sc_set_context(2, any_open ? 0 : 1)
}

