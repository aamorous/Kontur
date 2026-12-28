@safe extern fun kc_mc_state(field, value: int, write: bool) -> int

@safe extern fun kc_mc_transfer(type_id, origin, why: int)

@safe extern fun kc_mc_group_set(group, field: int, value: bool)

@safe extern fun kc_mc_register_spawn(expression, procedure: int, as_task, grouped, result: bool)

@safe extern fun kc_mc_spawn_statement(expression: int) -> bool

fun tc_shared_handle(type_id: int) -> bool {
    kind := tc_kind(type_id)
    return kind == TcTypeKind.Channel || kind == TcTypeKind.Mutex || kind == TcTypeKind.Atomic || kind == TcTypeKind.Shared
}

fun tc_check_spawn(expression: int, as_task: bool) -> int {
    what := as_task ? "task" : "thread"
    into := as_task ? "в задачу" : "в поток"
    tc_set_call_kind(expression, as_task ? CallKind.TaskRun : CallKind.ThreadRun)
    nothing := as_task ? builtins.void_id : ti_type(TcTypeKind.Thread, builtins.void_id)
    count := kc_tc_expr(expression, 12)
    if count == 0 || tc_expr_kind(kc_tc_item(0, expression, 0)) != ExprKind.Ident {
        tc_error(expression, "{what} f(x): после {what} — имя процедуры и её аргументы")
        for index in 0..count {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
        }
        return nothing
    }
    function := kc_tc_item(0, expression, 0)
    symbol := tc_lookup_ident(function)
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure {
        tc_error(function, "{tc_text(0, function)} — не процедура")
        return nothing
    }
    if kc_tc_symbol(symbol, 7) != 1 || kc_tc_proc(kc_tc_item(2, symbol, 0), 0) > 0 {
        tc_error(function, "{what} f(x): процедура одна такая (не перегруженная и не обобщённая): {tc_text(0, function)}")
        return nothing
    }
    procedure := kc_tc_item(2, symbol, 0)
    kc_tc_expr_set(function, 8, symbol)
    call := ast_like(ExprKind.Call, expression)
    kc_tc_expr_set(call, 3, function)
    for index in 1..count {
        kc_ga_push_named(call, kc_tc_item(0, expression, index), tc_native_text(tc_text(18, expression, index)))
    }
    previous := kc_mc_state(3, 0, false)
    _ = kc_mc_state(3, call, true)
    _ = kc_typecheck_arguments(call, procedure, 0, false, false)
    _ = kc_mc_state(3, previous, true)
    kc_tc_expr_set(expression, 4, call)
    kc_tc_expr_set(expression, 7, procedure)
    name := tc_text(6, procedure)
    for index in 0..kc_tc_proc(procedure, 6) {
        type_id := kc_tc_parameter(procedure, index, 0)
        mode := kc_tc_parameter(procedure, index, 1)
        origin := ast_parameter_at(procedure, index)
        if mode == 1 {
            result_hint := as_task ? "по каналу" : "из wait()"
            sp_error(origin, "{name} идёт {into}: *-параметр нельзя (менялось бы из двух потоков); параметр T передаёт значение, а результат — {result_hint}")
        } else {
            kc_mc_transfer(type_id, call, tc_native_text("{name} идёт {into}: "))
            if mode == 0 && kc_tc_type(type_id, 12) != 0 && !tc_shared_handle(type_id) {
                sp_error(origin, "{name} идёт {into}: {tc_name(type_id)} передаётся по значению (отдать насовсем), иначе его читали бы два потока: {tr_text(kc_call_proc(procedure, 2, index))}: {tc_name(type_id)}")
            }
        }
    }
    group := tc_context(6)
    grouped := as_task && group != 0
    result := kc_tc_proc(procedure, 1)
    group_error := result == builtins.error_id || (tc_kind(result) == TcTypeKind.Result && kc_tc_type(result, 1) == builtins.void_id && kc_tc_type(result, 2) == builtins.string_id)
    if grouped {
        kc_tc_expr_set(expression, 27, kc_tc_group(group, 0, 0, false))
        kc_mc_group_set(group, 0, true)
        if group_error {
            kc_mc_group_set(group, 1, true)
        }
    }
    with_result := as_task && result != builtins.void_id && !(grouped && group_error)
    if with_result && kc_mc_spawn_statement(expression) {
        if group_error {
            tc_error(expression, "{name} идёт в задачу и возвращает void or string: её ошибку увидит group — group {{ task {name}(...) }}?; или h := task {name}(...), потом h.wait()")
        } else {
            tc_error(expression, "результат {name} ({tc_name(result)}) пропал бы: h := task {name}(...), потом h.wait()")
        }
        with_result = false
    }
    kc_mc_transfer(result, expression, tc_native_text("{name} идёт {into}: результат "))
    kc_mc_register_spawn(expression, procedure, as_task, grouped, with_result)
    if as_task {
        tc_set_context(9, 1)
        _ = kc_mc_state(1, 1, true)
    } else {
        _ = kc_mc_state(0, 1, true)
    }
    if with_result {
        _ = ti_type(TcTypeKind.Channel, result)
        return ti_type(TcTypeKind.Future, result)
    }
    return as_task ? builtins.void_id : ti_type(TcTypeKind.Thread, result)
}

