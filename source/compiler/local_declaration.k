fun kc_check_var_decl(statement: int) {
    position := kc_sc_position(1, statement)
    node := kc_vf_statement_type(statement)
    explicit := kc_sc_statement(statement, 7) != 0 || kc_tr_node(node, 8, 0) != 0
    arena_expression := kc_ob_read(4, statement, 4)
    names := kc_ob_read(4, statement, 0)
    values := kc_ob_read(4, statement, 1)
    if names == 1 && values == 1 && kc_tc_expr(kc_ob_item(2, statement, 0), 65) != 0 {
        if node != 0 && !explicit {
            vm_error(position, (kc_english() ? "write a borrow as &T. For type inference use name := &value" : "тип заимствования записывается &T. Для вывода типа используйте name := &value"))
        }
        explicit = true
    }
    if explicit {
        kc_sc_statement_set(statement, 7, 1)
    }
    if node == 0 && !explicit && arena_expression == 0 && names == 1 && values == 1 {
        address := kc_ob_item(2, statement, 0)
        if tc_expr_kind(address) == ExprKind.Unary && LexKind(kc_tc_expr(address, 1)) == LexKind.Amp {
            place := kc_tc_expr(address, 3)
            type_id := tc_check_place(place, true)
            kc_tc_expr_set(address, 2, type_id)
            if tc_soa_whole(place) {
                tc_error(place, (kc_english() ? "a soa list element has no single address. Borrow a field" : "у элемента soa list нет одного адреса: возьмите ссылку на его поле"))
            }
            if tc_unaligned(place) {
                tc_error(place, (kc_english() ? "a mutable borrow of an unaligned @packed field is unsafe" : "* на невыровненное поле @packed небезопасен"))
            }
            if kc_arena_string_memory(place) != 0 {
                tc_error(place, (kc_english() ? "this string belongs to an arena. Borrow its containing struct" : "строка в арене: возьмите ссылку на содержащую её структуру"))
            }
            kc_note_mutation(place, kc_sc_position(0, place))
            kc_prepare_mutable_map_place(place, kc_sc_position(0, place))
            symbol := kc_declare_local(kc_ob_item(1, statement, 0), kc_ob_item(6, statement, 0), type_id)
            if kc_tc_symbol(symbol, 4) != 0 {
                kc_untrack_owned(symbol)
            }
            kc_sc_symbol_set(symbol, 4, 1)
            kc_da_write(2, symbol, 1, 1)
            path := vc_place(place)
            if path != 0 {
                kc_da_alias(symbol, path)
            }
            kc_da_append(0, statement, symbol)
            kc_view_stored_part(symbol, place, -1)
            return
        }
    }
    want := node != 0 ? kc_typecheck_resolve_type(node) : 0
    if explicit && tc_string(want) {
        want = builtins.text_view
    }
    if explicit && values == 0 && want != builtins.text_view {
        vm_error(position, (kc_english() ? "only a string view may be declared without a value, as in text: &string" : "без значения объявляют только строковый вид: text: &string"))
    }
    arena_string := arena_expression != 0 && tc_string(want)
    if arena_string {
        want = builtins.text_view
    }
    types: list[int]
    looks: list[bool]
    for _ in 0..names {
        looks.push(false)
    }
    arena_loan := 0
    arena_symbol := 0
    if arena_expression != 0 {
        arena_type := builtins.arena_id
        actual := kc_typecheck_expr(arena_expression, arena_type)
        kc_use_value(arena_expression, false)
        symbol := tc_expr_kind(arena_expression) == ExprKind.Ident ? kc_tc_expr(arena_expression, 8) : 0
        kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
        if actual != arena_type {
            tc_error(arena_expression, (kc_english() ? "expected an arena after in (level: arena), got {tc_name(actual)}" : "после in — арена (level: arena), а здесь {tc_name(actual)}"))
        } else if symbol == 0 || !((kind == TcSymbolKind.Variable && kc_vm_read(1, symbol, 1) == 0) || (kind == TcSymbolKind.Parameter && kc_da_read(2, symbol, 2) == 1)) {
            tc_error(arena_expression, (kc_english() ? "declare the arena in this function before the list: level: arena, then xs: list[T] in level. For a struct field use tiles: list[Tile] in mem" : "список в арене — у её переменной в этой же процедуре: level: arena, потом xs: list[T] in level (поле — в структуре: tiles: list[Tile] in mem)"))
        } else {
            arena_symbol = symbol
        }
        if tc_context(2) != 0 && arena_symbol != 0 {
            kc_typecheck_parallel_mutation(arena_expression, kc_bf_root_path(arena_symbol), position)
        }
        if want != 0 && !arena_string && tc_kind(want) != TcTypeKind.Map && (tc_kind(want) != TcTypeKind.List || kc_tc_type(want, 17) != 0 || kc_tc_type(want, 18) != 0) {
            name := tc_expr_name(arena_expression)
            vm_error(kc_vf_node(node, 2), (kc_english() ? "arenas support string, list[T] and map[K, V]. Use text: string in {name} or xs: list[T] in {name}. Got {tc_name(want)}" : "в арене — string, list[T] или map[K, V]: text: string in {name}, xs: list[T] in {name} (а здесь {tc_name(want)})"))
        }
        if arena_string && names != 1 {
            vm_error(position, (kc_english() ? "bind an arena string to one name, as in title: string in frame = ..." : "строка в арене — одно имя: title: string in frame = ..."))
        }
        if !arena_string {
            for index in 0..values {
                value := kc_ob_item(2, statement, index)
                if tc_expr_kind(value) != ExprKind.Literal || kc_tc_expr(value, 12) != 0 {
                    tc_error(value, (kc_english() ? "an arena list starts empty. Use xs: list[T] in {tc_expr_name(arena_expression)} followed by xs.push(...)" : "список в арене начинается пустым: xs: list[T] in {tc_expr_name(arena_expression)}, потом xs.push(...)"))
                }
            }
        }
        if arena_string && arena_symbol != 0 {
            for index in 0..values {
                kc_da_write(1, kc_ob_item(2, statement, index), 2, arena_symbol)
            }
            if values != 0 {
                arena_loan = kc_borrow_call_argument(arena_expression)
            }
        }
    }
    if values == 1 && names > 1 {
        value := kc_ob_item(2, statement, 0)
        actual := kc_typecheck_expr(value, 0)
        kc_use_value(value, true)
        parts := da_parts(actual, names)
        if !parts.valid {
            vm_error(position, (kc_english() ? "{names} names on the left but one value of type {tc_name(actual)} on the right" : "слева {names} имён, а справа одно значение типа {tc_name(actual)}"))
            for _ in 0..names {
                types.push(want != 0 ? want : builtins.int_id)
            }
        } else {
            for part in &parts.types {
                if want != 0 && part != want {
                    vm_error(position, (kc_english() ? "result has type {tc_name(part)}, declared type is {tc_name(want)}" : "результат типа {tc_name(part)}, а объявлен {tc_name(want)}"))
                }
                types.push(part)
            }
        }
    } else if values > 0 {
        if values != names {
            vm_error(position, (kc_english() ? "{names} names for {values} values" : "имён {names}, а значений {values}"))
        }
        for index in 0..values {
            value := kc_ob_item(2, statement, index)
            if explicit {
                kc_typecheck_explicit_string_gets(value)
            }
            actual := kc_typecheck_expr(value, want)
            if explicit && tc_unmarked_owner(value, actual) {
                tc_error(value, (kc_english() ? "use &{tc_text(0, value)} to borrow" : "для заимствования укажите &{tc_text(0, value)}"))
            }
            // A loan of an existing place keeps the representation of the
            // source. The declared &T only constrains the referent type.
            same_place := explicit && want != 0 && actual != 0 && !tc_string(want) &&
            tc_argument_unview(want) == tc_argument_unview(actual)
            if want != 0 && !same_place {
                tc_expect_assignable(value, want)
            }
            declared := want != 0 && !same_place ? want : actual
            if !arena_string && index < names && (declared == builtins.string_id || declared == builtins.text_view) && tc_string(actual) {
                declared = da_string_type(statement, value)
            }
            if explicit && !tc_string(declared) && kc_tc_type(declared, 12) != 0 && !tc_place(value) {
                tc_error(value, (kc_english() ? "borrowing requires an existing value. Save the temporary in a variable first" : "заимствование требует существующее значение; временное сохраните в обычную переменную"))
            }
            if index < names && da_looks(statement, value, declared) {
                looks[index] = true
                kc_use_value(value, false)
            } else {
                kc_use_value_into(value, declared)
                symbol := kc_tc_expr(value, 8)
                if index < names && tc_expr_kind(value) == ExprKind.Ident && symbol != 0 && kc_tc_symbol(symbol, 4) != 0 && arena_expression == 0 {
                    da_moved_into(value, kc_ob_item(1, statement, index), 0, kc_vs_read(4, position, 1), ":=")
                }
            }
            if actual == builtins.void_id {
                tc_error(value, (kc_english() ? "this expression has no value" : "у этого выражения нет значения"))
            }
            if tc_kind(actual) == TcTypeKind.Tuple {
                tc_error(value, (kc_english() ? "multiple results. Use a, b := ..." : "результатов несколько: a, b := ..."))
            }
            if index < names {
                types.push(declared)
            }
        }
    } else {
        name := names > 0 ? tc_text(11, kc_ob_item(1, statement, 0)) : ""
        if want == 0 {
            vm_error(position, (kc_english() ? "missing both a type and a value" : "нет ни типа, ни значения"))
        }
        else if want == builtins.void_id {
            vm_error(position, (kc_english() ? "variable {name} cannot have type void" : "переменная {name} не может иметь тип void"))
        }
        else {
            kc_vm_require_empty(want, position, tc_native_text((kc_english() ? "initial value of variable {name}" : "начальное значение переменной {name}")))
        }
        for _ in 0..names {
            types.push(want != 0 ? want : builtins.int_id)
        }
    }
    if arena_loan != 0 {
        kc_view_used(arena_loan, kc_vs_read(3, kc_ob_item(2, statement, values - 1), 0))
    }
    for index in 0..names {
        name := kc_ob_item(1, statement, index)
        type_id := index < types.len ? types[index] : builtins.int_id
        if tc_text(11, name) == "_" {
            kc_warn_discard(type_id, index < values ? kc_sc_position(0, kc_ob_item(2, statement, index)) : position)
        }
        if (tc_kind(type_id) == TcTypeKind.Array || tc_kind(type_id) == TcTypeKind.Struct) && !looks[index] && tc_stack_size_known(type_id) && kc_da_type_bytes(type_id) >= 1024 * 1024 {
            vm_error(position, (kc_english() ? "{tc_text(11, name)}: local value occupies {kc_da_type_bytes(type_id)} stack bytes (1 MiB limit per value). Use list or box" : "{tc_text(11, name)}: локальное значение занимает {kc_da_type_bytes(type_id)} байт на стеке (предел одного значения — 1 МиБ); используйте list или box"))
        }
        symbol := kc_declare_local(name, kc_ob_item(6, statement, index), type_id)
        kc_da_write(2, symbol, 5, explicit ? 1 : 0)
        if explicit && type_id != builtins.text_view {
            kc_sc_symbol_set(symbol, 1, 0)
        }
        kc_da_append(0, statement, symbol)
        if arena_symbol != 0 && (tc_kind(type_id) == TcTypeKind.List || tc_kind(type_id) == TcTypeKind.Map || arena_string) {
            kc_da_write(2, symbol, 0, arena_symbol)
            kc_da_append(1, arena_symbol, symbol)
        }
        if looks[index] {
            if kc_tc_symbol(symbol, 4) != 0 {
                kc_untrack_owned(symbol)
            }
            kc_da_write(2, symbol, 6, 1)
            kc_sc_symbol_set(symbol, 1, 0)
        }
        if kc_tc_symbol(symbol, 4) != 0 || (tc_text(11, name) == "_" && values != 0) {
            kc_record_cleanup(type_id, position)
        }
        if values == 1 && names > 1 {
            kc_view_stored_part(symbol, kc_ob_item(2, statement, 0), index)
        }
        else if index < values {
            kc_view_stored_part(symbol, kc_ob_item(2, statement, index), -1)
        }
    }
}

