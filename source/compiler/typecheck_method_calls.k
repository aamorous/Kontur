@safe extern fun kc_md_method(expression: int)

@safe extern fun kc_md_argument_set(expression, index, argument, name: int)

@safe extern fun kc_md_name(expression, name: int)

@safe extern fun kc_md_symbol(symbol, field, index: int) -> int

@safe extern fun kc_md_arena_list(expression, symbol: int)

@safe extern fun kc_md_packages(index: int) -> int

@safe extern fun kc_md_pool_exception(symbol: int, write: bool) -> int

@safe extern fun kc_md_db_selector(expression, type_id, name: int) -> bool

@safe extern fun kc_md_wait_operation(procedure, operation: int, write: bool) -> int

@safe extern fun kc_resource_text(path: int) -> int

fun tc_method_wait(expression: int, operation: &string) {
    tc_wait_at(kc_tc_expr(expression, 54), operation)
}

fun tc_wait_at(position: int, operation: &string) {
    procedure := tc_context(3)
    if procedure != 0 && kc_md_wait_operation(procedure, 0, false) == 0 {
        _ = kc_md_wait_operation(procedure, tc_native_text(operation), true)
    }
    if sc_context(23) != 0 {
        sp_error(position, (kc_english() ? "{operation} may wait inside lock. Release the lock before waiting" : "{operation} может ждать внутри lock. Выйдите из lock перед ожиданием"))
    }
}

fun tc_list_templates() -> int {
    existing := tc_context(25)
    if existing != 0 {
        return existing
    }
    code := kc_resource_text(tc_native_text("runtime/list_methods.k"))
    package_handle := kc_virtual_package(tc_native_text("list"), tc_native_text("k_builtin_list_"), false)
    kc_sp_package_scope(package_handle, kc_sp_new_scope())
    file := kc_source_append(package_handle, tc_native_text("<list>"), code, 0)
    saved := tc_generic_enter(package_handle)
    for index in 0..kc_sp_count(3, file) {
        gd_declare(kc_sp_item(3, file, index), package_handle)
    }
    tc_generic_restore(saved)
    tc_set_context(25, package_handle)
    return package_handle
}

fun tc_method_exclusive(expression: int, name: &string, receiver, argument: int) {
    mutable_args := kc_ca_vector_new()
    read_args := kc_ca_vector_new()
    kc_ca_vector_push(mutable_args, receiver)
    kc_ca_vector_push(read_args, argument)
    kc_check_call_exclusive(expression, name, mutable_args, read_args)
}

fun tc_method_lookup(name: int) -> int {
    scope := tc_context(19)
    for scope != 0 {
        symbol := kc_tc_name(0, name, scope, 0)
        if symbol != 0 {
            return symbol
        }
        scope = kc_tc_scope_info(scope, 0)
    }
    return 0
}