fun tc_check_module_call(expression: int, module, name: &string, wanted: int) -> int {
    count := kc_tc_expr(expression, 12)
    if module == "embed" {
        return eb_file(expression, name)
    }
    if module == "json" && (name == "encode" || name == "pretty") {
        tc_set_call_kind(expression, name == "encode" ? CallKind.JsonEncode : CallKind.JsonPretty)
        json_used = true
        if count != 1 {
            tc_error(expression, "json.{name}(x): одно значение")
            for index in 0..count {
                _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
            }
            return builtins.string_id
        }
        argument := kc_tc_item(0, expression, 0)
        type_id := kc_typecheck_expr(argument, 0)
        tc_used(argument)
        _ = tc_json_type(type_id, argument, false, "json.{name}", *json_encode)
        return builtins.string_id
    }
    if module == "json" && name == "decode" {
        tc_set_call_kind(expression, CallKind.JsonDecode)
        json_used = true
        result := ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id)
        if count != 2 {
            tc_error(expression, "json.decode(текст, *x): текст и куда")
            for index in 0..count {
                _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
            }
            return result
        }
        source := kc_tc_item(0, expression, 0)
        type_id := kc_typecheck_expr(source, builtins.text_view)
        tc_used(source)
        if !tc_string(type_id) {
            tc_error(source, "json.decode: сначала текст, а здесь {tc_name(type_id)}")
        }
        destination := kc_tc_item(0, expression, 1)
        if tc_expr_kind(destination) != ExprKind.Unary || LexKind(kc_tc_expr(destination, 1)) != LexKind.Amp {
            tc_error(destination, "json.decode меняет x: json.decode(текст, *x)")
            _ = kc_typecheck_expr(destination, 0)
            return result
        }
        place := kc_tc_expr(destination, 3)
        type_id = kc_typecheck_expr(place, 0)
        kc_tc_expr_set(destination, 2, type_id)
        kc_typecheck_mutable_receiver(place)
        visited: map[int, bool]
        tc_json_construction(type_id, destination, *visited)
        _ = tc_json_type(type_id, destination, true, "json.decode", *json_decode)
        mutable_args := kc_ca_vector_new()
        read_args := kc_ca_vector_new()
        kc_ca_vector_push(mutable_args, place)
        kc_ca_vector_push(read_args, source)
        kc_check_call_exclusive(expression, "json.decode", mutable_args, read_args)
        return result
    }
    if module == "fmt" && (name == "print" || name == "println") {
        tc_set_call_kind(expression, CallKind.Print)
        tc_check_format_args(expression)
        return builtins.void_id
    }
    if module == "temp" && name == "format" {
        tc_error(kc_tc_expr(expression, 3), "temp.format больше нет: строка с {{x}} и так собирается в temp — \"…{{x}}…\"")
        tc_set_call_kind(expression, CallKind.TempFormat)
        tc_check_format_args(expression)
        return builtins.text_view
    }
    if module == "task" && (name == "#thread" || name == "#run") {
        return tc_check_spawn(expression, name == "#run")
    }
    if (module == "task" && (name == "run" || name == "go")) || (module == "thread" && name == "run") {
        what := module == "task" ? "task" : "thread"
        tc_error(kc_tc_expr(expression, 3), "{module}.{name} больше нет: {what} f(x) — процедура и её аргументы после слова {what}")
        return tc_check_spawn(expression, module == "task")
    }
    hint := wanted
    if module == "task" && name == "channel" {
        tc_error(kc_tc_expr(expression, 3), "task.channel больше нет: chan[T](n) — канал на n значений, тип в [ ]")
        tc_set_call_kind(expression, CallKind.TaskChannel)
        for index in 0..count {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), builtins.int_id)
        }
        return hint != 0 && tc_kind(hint) == TcTypeKind.Channel ? hint : ti_type(TcTypeKind.Channel, builtins.int_id)
    }
    if module == "task" && name == "#channel" {
        tc_set_call_kind(expression, CallKind.TaskChannel)
        tc_set_context(9, 1)
        if count != 1 {
            tc_error(expression, "chan[T](n): сколько значений помещается")
        } else {
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, builtins.int_id)
            tc_used(argument)
            if !tc_integer(type_id) {
                tc_error(argument, "место в канале — целое число")
            }
        }
        if kc_tc_expr(expression, 6) != 0 {
            hint = kc_typecheck_resolve_type(kc_tc_expr(expression, 6))
        }
        if hint == 0 || tc_kind(hint) != TcTypeKind.Channel {
            tc_error(expression, "какого типа канал — не видно: ch := chan[int](16)")
            return ti_type(TcTypeKind.Channel, builtins.int_id)
        }
        return hint
    }
    if module == "task" && name == "shared" {
        tc_set_call_kind(expression, CallKind.SharedNew)
        _ = kc_mc_state(0, 1, true)
        type_id := kc_tc_expr(expression, 6) != 0 ? kc_typecheck_resolve_type(kc_tc_expr(expression, 6)) : 0
        if type_id == 0 || tc_kind(type_id) != TcTypeKind.Shared {
            tc_error(expression, "shared[T](значение): тип в [ ]")
            return ti_type(TcTypeKind.Shared, builtins.int_id)
        }
        if count != 1 {
            tc_error(expression, "shared[T](значение): одно значение — то, что будут читать")
            return type_id
        }
        argument := kc_tc_item(0, expression, 0)
        element := kc_tc_type(type_id, 1)
        _ = kc_typecheck_expr(argument, element)
        tc_expect_assignable(argument, element)
        kc_use_value_into(argument, element)
        return type_id
    }
    if module == "task" && (name == "mutex" || name == "atomic") {
        mutex := name == "mutex"
        tc_set_call_kind(expression, mutex ? CallKind.MutexNew : CallKind.AtomicNew)
        _ = kc_mc_state(0, 1, true)
        type_id := kc_tc_expr(expression, 6) != 0 ? kc_typecheck_resolve_type(kc_tc_expr(expression, 6)) : 0
        if type_id == 0 || tc_kind(type_id) != (mutex ? TcTypeKind.Mutex : TcTypeKind.Atomic) {
            tc_error(expression, "{name}[T](значение): тип в [ ]")
            return ti_type(mutex ? TcTypeKind.Mutex : TcTypeKind.Atomic, builtins.int_id)
        }
        if count > 1 {
            tc_error(kc_tc_item(0, expression, 1), "{name}[T](значение): одно значение")
        }
        if count >= 1 {
            argument := kc_tc_item(0, expression, 0)
            element := kc_tc_type(type_id, 1)
            _ = kc_typecheck_expr(argument, element)
            tc_expect_assignable(argument, element)
            kc_use_value_into(argument, element)
        }
        return type_id
    }
    if module == "task" && name == "after" {
        tc_set_call_kind(expression, CallKind.TaskAfter)
        tc_set_context(9, 1)
        if count != 1 {
            tc_error(expression, "after(секунды): через сколько секунд")
        } else {
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, builtins.f64_id)
            tc_used(argument)
            if !tc_numeric(type_id) {
                tc_error(argument, "after — секунды числом, а здесь {tc_name(type_id)}")
            }
        }
        return ti_type(TcTypeKind.Channel, builtins.bool_id)
    }
    if module == "task" && name == "stopping" {
        tc_set_call_kind(expression, CallKind.TaskStopping)
        tc_set_context(9, 1)
        if count > 0 {
            tc_error(expression, "task.stopping() без аргументов")
        }
        return builtins.bool_id
    }
    if module == "thread" && name == "cpus" {
        tc_set_call_kind(expression, CallKind.ThreadCpus)
        _ = kc_mc_state(0, 1, true)
        if count > 0 {
            tc_error(expression, "thread.cpus() без аргументов")
        }
        return builtins.int_id
    }
    if module == "temp" && name == "cstr" {
        tc_set_call_kind(expression, CallKind.TempCstr)
        if count != 1 {
            tc_error(expression, "temp.cstr(s): одна строка")
            return ti_type(TcTypeKind.Pointer, builtins.u8_id)
        }
        argument := kc_tc_item(0, expression, 0)
        type_id := kc_typecheck_expr(argument, builtins.text_view)
        tc_used(argument)
        if !tc_string(type_id) {
            tc_error(argument, "temp.cstr — для строки, а здесь {tc_name(type_id)}")
        }
        return ti_type(TcTypeKind.Pointer, builtins.u8_id)
    }
    if module == "temp" && (name == "used" || name == "reset") {
        tc_set_call_kind(expression, name == "used" ? CallKind.TempUsed : CallKind.TempReset)
        if count > 0 {
            tc_error(expression, "temp.{name}() без аргументов")
        }
        if name == "reset" {
            _ = kc_note_path_mutation(kc_bf_root_path(loan_temp), kc_tc_expr(expression, 54))
            return builtins.void_id
        }
        return builtins.int_id
    }
    if module == "temp" && name == "reserve" {
        tc_set_call_kind(expression, CallKind.TempReserve)
        if count != 1 {
            tc_error(expression, "temp.reserve(n): запас памяти в байтах")
        } else {
            argument := kc_tc_item(0, expression, 0)
            _ = kc_typecheck_expr(argument, builtins.int_id)
            tc_expect_assignable(argument, builtins.int_id)
            tc_used(argument)
        }
        return builtins.void_id
    }
    tc_error(expression, "нет {module}.{name}")
    for index in 0..count {
        _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
    }
    return builtins.void_id
}

fun kc_typecheck_map_key_argument(type_id: int) -> int {
    key := kc_tc_type(type_id, 2)
    return key == builtins.string_id ? builtins.text_view : key
}

fun kc_typecheck_map_key(argument, map_type: int) {
    key := kc_tc_type(map_type, 2)
    expected := kc_typecheck_map_key_argument(map_type)
    actual := kc_typecheck_expr(argument, expected)
    tc_used(argument)
    if !(actual == key || tc_numeric_widen(actual, expected) || (expected == builtins.text_view && tc_string(actual))) {
        tc_error(argument, "ключ {tc_name(map_type)} — {tc_name(key)}, а здесь {tc_name(actual)}")
    }
}