fun tc_method_ufcs(expression, callee, receiver, receiver_type: int, name: &string, wanted: int) -> int {
    symbol := 0
    selected: TcProcedurePick
    imports := tc_string(receiver_type) ? tc_file_imports(tc_context(12), kc_tc_expr(expression, 42)) : 0
    strings_package := imports != 0 ? kc_ts_map_get(imports, tc_native_text("strings")) : 0
    if strings_package != 0 && kc_call_package(strings_package, 0, 0) != 0 {
        candidate := kc_tc_name(0, tc_native_text(name), kc_tc_package_scope(strings_package), 0)
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            symbol = candidate
            selected = tc_pick_candidates(tc_symbol_candidates(candidate), receiver_type)
        }
    }
    if selected.concrete == 0 && selected.generic == 0 && tc_expr_kind(receiver) == ExprKind.Literal && kc_tc_expr(receiver, 34) != 0 && tc_generic_db_type(receiver_type, "Column") && name == "condition" {
        candidate := kc_tc_name(0, tc_native_text(name), kc_tc_package_scope(kc_tc_type(receiver_type, 24)), 0)
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            selected = tc_pick_candidates(tc_symbol_candidates(candidate), receiver_type)
            symbol = candidate
        }
    }
    if selected.concrete == 0 && selected.generic == 0 {
        candidate := tc_lookup_name(tc_native_text(name), kc_tc_expr(callee, 42), false)
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            selected = tc_pick_candidates(tc_symbol_candidates(candidate), receiver_type)
            if selected.concrete != 0 || selected.generic != 0 {
                symbol = candidate
            }
        }
    }
    owner := kc_tc_type(receiver_type, 24)
    if selected.concrete == 0 && selected.generic == 0 && owner != 0 && owner != tc_context(12) && !kc_tc_binding_package(owner) {
        candidate := kc_tc_name(0, tc_native_text(name), kc_tc_package_scope(owner), 0)
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            selected = tc_pick_candidates(tc_symbol_candidates(candidate), receiver_type)
            if selected.concrete != 0 || selected.generic != 0 {
                symbol = candidate
            }
        }
    }
    if selected.concrete == 0 && selected.generic == 0 && tc_kind(receiver_type) == TcTypeKind.Struct && kc_tc_type(receiver_type, 23) != 0 && tc_generic_db_type(kc_tc_field(receiver_type, 0, 0), "Table") && (name == "transaction" || name == "transaction_with" || name == "info" || name == "close" || name == "sync" || name == "monitor" || name == "backup") {
        database := kc_tc_type(kc_tc_field(receiver_type, 0, 0), 24)
        candidate := kc_tc_name(0, tc_native_text(name), kc_tc_package_scope(database), 0)
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            selected = tc_pick_candidates(tc_symbol_candidates(candidate), receiver_type)
            if selected.concrete != 0 || selected.generic != 0 {
                symbol = candidate
            }
        }
    }
    if selected.concrete == 0 && selected.generic != 0 {
        if tc_generic_db_package(kc_tc_proc(selected.generic, 4)) && !kc_md_db_selector(expression, receiver_type, tc_native_text(name)) {
            return builtins.int_id
        }
        lowered_name := tc_text(0, callee)
        if lowered_name != name {
            lowered := kc_tc_name(0, tc_native_text(&lowered_name), kc_tc_package_scope(kc_tc_proc(selected.generic, 4)), 0)
            selected = TcProcedurePick{}
            if lowered != 0 {
                selected = tc_pick_candidates(tc_symbol_candidates(lowered), receiver_type)
            }
            if selected.generic == 0 {
                tc_error(expression, (kc_english() ? "std:db: missing compound condition handler" : "std:db: нет обработчика составного условия"))
                return builtins.int_id
            }
        }
        kc_tc_expr_set(expression, 22, wanted)
        return kc_typecheck_generic_call(expression, selected.generic, receiver, false)
    }
    if symbol == 0 && tc_string(receiver_type) && name == "push_byte" {
        tc_error(callee, (kc_english() ? "append a byte with {tc_expr_name(receiver)}.push(u8(value)). Strings have no push_byte" : "байт добавляют через {tc_expr_name(receiver)}.push(u8(значение)); push_byte у строки нет"))
        tc_call_check_arguments(expression)
        return builtins.void_id
    }
    if symbol == 0 && tc_string(receiver_type) && (strings_package == 0 || kc_call_package(strings_package, 0, 0) == 0) && name != "push" && name != "clear" && name != "reserve" {
        candidate := 0
        for index in 0..kc_md_packages(-1) {
            if candidate != 0 {
                break
            }
            package_handle := kc_md_packages(index)
            if kc_call_package(package_handle, 0, 0) != 0 && tc_text(10, package_handle) == "strings" {
                candidate = kc_tc_name(0, tc_native_text(name), kc_tc_package_scope(package_handle), 0)
            }
        }
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            tc_error(callee, (kc_english() ? "{name} belongs to std:strings. Add import \"std:strings\" and call s.{name}(...)" : "{name} — из std:strings: import \"std:strings\", тогда s.{name}(...)"))
        } else {
            tc_error(callee, (kc_english() ? "strings have no {name}. Import \"std:strings\" for s.lines(), s.split(\",\"), s.trim(), etc." : "у строки нет {name}; её процедуры — в std:strings (import \"std:strings\", тогда s.lines(), s.split(\",\"), s.trim() ...)"))
        }
        tc_call_check_arguments(expression)
        return builtins.int_id
    }
    if symbol == 0 && receiver_type == builtins.text_view && (name == "push" || name == "clear" || name == "reserve") {
        tc_error(callee, (kc_english() ? "cannot call .{name} on a read-only string (&string or s[a..b]). Make an owned copy or accept a *string parameter" : "эта строка только читается (параметр &string, кусок s[a..b]) — .{name} нельзя; своя копия: m: string = ..., параметр, который меняют: *string"))
        tc_call_check_arguments(expression)
        return builtins.void_id
    }
    if symbol == 0 {
        tc_error(callee, (kc_english() ? "{tc_name(receiver_type)} has no .{name}() operation. Define a function {name} with a compatible first parameter" : "у {tc_name(receiver_type)} нет операции .{name}(); нужна функция {name} с подходящим первым параметром"))
        tc_call_check_arguments(expression)
        return builtins.int_id
    }
    if selected.concrete == 0 {
        first: string = (kc_english() ? "unavailable" : "нет")
        candidate := kc_tc_item(2, symbol, 0)
        if kc_tc_proc(candidate, 6) > 0 {
            type_id := kc_tc_parameter(candidate, 0, 0)
            first = type_id != 0 ? tc_name(type_id) : tc_text(9, kc_ts_proc(candidate, 2, 0))
        }
        tc_error(callee, (kc_english() ? "cannot call {name} on {tc_name(receiver_type)}. The first parameter of {name} is {first}" : "{name} нельзя вызвать у {tc_name(receiver_type)}: первый параметр {name} — {first}"))
        tc_call_check_arguments(expression)
        return builtins.int_id
    }
    return kc_typecheck_arguments(expression, selected.concrete, receiver, false, false)
}

fun tc_method_body(expression, wanted: int, receiver_loan: *int) -> int {
    callee := kc_tc_expr(expression, 3)
    receiver := kc_tc_expr(callee, 3)
    name := tc_text(0, callee)
    if name == "clone" && tc_expr_kind(receiver) == ExprKind.Call && kc_tc_expr(receiver, 3) != 0 && tc_expr_kind(kc_tc_expr(receiver, 3)) == ExprKind.Field && tc_text(0, kc_tc_expr(receiver, 3)) == "get" {
        kc_tc_expr_set(receiver, 38, 1)
    }
    if name == "each" && tc_expr_kind(receiver) == ExprKind.Call && kc_tc_expr(receiver, 3) != 0 && tc_expr_kind(kc_tc_expr(receiver, 3)) == ExprKind.Field && tc_text(0, kc_tc_expr(receiver, 3)) == "retain" {
        _ = kc_mh_expression(receiver, 1, 1, true)
    }
    receiver_type := kc_typecheck_expr(receiver, 0)
    fused := kc_mh_expression(receiver, 2, 0, false) != 0
    if fused {
        if !tc_need_args(receiver, 1, (kc_english() ? ".retain(test) takes one function" : ".retain(test): одна функция")) || !tc_need_args(expression, 1, (kc_english() ? ".each(action) takes one function" : ".each(action): одна функция")) {
            return builtins.void_id
        }
        test_name := tc_text(18, receiver, 0)
        action_name := tc_text(18, expression, 0)
        if (test_name.len != 0 && test_name != "test") || (action_name.len != 0 && action_name != "action") {
            tc_error(expression, (kc_english() ? "expected .retain(test: ...).each(action: ...)" : "ожидается .retain(test: ...).each(action: ...)"))
            return builtins.void_id
        }
        action := kc_tc_item(0, expression, 0)
        kc_md_argument_set(expression, 0, kc_tc_item(0, receiver, 0), tc_native_text(""))
        kc_ga_push_named(expression, action, tc_native_text(""))
        receiver = kc_tc_expr(kc_tc_expr(receiver, 3), 3)
        kc_tc_expr_set(callee, 3, receiver)
    }
    for index in 0..kc_tc_expr(expression, 12) {
        if !(receiver_type == builtins.string_id && name == "reserve") && kc_expression_has_effect(kc_tc_item(0, expression, index)) {
            receiver_loan = kc_borrow_address_argument(receiver)
            break
        }
    }
    kind := tc_kind(receiver_type)
    if kind == TcTypeKind.View || kind == TcTypeKind.Box || (kind == TcTypeKind.Shared && name != "clone") {
        receiver_type = tc_unbox(receiver)
        kind = tc_kind(receiver_type)
    }
    if kind == TcTypeKind.Struct {
        for index in 0..kc_tc_type(receiver_type, 23) {
            field_type := kc_tc_field(receiver_type, index, 0)
            if tc_text(15, receiver_type, index) != name || tc_kind(field_type) != TcTypeKind.Procedure {
                continue
            }
            tc_public(callee, kc_tc_type(receiver_type, 24), kc_tc_field(receiver_type, index, 1) != 0, &name, "pub {name}: fun(...)")
            kc_tc_expr_set(callee, 26, index)
            kc_tc_expr_set(callee, 15, -1)
            kc_tc_expr_set(callee, 2, field_type)
            return tc_check_value_call(expression, field_type)
        }
    }
    kc_md_method(expression)
    if kind == TcTypeKind.List && kc_tc_type(receiver_type, 18) == 0 && (name == "map" || name == "where" || name == "any" || name == "all" || name == "each" || name == "sum" || name == "retain") {
        if name == "retain" && kc_mh_expression(expression, 1, 0, false) != 0 {
            _ = kc_mh_expression(expression, 2, 1, true)
            return receiver_type
        }
        if !fused && !tc_need_args(expression, 1, (kc_english() ? ".{name}(callback) takes one function" : ".{name}(callback): одна функция")) {
            return builtins.int_id
        }
        if fused || name == "retain" {
            kc_typecheck_note_resize(receiver, "retain")
        }
        builtin := kc_tc_name(0, tc_native_text(fused ? "retain_each" : name), kc_tc_package_scope(tc_list_templates()), 0)
        if builtin == 0 || TcSymbolKind(kc_tc_symbol(builtin, 0)) != TcSymbolKind.Procedure || kc_tc_symbol(builtin, 7) == 0 {
            tc_error(expression, (kc_english() ? "missing template for list.{name}" : "не найден шаблон list.{name}"))
            return builtins.int_id
        }
        return kc_typecheck_generic_call(expression, kc_tc_item(2, builtin, 0), receiver, false)
    }
    union_node := kind == TcTypeKind.Union && name == "take" && kc_tc_expr(expression, 12) != 0 ? tc_type_of_expr(kc_tc_item(0, expression, 0)) : 0
    union_case := union_node != 0 && (tc_builtin_type_literal(kc_tc_item(0, expression, 0)) || tc_type_named(union_node) != 0)
    if kind == TcTypeKind.Union && (name == "get" || union_case) {
        extracting := name == "take"
        if !tc_need_args(expression, extracting ? 2 : 1, extracting ? (kc_english() ? "union.take(T, replacement) needs a variant type and a replacement union. A union cannot be empty" : "union.take(T, replacement): вариант и новая замена union; пустого union больше нет") : (kc_english() ? "union.get(T) takes one variant type" : "union.get(T): один тип варианта")) {
            return ti_type(TcTypeKind.Option, builtins.int_id)
        }
        node := tc_type_of_expr(kc_tc_item(0, expression, 0))
        if node == 0 {
            tc_error(expression, (kc_english() ? "expected a union variant type" : "нужен тип варианта union"))
            return ti_type(TcTypeKind.Option, builtins.int_id)
        }
        variant := kc_typecheck_resolve_type(node)
        index := tc_union_case(receiver_type, variant)
        if index < 0 {
            tc_error(expression, (kc_english() ? "{tc_name(variant)} is not a variant of {tc_name(receiver_type)}" : "{tc_name(variant)} не является вариантом {tc_name(receiver_type)}"))
            return ti_type(TcTypeKind.Option, builtins.int_id)
        }
        kc_tc_expr_set(expression, 26, index)
        _ = ti_type(TcTypeKind.Option, variant)
        if extracting {
            tc_set_call_kind(expression, CallKind.UnionTake)
            replacement := kc_tc_item(0, expression, 1)
            _ = kc_typecheck_expr(replacement, receiver_type)
            tc_expect_assignable(replacement, receiver_type)
            kc_use_value_into(replacement, receiver_type)
            target := kc_bf_root_path(0)
            if kc_place_path(receiver, target) && tc_moves_from_place(replacement, target) {
                tc_error(replacement, (kc_english() ? "union.take(T, replacement): the replacement cannot move the original union" : "union.take(T, replacement): замена не может перемещать забираемый union"))
            }
            kc_typecheck_mutable_receiver(receiver)
            return ti_type(TcTypeKind.Option, variant)
        }
        tc_set_call_kind(expression, CallKind.UnionGet)
        if kc_mh_expression(expression, 0, 0, false) != 0 {
            kc_typecheck_mutable_receiver(receiver)
        } else {
            tc_used(receiver)
        }
        return tc_get_result(expression, variant, "u.get(T)")
    }
    element := kc_tc_type(receiver_type, 1)
    if name == "send" && kind == TcTypeKind.Channel {
        tc_set_call_kind(expression, CallKind.ChanSend)
        tc_method_wait(expression, ".send()")
        tc_used(receiver)
        if tc_need_args(expression, 1, (kc_english() ? ".send(x) takes one value" : ".send(x): одно значение")) {
            argument := kc_tc_item(0, expression, 0)
            _ = kc_typecheck_expr(argument, element)
            tc_expect_assignable(argument, element)
            kc_use_value_into(argument, element)
        }
        return builtins.void_id
    }
    if name == "has" && kind == TcTypeKind.Set {
        tc_set_call_kind(expression, CallKind.SetHas)
        tc_used(receiver)
        if tc_need_args(expression, 1, (kc_english() ? ".has(x) takes an enum value" : ".has(x): значение перечисления")) {
            argument := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(argument, element)
            tc_used(argument)
            if actual != element {
                tc_error(argument, (kc_english() ? "{tc_name(receiver_type)} holds {tc_name(element)} values, got {tc_name(actual)}" : "в {tc_name(receiver_type)} — значения {tc_name(element)}, а здесь {tc_name(actual)}"))
            }
        }
        return builtins.bool_id
    }
    if (name == "has" || name == "get" || name == "remove") && kind == TcTypeKind.Map {
        if tc_need_args(expression, 1, (kc_english() ? ".{name}(key)" : ".{name}(ключ)")) {
            kc_typecheck_map_key(kc_tc_item(0, expression, 0), receiver_type)
        }
        if name == "has" {
            tc_set_call_kind(expression, CallKind.MapHas)
            tc_used(receiver)
            return builtins.bool_id
        }
        if name == "get" {
            tc_set_call_kind(expression, CallKind.MapGet)
            if kc_mh_expression(expression, 0, 0, false) != 0 {
                kc_typecheck_mutable_receiver(receiver)
            } else {
                tc_used(receiver)
            }
            return tc_get_result(expression, element, "m.get(k)")
        }
        tc_set_call_kind(expression, CallKind.MapRemove)
        kc_typecheck_mutable_receiver(receiver)
        kc_record_cleanup(kc_tc_type(receiver_type, 2), kc_tc_expr(expression, 54))
        return ti_type(TcTypeKind.Option, element)
    }
    if kind == TcTypeKind.Channel && (name == "try_recv" || name == "recv" || name == "close") {
        if name == "try_recv" {
            tc_set_call_kind(expression, CallKind.ChanTryRecv)
        } else if name == "recv" {
            tc_set_call_kind(expression, CallKind.ChanRecv)
            tc_method_wait(expression, ".recv()")
        } else {
            tc_set_call_kind(expression, CallKind.ChanClose)
        }
        tc_used(receiver)
        _ = tc_need_args(expression, 0, (kc_english() ? ".{name}() takes no arguments" : ".{name}() без аргументов"))
        return name == "close" ? builtins.void_id : ti_type(TcTypeKind.Option, element)
    }
    if kind == TcTypeKind.Mutex && name == "held_by_me" {
        tc_set_call_kind(expression, CallKind.MutexHeld)
        _ = kc_mc_state(0, 1, true)
        tc_used(receiver)
        _ = tc_need_args(expression, 0, (kc_english() ? ".held_by_me() takes no arguments" : ".held_by_me() без аргументов"))
        return builtins.bool_id
    }
    if kind == TcTypeKind.Atomic && (name == "load" || name == "store" || name == "add" || name == "swap" || name == "compare_swap") {
        tc_set_call_kind(expression, CallKind.AtomicOp)
        _ = kc_mc_state(0, 1, true)
        tc_used(receiver)
        count := name == "load" ? 0 : (name == "compare_swap" ? 2 : 1)
        if name == "add" && element == builtins.bool_id {
            tc_error(expression, (kc_english() ? "atomic[bool] does not support addition. Use store, swap or compare_swap" : "atomic[bool] не складывают: store, swap, compare_swap"))
        }
        description := count == 0 ? (kc_english() ? "no arguments" : "без аргументов") : (count == 1 ? (kc_english() ? "one value" : "одно значение") : (kc_english() ? "(expected, replacement)" : "(было, станет)"))
        if tc_need_args(expression, count, ".{name}: {description}") {
            for index in 0..kc_tc_expr(expression, 12) {
                argument := kc_tc_item(0, expression, index)
                _ = kc_typecheck_expr(argument, element)
                tc_expect_assignable(argument, element)
                tc_used(argument)
            }
        }
        return name == "store" ? builtins.void_id : (name == "compare_swap" ? builtins.bool_id : element)
    }
    if (kind == TcTypeKind.Future || kind == TcTypeKind.Thread) && name == "wait" {
        tc_set_call_kind(expression, kind == TcTypeKind.Future ? CallKind.FutureWait : CallKind.ThreadWait)
        tc_method_wait(expression, ".wait()")
        kc_typecheck_mutable_receiver(receiver)
        _ = tc_need_args(expression, 0, (kc_english() ? ".wait() takes no arguments" : ".wait() без аргументов"))
        return element
    }
    if kind == TcTypeKind.Future && name == "ready" {
        tc_set_call_kind(expression, CallKind.FutureReady)
        tc_used(receiver)
        _ = tc_need_args(expression, 0, (kc_english() ? ".ready() takes no arguments" : ".ready() без аргументов"))
        return builtins.bool_id
    }
    if kind == TcTypeKind.Pool && (name == "add" || name == "has" || name == "remove" || name == "get" || name == "clear") {
        if name == "add" {
            tc_set_call_kind(expression, CallKind.PoolAdd)
            kc_typecheck_mutable_receiver(receiver)
            if tc_need_args(expression, 1, (kc_english() ? ".add(x) takes one item" : ".add(x): один элемент")) {
                argument := kc_tc_item(0, expression, 0)
                _ = kc_typecheck_expr(argument, element)
                tc_expect_assignable(argument, element)
                kc_use_value_into(argument, element)
            }
            return ti_type(TcTypeKind.Handle, element)
        }
        if name == "clear" {
            tc_set_call_kind(expression, CallKind.PoolClear)
            kc_typecheck_mutable_receiver(receiver)
            kc_record_cleanup(element, kc_tc_expr(expression, 54))
            _ = tc_need_args(expression, 0, (kc_english() ? ".clear() takes no arguments" : ".clear() без аргументов"))
            return builtins.void_id
        }
        if tc_need_args(expression, 1, (kc_english() ? ".{name}(h) takes a handle" : ".{name}(h): ручка (handle)")) {
            kc_typecheck_handle_argument(kc_tc_item(0, expression, 0), receiver_type)
        }
        if name == "has" {
            tc_set_call_kind(expression, CallKind.PoolHas)
            tc_used(receiver)
            return builtins.bool_id
        }
        if name == "get" {
            tc_set_call_kind(expression, CallKind.PoolGet)
            if kc_mh_expression(expression, 0, 0, false) != 0 {
                kc_typecheck_mutable_receiver(receiver)
            } else {
                tc_used(receiver)
            }
            return tc_get_result(expression, element, "p.get(h)")
        }
        saved := kc_md_pool_exception(0, false)
        if name == "remove" && kc_tc_expr(expression, 12) == 1 {
            _ = kc_md_pool_exception(kc_pool_remove_current(receiver, kc_tc_item(0, expression, 0)), true)
        }
        kc_typecheck_mutable_receiver(receiver)
        _ = kc_md_pool_exception(saved, true)
        tc_set_call_kind(expression, CallKind.PoolRemove)
        return ti_type(TcTypeKind.Option, element)
    }
    if kind == TcTypeKind.List && kc_tc_type(receiver_type, 17) != 0 && (name == "push" || name == "insert" || name == "swap" || name == "pop" || name == "remove" || name == "swap_remove" || name == "clear" || name == "take") {
        tc_error(expression, (kc_english() ? "{tc_expr_name(receiver)} is a read-only slice. Use {tc_expr_name(receiver)}.clone() for an owned list" : "{tc_expr_name(receiver)} — вид на часть чужого списка, его только читают; свой — {tc_expr_name(receiver)}.clone()"))
        return builtins.void_id
    }
    if kc_tc_type(receiver_type, 29) != 0 {
        if name == "reset" {
            tc_set_call_kind(expression, CallKind.ArenaReset)
            kc_typecheck_mutable_receiver(receiver)
            _ = tc_need_args(expression, 0, (kc_english() ? ".reset() takes no arguments" : ".reset() без аргументов"))
            arena_symbol := tc_expr_kind(receiver) == ExprKind.Ident ? kc_tc_expr(receiver, 8) : 0
            if arena_symbol != 0 && kc_md_symbol(arena_symbol, 0, 0) != 0 {
                tc_error(receiver, (kc_english() ? "only the owner can reset an arena. {tc_text(4, arena_symbol)} is borrowed via * and may contain the caller's lists" : "сбрасывает арену её хозяин: {tc_text(4, arena_symbol)} — *-параметр, а в ней могут быть списки того, кто её дал"))
            } else if arena_symbol != 0 {
                for index in 0..kc_md_symbol(arena_symbol, 1, 0) {
                    bound := kc_md_symbol(arena_symbol, 2, index)
                    bound_type := kc_tc_symbol(bound, 1)
                    if tc_kind(bound_type) != TcTypeKind.List && tc_kind(bound_type) != TcTypeKind.Map {
                        continue
                    }
                    scope := tc_context(19)
                    native_name := kc_ca_metadata(bound, 20, 0)
                    for scope != 0 {
                        if kc_tc_name(0, native_name, scope, 0) == bound {
                            if tc_method_lookup(native_name) != bound {
                                tc_error(expression, (kc_english() ? "{tc_text(4, arena_symbol)}.reset() also clears {tc_text(4, bound)}, whose name is shadowed here. Rename the local variable" : "{tc_text(4, arena_symbol)}.reset() опустошает и {tc_text(4, bound)}, а его имя здесь занято другой переменной — переименуйте её"))
                            }
                            kc_md_arena_list(expression, bound)
                            kc_record_cleanup(bound_type, kc_tc_expr(expression, 54))
                            bound_expr := ast_like(ExprKind.Ident, expression)
                            kc_md_name(bound_expr, native_name)
                            kc_tc_expr_set(bound_expr, 8, bound)
                            kc_tc_expr_set(bound_expr, 2, bound_type)
                            kc_note_mutation(bound_expr, kc_tc_expr(bound_expr, 54))
                            break
                        }
                        scope = kc_tc_scope_info(scope, 0)
                    }
                }
            } else if tc_expr_kind(receiver) != ExprKind.Field {
                tc_error(receiver, (kc_english() ? ".reset() requires an arena in a variable or field" : ".reset() — у арены в переменной или в поле"))
            } else {
                base := kc_tc_expr(receiver, 3)
                owner := kc_tc_expr(base, 2)
                for index in 0..kc_tc_type(owner, 23) {
                    if kc_tc_field(owner, index, 2) == kc_tc_expr(receiver, 26) + 1 {
                        field := ast_like(ExprKind.Field, expression)
                        kc_tc_expr_set(field, 3, base)
                        kc_tc_expr_set(field, 26, index)
                        kc_md_name(field, tc_native_text(tc_text(15, owner, index)))
                        field_type := kc_tc_field(owner, index, 0)
                        kc_tc_expr_set(field, 2, field_type)
                        kc_record_cleanup(field_type, kc_tc_expr(expression, 54))
                        kc_note_mutation(field, kc_tc_expr(field, 54))
                    }
                }
            }
            return builtins.void_id
        }
        if name == "used" || name == "reserved" || name == "peak" || name == "growths" {
            tag := name == "used" ? CallKind.ArenaUsed : (name == "reserved" ? CallKind.ArenaReserved : (name == "peak" ? CallKind.ArenaPeak : CallKind.ArenaGrowths))
            tc_set_call_kind(expression, tag)
            tc_used(receiver)
            _ = tc_need_args(expression, 0, (kc_english() ? "arena metrics take no arguments" : "метрика арены без аргументов"))
            return builtins.int_id
        }
        if name == "reserve" || name == "reserve_virtual" || name == "trim" {
            tc_set_call_kind(expression, name == "trim" ? CallKind.ArenaTrim : (name == "reserve_virtual" ? CallKind.ArenaReserveVirtual : CallKind.ArenaReserve))
            tc_used(receiver)
            _ = tc_check_place(receiver, true)
            path := kc_bf_root_path(0)
            if tc_context(2) != 0 && kc_place_path(receiver, path) {
                kc_typecheck_parallel_mutation(receiver, path, kc_tc_expr(expression, 54))
            }
            if name == "trim" {
                _ = tc_need_args(expression, 0, ".trim()")
            } else if tc_need_args(expression, 1, (kc_english() ? "arena reserve expects a byte count" : "резерв арены: число байт")) {
                argument := kc_tc_item(0, expression, 0)
                _ = kc_typecheck_expr(argument, builtins.int_id)
                tc_expect_assignable(argument, builtins.int_id)
                tc_used(argument)
            }
            return name == "reserve_virtual" ? builtins.bool_id : builtins.void_id
        }
        tc_error(expression, name == "clone" || name == "take" ? (kc_english() ? "an arena cannot be copied or moved. It is released in its declaring scope or with .reset()" : "арену не скопировать и не забрать: она освобождается там, где объявлена (или .reset())") : (kc_english() ? "arena methods: .reset(), .reserve(bytes), .used(), .reserved(), .peak(), .growths()" : "у арены — .reset(), .reserve(bytes), .used(), .reserved(), .peak(), .growths()"))
        return builtins.void_id
    }
    if name == "clone" {
        leaf := receiver_type
        for tc_kind(leaf) == TcTypeKind.Option {
            leaf = kc_tc_type(leaf, 1)
        }
        if tc_kind(leaf) == TcTypeKind.View && kc_tc_type(kc_tc_type(leaf, 1), 29) != 0 {
            tc_error(expression, (kc_english() ? "cannot copy an arena through a borrow. Pass or borrow the owner" : "арену не скопировать через вид; передайте владельца или заимствуйте его"))
            return receiver_type
        }
        seen: list[int]
        if tc_holds_thread(receiver_type, &seen) {
            tc_error(expression, (kc_english() ? "cannot copy {tc_name(receiver_type)} because it contains a thread that can only be joined once" : "{tc_name(receiver_type)} не скопировать: в нём поток (thread), а его ждут один раз"))
            return receiver_type
        }
        resource := tc_holds_resource(receiver_type, &seen)
        if resource != 0 && kc_tc_type(resource, 26) != 0 {
            tc_error(expression, (kc_english() ? "cannot copy {tc_name(receiver_type)} because {tc_name(resource)} has a custom @drop ({tc_text(6, kc_tc_type(resource, 26))}) and must be released once. Move or borrow it with &" : "{tc_name(receiver_type)} не скопировать: у {tc_name(resource)} свой @drop ({tc_text(6, kc_tc_type(resource, 26))}) — отпускают один раз; передайте сам (он перейдёт) или по &"))
            return receiver_type
        }
        if resource != 0 {
            tc_error(expression, (kc_english() ? "cannot copy {tc_name(receiver_type)} because {tc_name(resource)} is a C @resource and must be released once. Move or borrow it with &" : "{tc_name(receiver_type)} не скопировать: {tc_name(resource)} — ресурс C (@resource), его отпускают один раз; передайте сам (он перейдёт) или по &"))
            return receiver_type
        }
        if kind != TcTypeKind.Void && kind != TcTypeKind.Pointer {
            _ = tc_need_args(expression, 0, (kc_english() ? ".clone() takes no arguments" : ".clone() без аргументов"))
            tc_set_call_kind(expression, CallKind.Clone)
            tc_used(receiver)
            return tc_clone_result_type(receiver_type)
        }
    }
    if name == "take" {
        if (kind == TcTypeKind.Map || kind == TcTypeKind.Pool) && kc_tc_expr(expression, 12) > 0 {
            argument := kc_tc_item(0, expression, 0)
            _ = kc_typecheck_expr(argument, receiver_type)
            if !tc_assignable(argument, receiver_type) {
                tc_error(expression, kind == TcTypeKind.Map ? (kc_english() ? "take(replacement) replaces the entire map. Use m.remove(k) to remove one key and return V?" : "take(replacement) забирает всю map и оставляет другую map; вынуть значение и удалить ключ — m.remove(k), результат V?") : (kc_english() ? "take(replacement) replaces the entire pool. Use p.remove(h) to remove one element and return T?" : "take(replacement) забирает весь pool и оставляет другой pool; вынуть элемент по ручке — p.remove(h), результат T?"))
                return ti_type(TcTypeKind.Option, element)
            }
        }
        if kind != TcTypeKind.Void {
            count := kc_tc_expr(expression, 12)
            _ = tc_need_args(expression, count != 0 ? 1 : 0, (kc_english() ? "use .take() to leave an empty value or .take(replacement) to specify one" : ".take() или .take(replacement): оставьте пустое значение или задайте замену явно"))
            tc_used(receiver)
            if count != 0 {
                replacement := kc_tc_item(0, expression, 0)
                _ = kc_typecheck_expr(replacement, receiver_type)
                tc_expect_assignable(replacement, receiver_type)
                kc_use_value_into(replacement, receiver_type)
                target := kc_bf_root_path(0)
                if kc_place_path(receiver, target) && tc_moves_from_place(replacement, target) {
                    tc_error(replacement, (kc_english() ? ".take(replacement) cannot move the original value into its replacement. Create a new value or use .clone()" : ".take(replacement): замена не может перемещать забираемое значение; создайте другое значение или его .clone()"))
                }
            } else {
                tc_require_empty(expression, receiver_type, (kc_english() ? ".take() leaves an empty value. Use .take(replacement) to specify a replacement" : ".take() оставляет пустое значение вместо забранного; для своей замены — .take(replacement)"))
            }
            tc_set_call_kind(expression, CallKind.Take)
            kc_typecheck_note_resize(receiver, "take")
            if !tc_place(receiver) {
                tc_error(receiver, (kc_english() ? ".take() requires a variable, field or element" : ".take() — у переменной, поля или элемента"))
            } else if tc_soa_whole(receiver) {
                tc_error(receiver, (kc_english() ? "{tc_expr_name(receiver)} is a soa list element. Copy it with {tc_expr_name(receiver)} or remove it with .remove(i)" : "{tc_expr_name(receiver)} — элемент soa list: его копия — {tc_expr_name(receiver)}, убрать — .remove(i)"))
            } else if !kc_place_mutable(receiver) {
                tc_error(receiver, (kc_english() ? "cannot modify {tc_expr_name(receiver)}: {move_why_immutable(receiver)}" : "{tc_expr_name(receiver)} нельзя менять: {move_why_immutable(receiver)}"))
            }
            kc_note_mutation(receiver, kc_tc_expr(receiver, 54))
            return receiver_type
        }
    }
    if name == "reserve" && (kind == TcTypeKind.List || kind == TcTypeKind.Map) {
        tc_set_call_kind(expression, kind == TcTypeKind.List ? CallKind.ListReserve : CallKind.MapReserve)
        if kc_tc_type(receiver_type, 17) != 0 {
            tc_error(receiver, (kc_english() ? "reserve requires an owned list" : "reserve — у своего списка, а не у вида на чужой"))
        }
        kc_typecheck_mutable_receiver(receiver)
        kc_typecheck_note_resize(receiver, "reserve")
        if tc_need_args(expression, 1, (kc_english() ? "reserve(n) takes a capacity in elements" : "reserve(n): вместимость в элементах")) {
            argument := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(argument, builtins.int_id)
            tc_used(argument)
            if !tc_integer(actual) {
                tc_error(argument, (kc_english() ? "reserve(n) requires an integer n" : "reserve(n): n — целое число"))
            }
        }
        return builtins.void_id
    }
    if name == "insert" && kind == TcTypeKind.List {
        tc_set_call_kind(expression, CallKind.ListInsert)
        kc_typecheck_mutable_receiver(receiver)
        kc_typecheck_note_resize(receiver, "insert")
        if tc_need_args(expression, 2, (kc_english() ? "insert(i, x) takes an insertion index and an item" : "insert(i, x): номер вставки и один элемент")) {
            position := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(position, builtins.int_id)
            tc_used(position)
            if !tc_integer(actual) {
                tc_error(position, (kc_english() ? "insertion index must be an integer, got {tc_name(actual)}" : "номер вставки — целое число, а здесь {tc_name(actual)}"))
            }
            value := kc_tc_item(0, expression, 1)
            _ = kc_typecheck_expr(value, element)
            tc_expect_assignable(value, element)
            kc_use_value_into(value, element)
        }
        return builtins.void_id
    }
    if name == "swap" && kind == TcTypeKind.List {
        tc_set_call_kind(expression, CallKind.ListSwap)
        kc_typecheck_mutable_receiver(receiver)
        if tc_need_args(expression, 2, (kc_english() ? "swap(i, j) takes two indices" : "swap(i, j): номера двух элементов")) {
            for index in 0..2 {
                argument := kc_tc_item(0, expression, index)
                actual := kc_typecheck_expr(argument, builtins.int_id)
                tc_used(argument)
                if !tc_integer(actual) {
                    tc_error(argument, (kc_english() ? "item index must be an integer, got {tc_name(actual)}" : "номер элемента — целое число, а здесь {tc_name(actual)}"))
                }
            }
        }
        return builtins.void_id
    }
    if name == "push" {
        if kind == TcTypeKind.List {
            tc_set_call_kind(expression, CallKind.ListPush)
            kc_typecheck_mutable_receiver(receiver)
            kc_typecheck_note_resize(receiver, "push")
            if tc_need_args(expression, 1, (kc_english() ? "push(x) takes one item" : "push(x): один элемент")) {
                argument := kc_tc_item(0, expression, 0)
                _ = kc_typecheck_expr(argument, element)
                tc_expect_assignable(argument, element)
                kc_use_value_into(argument, element)
            }
            return builtins.void_id
        }
        if receiver_type == builtins.string_id {
            tc_set_call_kind(expression, CallKind.StringPush)
            kc_typecheck_mutable_receiver(receiver)
            if tc_need_args(expression, 1, (kc_english() ? "s.push(x) takes one string" : "s.push(x): одна строка")) {
                argument := kc_tc_item(0, expression, 0)
                actual := kc_typecheck_expr(argument, builtins.text_view)
                tc_used(argument)
                if !tc_string(actual) && !tc_integer(actual) {
                    tc_error(argument, (kc_english() ? "string.push expects a string or character, got {tc_name(actual)}" : "push в string — строку или букву, а здесь {tc_name(actual)}"))
                }
                tc_method_exclusive(expression, "push", receiver, argument)
            }
            return builtins.void_id
        }
    }
    if receiver_type == builtins.string_id && (name == "clear" || name == "reserve") {
        tc_set_call_kind(expression, name == "clear" ? CallKind.StringClear : CallKind.StringReserve)
        kc_typecheck_mutable_receiver(receiver)
        kc_typecheck_note_resize(receiver, &name)
        if name == "clear" {
            _ = tc_need_args(expression, 0, (kc_english() ? "string.clear() takes no arguments" : "string.clear() без аргументов"))
        } else if tc_need_args(expression, 1, (kc_english() ? "string.reserve(n) takes a capacity in bytes" : "string.reserve(n): ёмкость в байтах")) {
            argument := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(argument, builtins.int_id)
            tc_used(argument)
            if !tc_integer(actual) {
                tc_error(argument, (kc_english() ? "string capacity must be an integer" : "ёмкость строки — целое число"))
            }
        }
        return builtins.void_id
    }
    if name == "get" && kind == TcTypeKind.List {
        tc_set_call_kind(expression, CallKind.ListGet)
        if tc_need_args(expression, 1, (kc_english() ? ".get(i) takes an item index" : ".get(i): номер элемента")) {
            argument := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(argument, builtins.int_id)
            tc_used(argument)
            if !tc_integer(actual) {
                tc_error(argument, (kc_english() ? "index must be an integer, got {tc_name(actual)}" : "номер — целое число, а здесь {tc_name(actual)}"))
            }
        }
        reference := kc_mh_expression(expression, 0, 0, false) != 0
        if reference && kc_tc_type(receiver_type, 18) != 0 {
            tc_error(expression, (kc_english() ? "if v := *{tc_expr_name(receiver)}.get(i) requires contiguous storage. Modify a soa list field directly with {tc_expr_name(receiver)}[i].x = ..." : "if v := *{tc_expr_name(receiver)}.get(i) — у soa list нет: элемент не одно место в памяти; {tc_expr_name(receiver)}[i].x = ... (меняет поле)"))
        } else if reference {
            if kc_tc_type(receiver_type, 17) != 0 {
                tc_error(expression, (kc_english() ? "{tc_expr_name(receiver)} is a read-only slice. Use if v := {tc_expr_name(receiver)}.get(i)" : "{tc_expr_name(receiver)} — вид на часть чужого списка, его только читают: if v := {tc_expr_name(receiver)}.get(i)"))
            } else {
                kc_typecheck_mutable_receiver(receiver)
            }
        } else {
            tc_used(receiver)
        }
        return tc_get_result(expression, element, "xs.get(i)")
    }
    if name == "pop" && kind == TcTypeKind.List {
        tc_set_call_kind(expression, CallKind.ListPop)
        kc_typecheck_mutable_receiver(receiver)
        kc_typecheck_note_resize(receiver, "pop")
        _ = tc_need_args(expression, 0, (kc_english() ? ".pop() takes no arguments" : ".pop() без аргументов"))
        return ti_type(TcTypeKind.Option, element)
    }
    if (name == "remove" || name == "swap_remove") && kind == TcTypeKind.List {
        tc_set_call_kind(expression, name == "remove" ? CallKind.ListRemove : CallKind.ListSwapRemove)
        kc_typecheck_mutable_receiver(receiver)
        kc_typecheck_note_resize(receiver, &name)
        if tc_need_args(expression, 1, (kc_english() ? ".{name}(i) takes an item index" : ".{name}(i): номер элемента")) {
            argument := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(argument, builtins.int_id)
            tc_used(argument)
            if !tc_integer(actual) {
                tc_error(argument, (kc_english() ? "index must be an integer, got {tc_name(actual)}" : "номер — целое число, а здесь {tc_name(actual)}"))
            }
        }
        return element
    }
    if name == "copy_from" && kind == TcTypeKind.List {
        tc_set_call_kind(expression, CallKind.ListCopy)
        if kc_tc_type(receiver_type, 18) != 0 {
            tc_error(expression, (kc_english() ? "copy_from does not support soa lists because fields are stored in separate arrays" : "copy_from у soa list нет: поля лежат в разных массивах"))
        }
        if kc_tc_type(element, 12) != 0 {
            tc_error(expression, (kc_english() ? "copy_from copies raw memory for numbers, vectors and structs of those types. For {tc_name(element)} use for i in 0..n {{ dst[i] = src[i].clone() }}" : "copy_from — для чисел, векторов и структур из них (память копируется как есть), а здесь {tc_name(element)}: for i in 0..n {{ dst[i] = src[i].clone() }}"))
        }
        base := kc_tc_expr(receiver, 3)
        base_type := kc_tc_expr(base, 2)
        raw := tc_expr_kind(receiver) == ExprKind.Index && base_type != 0 && tc_kind(base_type) == TcTypeKind.Pointer
        if !raw {
            if kc_tc_type(receiver_type, 17) != 0 {
                tc_error(receiver, (kc_english() ? "{tc_expr_name(receiver)} is a read-only list view. To modify a range, pass &xs[a..b] directly" : "{tc_expr_name(receiver)} — вид на чужой список, его только читают: часть, через которую меняют, — &xs[a..b] в параметр"))
            } else {
                kc_typecheck_mutable_receiver(receiver)
            }
            kc_note_mutation(receiver, kc_tc_expr(receiver, 54))
        }
        if tc_need_args(expression, 1, (kc_english() ? ".copy_from(src) takes one list" : ".copy_from(src): один список")) {
            argument := kc_tc_item(0, expression, 0)
            actual := kc_typecheck_expr(argument, ti_type(TcTypeKind.List, element))
            tc_used(argument)
            if tc_kind(actual) != TcTypeKind.List || kc_tc_type(actual, 1) != element {
                tc_error(argument, (kc_english() ? "copy_from expects list[{tc_name(element)}], got {tc_name(actual)}" : "copy_from — из list[{tc_name(element)}], а здесь {tc_name(actual)}"))
            }
            tc_method_exclusive(expression, "copy_from", receiver, argument)
        }
        return builtins.int_id
    }
    if name == "clear" && (kind == TcTypeKind.Map || kind == TcTypeKind.List) {
        tc_set_call_kind(expression, kind == TcTypeKind.Map ? CallKind.MapClear : CallKind.ListClear)
        kc_typecheck_mutable_receiver(receiver)
        kc_record_cleanup(kind == TcTypeKind.Map ? receiver_type : element, kc_tc_expr(expression, 54))
        if kind == TcTypeKind.List {
            kc_typecheck_note_resize(receiver, "clear")
        }
        _ = tc_need_args(expression, 0, (kc_english() ? ".clear() takes no arguments" : ".clear() без аргументов"))
        return builtins.void_id
    }
    return tc_method_ufcs(expression, callee, receiver, receiver_type, &name, wanted)
}

fun kc_typecheck_method_call(expression, wanted: int) -> int {
    loan := 0
    result := tc_method_body(expression, wanted, *loan)
    kc_finish_receiver_loan(loan, expression)
    return result
}
