@safe extern fun kc_call_expr(expression, field: int) -> int

@safe extern fun kc_call_fallback(expression, fallback: int)

@safe extern fun kc_call_replace(expression, replacement: int)

@safe extern fun kc_call_explicit(expression, node: int)

@safe extern fun kc_call_package(owner, field, index: int) -> int

@safe extern fun kc_call_source(file, field: int) -> int

@safe extern fun kc_call_map(table, field, index: int) -> int

@safe extern fun kc_call_proc(procedure, field, index: int) -> int

@safe extern fun kc_call_proc_name(procedure, name: int)

@safe extern fun kc_call_module(symbol: int) -> int

@safe extern fun kc_call_node(node, field: int) -> int

@safe extern fun kc_call_node_set(node, field, value: int)

@safe extern fun kc_call_node_new(expression, name: int) -> int

@safe extern fun kc_call_node_wrap(node, name: int) -> int

fun tr_position(node: int) -> int = kc_tr_node(node, 13, 0)

fun tr_origin(node: int) -> int = ast_expression(ExprKind.Ident, tr_position(node))

@safe extern fun kc_call_qualified_type(expression: int) -> int

fun tc_need_args(expression, count: int, message: &string) -> bool {
    if kc_tc_expr(expression, 12) != count {
        tc_error(expression, message)
        return false
    }
    return true
}

fun tc_call_check_arguments(expression: int) {
    for index in 0..kc_tc_expr(expression, 12) {
        _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
    }
}

fun tc_type_of_expr(expression: int) -> int {
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Ident && kc_tc_expr(expression, 6) != 0 {
        return syntax_type(kc_tc_expr(expression, 6))
    }
    switch kind {
    case ExprKind.Integer, ExprKind.Unary, ExprKind.Binary, ExprKind.Call, ExprKind.Boolean, ExprKind.Float:
        result := kc_call_node_new(expression, tc_native_text(""))
        kc_call_node_set(result, 0, expression)
        return result
    case ExprKind.Fallback:
        left := tc_type_of_expr(kc_tc_expr(expression, 3))
        right := tc_type_of_expr(kc_tc_expr(expression, 4))
        if left == 0 || right == 0 {
            return 0
        }
        result := kc_call_node_new(expression, tc_native_text("or"))
        kc_call_node_set(result, 2, left)
        kc_call_node_set(result, 2, right)
        return result
    case ExprKind.Field:
        left := kc_tc_expr(expression, 3)
        if left != 0 && tc_expr_kind(left) == ExprKind.Ident && tc_text(1, left).len == 0 {
            return kc_call_qualified_type(expression)
        }
        return 0
    case ExprKind.Ident:
        result := kc_call_node_new(expression, tc_native_text(tc_text(0, expression)))
        kc_call_node_set(result, 1, tc_native_text(tc_text(1, expression)))
        return result
    case ExprKind.Index:
        base := tc_type_of_expr(kc_tc_expr(expression, 3))
        if base == 0 {
            return 0
        }
        value := kc_tc_expr(expression, 4)
        argument := 0
        switch tc_expr_kind(value) {
        case ExprKind.Integer:
            argument = kc_call_node_new(value, tc_native_text("#{kc_tc_expr(value, 17)}"))
        case ExprKind.Ident, ExprKind.Index, ExprKind.Fallback, ExprKind.Field:
            argument = tc_type_of_expr(value)
        case ExprKind.Binary, ExprKind.Unary, ExprKind.Call, ExprKind.Float, ExprKind.Boolean:
            argument = kc_call_node_new(value, tc_native_text(""))
            kc_call_node_set(argument, 0, value)
        default:
        }
        if argument == 0 {
            return 0
        }
        if kc_tc_expr(expression, 12) > 0 {
            kc_call_node_set(base, 2, argument)
            for index in 0..kc_tc_expr(expression, 12) {
                more := tc_type_of_expr(kc_tc_item(0, expression, index))
                if more == 0 {
                    return 0
                }
                kc_call_node_set(base, 2, more)
            }
            return base
        }
        if tc_text(11, kc_call_node(base, 2)) == "[]" || kc_call_node(base, 1) > 0 {
            result := kc_call_node_wrap(base, tc_native_text("[]"))
            kc_call_node_set(result, 2, base)
            kc_call_node_set(result, 2, argument)
            return result
        }
        kc_call_node_set(base, 2, argument)
        return base
    default:
        return 0
    }
}

fun tc_check_value_call(expression, type_id: int) -> int {
    callee := kc_tc_expr(expression, 3)
    if tc_kind(type_id) != TcTypeKind.Procedure {
        tc_error(callee, (kc_english() ? "{tc_expr_name(callee)} is not callable (type {tc_name(type_id)})" : "{tc_expr_name(callee)} — не процедура ({tc_name(type_id)}): вызвать нечего"))
        tc_call_check_arguments(expression)
        return builtins.int_id
    }
    tc_used(callee)
    signature := kc_tc_type(type_id, 15)
    name := kc_call_proc(signature, 3, 0)
    kc_call_proc_name(signature, tc_native_text(tc_expr_name(callee)))
    result := kc_typecheck_arguments(expression, signature, 0, false, false)
    kc_call_proc_name(signature, name)
    tc_set_call_kind(expression, CallKind.ProcValue)
    return result
}

struct TcProcedurePick {
    concrete, generic: int
}

fun tc_pick_candidates(candidates: &list[int], type_id: int, concrete: int = 0, generic: int = 0) -> TcProcedurePick {
    result := TcProcedurePick{concrete: concrete, generic: generic}
    for candidate in &candidates {
        if kc_tc_proc(candidate, 6) == 0 {
            continue
        }
        if kc_tc_proc(candidate, 0) == 0 && kc_tc_parameter(candidate, 0, 0) == type_id {
            result.concrete = candidate
        }
        else if kc_tc_proc(candidate, 0) > 0 && result.generic == 0 && kc_typecheck_param_fits(candidate, 0, type_id) {
            result.generic = candidate
        }
    }
    for candidate in &candidates {
        if result.concrete != 0 || type_id != builtins.string_id {
            break
        }
        if kc_tc_proc(candidate, 6) > 0 && kc_tc_proc(candidate, 0) == 0 && kc_tc_parameter(candidate, 0, 0) == builtins.text_view && kc_tc_parameter(candidate, 0, 1) == 0 {
            result.concrete = candidate
        }
    }
    return result
}

fun tc_symbol_candidates(symbol: int) -> list[int] {
    result: list[int]
    for index in 0..kc_tc_symbol(symbol, 7) {
        result.push(kc_tc_item(2, symbol, index))
    }
    return result
}

fun tc_binary_package(symbol: int) -> bool {
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Package {
        return false
    }
    owner := kc_tc_symbol(symbol, 16)
    return owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == "binary"
}

fun tc_file_imports(owner, file: int) -> int {
    if file >= 0 && file < tc_context(21) && kc_call_source(file, 0) == owner {
        return kc_call_source(file, 1)
    }
    return owner != 0 ? kc_call_package(owner, 2, 0) : 0
}

fun kc_typecheck_call(expression, wanted: int) -> int {
    callee := kc_tc_expr(expression, 3)
    if tc_call_kind(expression) == CallKind.EmbedProgram && kc_tc_expr(expression, 2) == ti_shader_program() {
        return ti_shader_program()
    }
    if kc_call_expr(expression, 0) != 0 {
        if tc_lookup_ident(callee) != 0 {
            fallback := kc_call_expr(expression, 1)
            if fallback != 0 {
                kc_call_replace(expression, fallback)
                return kc_typecheck_expr(expression, wanted)
            }
            tc_error(expression, (kc_english() ? "{tc_text(0, callee)} is a declared name. Use parentheses to call a regular function" : "{tc_text(0, callee)} — объявленное имя: обычную процедуру вызывают со скобками"))
            tc_call_check_arguments(expression)
            return builtins.int_id
        }
        kc_call_fallback(expression, 0)
    }
    kc_tc_expr_set(expression, 22, wanted)
    reflected := tc_expr_kind(callee) == ExprKind.Index ? kc_tc_expr(callee, 3) : callee
    subject := kc_tc_expr(reflected, 3)
    if tc_expr_kind(reflected) == ExprKind.Field && subject != 0 && tc_expr_kind(subject) == ExprKind.Ident && tc_text(1, subject).len == 0 {
        module := tc_lookup_ident(subject)
        if module != 0 && TcSymbolKind(kc_tc_symbol(module, 0)) == TcSymbolKind.Module && tc_text(11, kc_call_module(module)) == "reflect" {
            if tc_expr_kind(callee) == ExprKind.Index && kc_tc_expr(callee, 12) != 0 {
                tc_error(callee, (kc_english() ? "reflect.{tc_text(0, reflected)}[T]() requires exactly one type" : "reflect.{tc_text(0, reflected)}[T](): ровно один тип"))
                return builtins.int_id
            }
            return tc_check_reflect(expression, tc_text(0, reflected), tc_expr_kind(callee) == ExprKind.Index ? kc_tc_expr(callee, 4) : 0)
        }
    }
    if tc_expr_kind(callee) == ExprKind.Ident && tc_text(0, callee) == "#is" {
        tc_set_call_kind(expression, CallKind.TypeIs)
        value := kc_tc_item(0, expression, 0)
        source := kc_typecheck_expr(value, 0)
        if tc_kind(source) == TcTypeKind.View {
            source = tc_unbox(value)
        }
        source = ti_unview(source)
        if source == builtins.text_view {
            source = builtins.string_id
        }
        node := kc_tc_expr(expression, 6)
        target := kc_typecheck_resolve_type(node)
        if kc_call_node(node, 0) != 0 {
            sp_error(tr_position(node), (kc_english() ? "omit the borrow marker & from the type on the right of is" : "справа от is укажите тип без знака заимствования &"))
        }
        if source == builtins.void_id {
            tc_error(value, (kc_english() ? "is requires a value. This call returns nothing" : "is проверяет значение: вызов без результата проверять нельзя"))
        }
        tc_used(value)
        kc_tc_expr_set(expression, 24, target)
        kc_tc_expr_set(expression, 31, source == target ? 1 : 0)
        kc_tc_expr_set(expression, 26, tc_kind(source) == TcTypeKind.Union && source != target ? tc_union_case(source, target) : -1)
        return builtins.bool_id
    }
    if tc_expr_kind(callee) == ExprKind.Index && tc_expr_kind(kc_tc_expr(callee, 3)) == ExprKind.Ident {
        symbol := tc_lookup_ident(kc_tc_expr(callee, 3))
        generic := false
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Procedure {
            for candidate in &tc_symbol_candidates(symbol) {
                if kc_tc_proc(candidate, 0) != 0 {
                    generic = true
                }
            }
        }
        if generic {
            types: list[int] = {kc_tc_expr(callee, 4)}
            for index in 0..kc_tc_expr(callee, 12) {
                types.push(kc_tc_item(0, callee, index))
            }
            for syntax in &types {
                node := tc_type_of_expr(syntax)
                if node == 0 {
                    tc_error(syntax, (kc_english() ? "expected a type argument for the generic function" : "параметр обобщённой процедуры — тип"))
                    return builtins.int_id
                }
                kc_call_explicit(expression, node)
            }
            callee = kc_tc_expr(callee, 3)
            kc_tc_expr_set(expression, 3, callee)
        }
    }
    if tc_expr_kind(callee) != ExprKind.Ident && tc_expr_kind(callee) != ExprKind.Field {
        return tc_check_value_call(expression, kc_typecheck_expr(callee, 0))
    }
    if tc_expr_kind(callee) == ExprKind.Field {
        receiver := kc_tc_expr(callee, 3)
        if tc_expr_kind(receiver) == ExprKind.Ident {
            receiver_name := tc_text(0, receiver)
            module := tc_lookup_name(tc_native_text(&receiver_name), tc_context(18), false)
            if module != 0 && TcSymbolKind(kc_tc_symbol(module, 0)) == TcSymbolKind.Module {
                return tc_check_module_call(expression, tr_text(kc_call_module(module)), tc_text(0, callee), wanted)
            }
            if tc_text(1, receiver).len == 0 && tc_builtin_module(&receiver_name) && module == 0 {
                tc_error(receiver, (kc_english() ? "{receiver_name} is not imported. Add import \"std:{receiver_name}\"" : "{receiver_name} не подключён: import \"std:{receiver_name}\""))
                if kc_tc_expr(expression, 12) > 0 && tc_expr_kind(kc_tc_item(0, expression, 0)) == ExprKind.String {
                    kc_tc_expr_set(kc_tc_item(0, expression, 0), 9, 1)
                }
                tc_call_check_arguments(expression)
                return builtins.int_id
            }
            symbol := tc_lookup_ident(receiver)
            if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
                target := kc_tc_symbol(symbol, 1)
                if tc_kind(target) == TcTypeKind.Enum && tc_text(0, callee) == "parse" {
                    tc_set_call_kind(expression, CallKind.EnumParse)
                    kc_tc_expr_set(expression, 24, target)
                    if tc_need_args(expression, 1, (kc_english() ? "Enum.parse(x) expects a number or a string" : "Enum.parse(x): число или строка")) {
                        argument := kc_tc_item(0, expression, 0)
                        type_id := kc_typecheck_expr(argument, 0)
                        tc_used(argument)
                        if !tc_integer(type_id) && !tc_string(type_id) {
                            tc_error(expression, (kc_english() ? "Enum.parse(x) expects a number or a string, got {tc_name(type_id)}" : "Enum.parse(x): число или строка, а здесь {tc_name(type_id)}"))
                        }
                    }
                    return ti_type(TcTypeKind.Option, target)
                }
                tc_error(callee, (kc_english() ? "{tc_text(4, symbol)}.{tc_text(0, callee)}(...): call the method on a value of this type" : "{tc_text(4, symbol)}.{tc_text(0, callee)}(...): у типа нет процедур; вызывайте у значения"))
                return builtins.int_id
            }
        }
        return kc_typecheck_method_call(expression, wanted)
    }
    if tc_expr_kind(callee) == ExprKind.Ident {
        if tc_text(0, callee) == "*" && kc_tc_expr(callee, 6) != 0 {
            return tc_check_convert(expression, kc_typecheck_resolve_type(kc_tc_expr(callee, 6)))
        }
        if tc_text(0, callee) == "ptr" && kc_tc_expr(expression, 6) != 0 {
            return tc_check_convert(expression, kc_typecheck_resolve_type(kc_tc_expr(expression, 6)))
        }
    }
    if tc_expr_kind(callee) != ExprKind.Ident {
        tc_error(callee, (kc_english() ? "expected the name of a function to call" : "вызвать можно процедуру по имени"))
        return builtins.int_id
    }
    name := tc_text(0, callee)
    qualifier := tc_text(1, callee)
    if qualifier.len != 0 && name == "attach" && kg_import(callee, &qualifier, "engine:shader") {
        return kg_attach(expression, callee, wanted, &qualifier)
    }
    if qualifier.len != 0 && name == "run" && kg_scene_option(eb_key(expression, 0)) && kg_import(callee, &qualifier, "engine:system") {
        qualifier = "#app3d"
        kc_tc_expr_set(callee, 62, tc_native_text(&qualifier))
    }
    native_name := tc_native_text(&name)
    current_lookup := tc_lookup_name(native_name, tc_context(18), false)
    if qualifier.len != 0 && kc_call_package(tc_context(12), 0, 0) != 0 && tc_text(10, tc_context(12)) == "net" &&
    (name == "send_compact" || name == "append_compact" || name == "single_blob" || name == "adopt_blob") {
        symbol := tc_lookup_name(tc_native_text(&qualifier), kc_tc_expr(callee, 42), false)
        if tc_binary_package(symbol) {
            if name == "single_blob" || name == "adopt_blob" {
                return kc_typecheck_binary_blob(expression, name == "adopt_blob")
            }
            return kc_typecheck_binary_send(expression, kc_tc_symbol(symbol, 16), name == "append_compact")
        }
    }
    if qualifier.len != 0 && (name == "encode" || name == "decode" || name == "encode_compact" || name == "decode_compact") {
        symbol := tc_lookup_name(tc_native_text(&qualifier), kc_tc_expr(callee, 42), false)
        if tc_binary_package(symbol) {
            return tc_binary_call(expression, kc_tc_symbol(symbol, 16), &name)
        }
    }
    if qualifier.len == 0 && (name == "ok" || name == "fail") && current_lookup == 0 {
        return tc_check_result_constructor(expression, wanted, name == "ok")
    }
    if qualifier.len == 0 && name == "debug" && current_lookup == 0 {
        tc_set_call_kind(expression, CallKind.Debug)
        if kc_tc_expr(expression, 12) == 0 {
            tc_error(expression, (kc_english() ? "debug(x, ...) needs at least one value to display" : "debug(x, ...): что показать — хотя бы одно значение"))
        }
        for index in 0..kc_tc_expr(expression, 12) {
            argument := kc_tc_item(0, expression, index)
            if tc_text(18, expression, index).len != 0 {
                tc_error(argument, (kc_english() ? "debug takes positional arguments, as in debug(x, y)" : "у debug нет имён параметров: debug(x, y)"))
            }
            type_id := tc_check_print_value(argument)
            if type_id == builtins.void_id {
                tc_error(argument, (kc_english() ? "this expression has no value to display" : "у этого нет значения — показывать нечего"))
            }
            tc_note_print_type(type_id, 0)
        }
        return builtins.void_id
    }
    if qualifier.len == 0 {
        if name == "len" {
            tc_set_call_kind(expression, CallKind.Len)
            if !tc_need_args(expression, 1, (kc_english() ? "len(x) takes one argument" : "len(x): один аргумент")) {
                return builtins.int_id
            }
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, 0)
            tc_used(argument)
            if tc_kind(type_id) != TcTypeKind.List && tc_kind(type_id) != TcTypeKind.Array && !tc_string(type_id) {
                tc_error(argument, (kc_english() ? "len expects a list, array or string, got {tc_name(type_id)}" : "len — у списка, массива или строки, а здесь {tc_name(type_id)}"))
            }
            return builtins.int_id
        }
        if (name == "size_of" || name == "align_of" || name == "offset_of") && current_lookup == 0 {
            tc_set_call_kind(expression, CallKind.SizeOf)
            offset := name == "offset_of"
            if !tc_need_args(expression, offset ? 2 : 1, offset ? (kc_english() ? "offset_of(T, field) takes a type and a field name" : "offset_of(T, поле): тип и имя поля") : (kc_english() ? "{name}(T) expects one type" : "{name}(T): один тип")) {
                return builtins.int_id
            }
            argument := kc_tc_item(0, expression, 0)
            qualified := tc_expr_kind(argument) == ExprKind.Field && tc_expr_kind(kc_tc_expr(argument, 3)) == ExprKind.Ident
            node := qualified ? kc_call_qualified_type(argument) : tc_type_of_expr(argument)
            type_id := node != 0 ? kc_typecheck_resolve_type(node) : 0
            if type_id == 0 || type_id == builtins.void_id {
                tc_error(argument, (kc_english() ? "{name}(T) expects a type, as in size_of(Vertex) or size_of(vec3)" : "{name}(T): здесь нужен тип — size_of(Vertex), size_of(vec3)"))
                return builtins.int_id
            }
            if tc_kind(type_id) == TcTypeKind.Struct && !tc_algebra(type_id) {
                kc_typecheck_resolve_struct(type_id)
            }
            kc_tc_expr_set(expression, 24, type_id)
            if offset {
                field := kc_tc_item(0, expression, 1)
                kc_tc_expr_set(expression, 26, -1)
                if tc_expr_kind(field) != ExprKind.Ident {
                    tc_error(field, (kc_english() ? "the second argument of offset_of(T, field) must be a field name" : "offset_of(T, поле): второе — имя поля"))
                }
                else if tc_kind(type_id) != TcTypeKind.Struct {
                    tc_error(argument, (kc_english() ? "offset_of requires a struct, got {tc_name(type_id)}" : "offset_of — у структуры, а здесь {tc_name(type_id)}"))
                }
                else {
                    field_name := tc_text(0, field)
                    for index in 0..kc_tc_type(type_id, 23) {
                        if tc_text(15, type_id, index) == field_name {
                            kc_tc_expr_set(expression, 26, index)
                        }
                    }
                    if kc_tc_expr(expression, 26) < 0 {
                        tc_error(field, (kc_english() ? "{tc_name(type_id)} has no field {field_name}{tc_near_field(type_id, &field_name)}" : "у {tc_name(type_id)} нет поля {field_name}{tc_near_field(type_id, &field_name)}"))
                    }
                }
            }
            return builtins.int_id
        }
        if name == "addr" {
            tc_set_call_kind(expression, CallKind.Addr)
            tc_need_unsafe(expression, "addr(x)")
            if !tc_need_args(expression, 1, (kc_english() ? "addr(x) takes one variable, field or element" : "addr(x): одно место — переменная, поле или элемент")) {
                return ti_type(TcTypeKind.Pointer, builtins.void_id)
            }
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, 0)
            if !tc_place(argument) {
                tc_error(argument, (kc_english() ? "addr(x) requires a variable, field or element" : "addr(x): x — переменная, поле или элемент"))
            }
            else {
                kc_note_mutation(argument, kc_tc_expr(argument, 54))
            }
            return ti_type(TcTypeKind.Pointer, type_id)
        }
        if name == "new" {
            tc_set_call_kind(expression, CallKind.New)
            tc_need_unsafe(expression, "new(T)")
            if !tc_need_args(expression, 1, (kc_english() ? "new(T) takes one type" : "new(T): один тип")) {
                return ti_type(TcTypeKind.Pointer, builtins.int_id)
            }
            argument := kc_tc_item(0, expression, 0)
            node := tc_type_of_expr(argument)
            if node == 0 {
                tc_error(argument, (kc_english() ? "new(T) expects a type" : "new(T): T — тип"))
                return ti_type(TcTypeKind.Pointer, builtins.int_id)
            }
            type_id := kc_typecheck_resolve_type(node)
            if type_id == builtins.void_id {
                tc_error(argument, (kc_english() ? "cannot allocate void" : "new(void) не бывает"))
            }
            else {
                tc_require_empty(expression, type_id, (kc_english() ? "new(T) creates an empty value" : "new(T) создаёт пустое значение"))
            }
            kc_tc_expr_set(argument, 2, type_id)
            return ti_type(TcTypeKind.Pointer, type_id)
        }
        if name == "free" {
            tc_set_call_kind(expression, CallKind.Free)
            tc_need_unsafe(expression, "free(p)")
            if !tc_need_args(expression, 1, (kc_english() ? "free(p) takes one pointer" : "free(p): один указатель")) {
                return builtins.void_id
            }
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, 0)
            tc_used(argument)
            if tc_kind(type_id) != TcTypeKind.Pointer {
                tc_error(argument, (kc_english() ? "free requires a pointer returned by new(T), got {tc_name(type_id)}" : "free — для *T из new(T), а здесь {tc_name(type_id)}"))
            }
            return builtins.void_id
        }
        if name == "panic" || name == "assert" {
            panic := name == "panic"
            tc_set_call_kind(expression, panic ? CallKind.Panic : CallKind.Assert)
            if !tc_need_args(expression, 1, panic ? (kc_english() ? "panic(\"message\")" : "panic(\"сообщение\")") : (kc_english() ? "assert(condition)" : "assert(условие)")) {
                return builtins.void_id
            }
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, panic ? builtins.text_view : builtins.bool_id)
            tc_used(argument)
            if panic && !tc_string(type_id) {
                tc_error(argument, (kc_english() ? "panic expects a string" : "panic — со строкой"))
            }
            if !panic && type_id != builtins.bool_id {
                tc_error(argument, (kc_english() ? "assert expects bool" : "assert — с bool"))
            }
            return builtins.void_id
        }
        if name == "box" && current_lookup == 0 {
            tc_set_call_kind(expression, CallKind.BoxNew)
            inner := wanted != 0 && tc_kind(wanted) == TcTypeKind.Box ? kc_tc_type(wanted, 1) : 0
            if kc_tc_expr(expression, 12) != 1 {
                tc_error(expression, (kc_english() ? "box(value) takes one value" : "box(значение): одно значение"))
                tc_call_check_arguments(expression)
                return ti_type(TcTypeKind.Box, inner != 0 ? inner : builtins.int_id)
            }
            argument := kc_tc_item(0, expression, 0)
            type_id := kc_typecheck_expr(argument, inner)
            if inner == 0 {
                inner = type_id == builtins.text_view ? builtins.string_id : type_id
            }
            if kc_contains_view(inner) {
                tc_error(argument, (kc_english() ? "box owns its value, but {tc_name(inner)} is borrowed. Use .clone()" : "box хранит своё значение, а {tc_name(inner)} — заимствованный вид; используйте .clone()"))
            }
            tc_expect_assignable(argument, inner)
            if inner == builtins.void_id {
                tc_error(argument, (kc_english() ? "box(...) requires a value" : "box(...) — у значения"))
            }
            kc_use_value(argument, true)
            return ti_type(TcTypeKind.Box, inner)
        }
        if (name == "err" || name == "error") && current_lookup == 0 {
            tc_error(callee, (kc_english() ? "{name}(...) was removed. Errors are values. Return fail \"message\" or fail value" : "{name}(...) удалён: ошибка — обычное значение, возвращайте fail \"сообщение\" или fail value"))
            tc_call_check_arguments(expression)
            return builtins.int_id
        }
        if name == "string" {
            return tc_check_convert(expression, builtins.text_view)
        }
        if name == "str" && current_lookup == 0 {
            tc_error(callee, (kc_english() ? "str was removed. Use string(x) to borrow or x.clone() to copy" : "str больше нет: string(x) — вид для чтения, x.clone() — своя копия"))
            return tc_check_convert(expression, builtins.text_view)
        }
        builtin := kc_ti_lookup(native_name)
        if builtin != 0 && builtin != builtins.void_id {
            return tc_check_convert(expression, builtin)
        }
    }
    symbol := tc_lookup_ident(callee)
    current := tc_context(3)
    if symbol == 0 && qualifier.len == 0 && current != 0 && kc_call_proc(current, 0, 0) != 0 && kc_tc_expr(expression, 12) != 0 {
        argument := kc_tc_item(0, expression, 0)
        first := tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp ? kc_tc_expr(argument, 3) : argument
        type_id := kc_typecheck_expr(first, 0)
        owner := kc_tc_type(type_id, 24)
        candidate := owner != 0 ? kc_tc_name(0, native_name, kc_tc_package_scope(owner), 0) : 0
        if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
            chosen := tc_pick_candidates(tc_symbol_candidates(candidate), type_id)
            if chosen.concrete != 0 {
                kc_tc_expr_set(callee, 8, candidate)
                return kc_typecheck_arguments(expression, chosen.concrete, 0, true, false)
            }
            if chosen.generic != 0 {
                kc_tc_expr_set(callee, 8, candidate)
                return kc_typecheck_generic_call(expression, chosen.generic, 0, true)
            }
        }
    }
    if symbol != 0 && (TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Variable || TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Parameter || TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global) && kc_tc_symbol(symbol, 1) != 0 && tc_kind(kc_tc_symbol(symbol, 1)) == TcTypeKind.Procedure {
        index := tc_lifted_callback_index(symbol)
        if index >= 0 {
            kc_tc_expr_set(callee, 10, 1)
            for capture in 0..kc_tc_item(5, current, index) {
                name := kc_call_proc(current, 2, kc_call_proc(current, 1, index) + capture)
                argument := ast_like(ExprKind.Ident, kc_tc_expr(expression, 3))
                kc_tc_expr_set(argument, 60, name)
                kc_sc_append_argument(expression, argument)
            }
        }
        return tc_check_value_call(expression, kc_typecheck_expr(callee, 0))
    }
    if symbol == 0 {
        imported := qualifier.len != 0 ? tc_lookup_name(tc_native_text(&qualifier), kc_tc_expr(callee, 42), false) : 0
        skipped := 0
        if imported != 0 && TcSymbolKind(kc_tc_symbol(imported, 0)) == TcSymbolKind.Package && kc_tc_binding_package(kc_tc_symbol(imported, 16)) {
            skipped = kc_call_package(kc_tc_symbol(imported, 16), 3, native_name)
        }
        if skipped != 0 {
            tc_error(callee, (kc_english() ? "{qualifier}.{name} is unavailable: {tc_text(11, skipped)}. Add a C wrapper in your .c file" : "{qualifier}.{name} нет: {tc_text(11, skipped)} (Kontur такую не зовёт; обёртка на C — в своём .c)"))
        }
        else if qualifier.len != 0 {
            tc_error(callee, (kc_english() ? "package {qualifier} has no function {name}" : "в пакете {qualifier} нет процедуры {name}"), true)
        }
        else {
            imports := tc_file_imports(current != 0 ? kc_tc_proc(current, 4) : 0, kc_tc_expr(callee, 42))
            found: string
            for index in 0..kc_call_map(imports, 0, 0) {
                if found.len != 0 {
                    break
                }
                owner := kc_call_map(imports, 1, index)
                candidate := owner != 0 ? kc_tc_name(0, native_name, kc_tc_package_scope(owner), 0) : 0
                if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
                    found = tc_text(11, kc_call_map(imports, 2, index))
                }
            }
            if found.len != 0 {
                tc_error(callee, (kc_english() ? "unknown function: {name}. Did you mean {found}.{name}?" : "нет такой процедуры: {name} — может, {found}.{name}?"), true)
            }
            else {
                tc_error(callee, (kc_english() ? "unknown function: {name}" : "нет такой процедуры: {name}"), true)
            }
        }
        tc_call_check_arguments(expression)
        return builtins.int_id
    }
    kc_tc_expr_set(callee, 8, symbol)
    builtin := qualifier.len == 0 ? kc_ti_lookup(native_name) : 0
    if TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type || builtin != 0 {
        return tc_check_convert(expression, TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type ? kc_tc_symbol(symbol, 1) : builtin)
    }
    if TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure {
        tc_error(callee, (kc_english() ? "{name} is not a function" : "{name} — не процедура"))
        return builtins.int_id
    }
    candidates := tc_symbol_candidates(symbol)
    procedure := candidates[0]
    if candidates.len == 1 && kc_tc_proc(procedure, 0) > 0 {
        return kc_typecheck_generic_call(expression, procedure, 0, false)
    }
    if candidates.len == 1 && kc_tc_expr(expression, 12) == kc_tc_proc(procedure, 6) && kc_tc_expr(expression, 12) >= 1 &&
    kc_tc_expr(expression, 12) <= 2 && kc_ts_proc(procedure, 0, 0) != 0 && ts_has_attr(procedure, "compute") {
        values := kc_tc_item(0, expression, 0)
        if tc_expr_kind(values) == ExprKind.Unary && LexKind(kc_tc_expr(values, 1)) == LexKind.Amp &&
        tc_text(18, expression, 0).len == 0 {
            return sh_dispatch(expression, callee, values, procedure)
        }
    }
    if candidates.len > 1 {
        if kc_call_package(kc_tc_proc(procedure, 4), 1, 0) != 0 {
            return kc_typecheck_cpp_overload(expression, symbol)
        }
        explicit := kc_call_expr(expression, 2) != 0
        if kc_tc_expr(expression, 12) == 0 {
            for candidate in &candidates {
                if !explicit && kc_tc_proc(candidate, 6) == 0 && kc_tc_proc(candidate, 0) == 0 {
                    return kc_typecheck_arguments(expression, candidate, 0, false, false)
                }
            }
            tc_error(expression, (kc_english() ? "{name} has multiple overloads. Supply the first argument" : "{name}: процедур несколько — нужен первый аргумент"))
            return builtins.int_id
        }
        argument := kc_tc_item(0, expression, 0)
        first := tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp ? kc_tc_expr(argument, 3) : argument
        if tc_expr_kind(first) == ExprKind.Literal && kc_tc_expr(first, 6) != 0 {
            chosen := tc_pick_candidates(&candidates, kc_typecheck_resolve_type(kc_tc_expr(first, 6)))
            selected := chosen.concrete != 0 ? chosen.concrete : chosen.generic
            if selected != 0 && kc_tc_parameter(selected, 0, 1) == 0 {
                tc_read_literal(first)
            }
        }
        first_type := kc_typecheck_expr(first, 0)
        if tc_kind(first_type) == TcTypeKind.View {
            first_type = tc_unbox(first)
        }
        procedure = 0
        for candidate in &candidates {
            if !explicit && kc_tc_proc(candidate, 0) == 0 && kc_tc_proc(candidate, 6) > 0 && kc_tc_parameter(candidate, 0, 0) == first_type {
                procedure = candidate
            }
        }
        if procedure == 0 && !explicit && tc_literal(first) && tc_numeric(first_type) {
            for target in & {
                builtins.f64_id, builtins.f32_id
            } {
                if procedure != 0 {
                    break
                }
                for candidate in &candidates {
                    if kc_tc_proc(candidate, 0) == 0 && kc_tc_proc(candidate, 6) > 0 && kc_tc_parameter(candidate, 0, 0) == target {
                        procedure = candidate
                    }
                }
            }
            for candidate in &candidates {
                if procedure != 0 || !tc_integer(first_type) || tc_has_float(first) {
                    break
                }
                if kc_tc_proc(candidate, 0) == 0 && kc_tc_proc(candidate, 6) > 0 && tc_integer(kc_tc_parameter(candidate, 0, 0)) {
                    procedure = candidate
                }
            }
            if procedure != 0 {
                return kc_typecheck_arguments(expression, procedure, 0, false, false)
            }
        }
        if procedure == 0 {
            for candidate in &candidates {
                if kc_tc_proc(candidate, 0) > 0 && kc_typecheck_param_fits(candidate, 0, first_type) {
                    return kc_typecheck_generic_call(expression, candidate, 0, !(tc_literal(first) && tc_numeric(first_type)))
                }
            }
            tc_error(expression, (kc_english() ? "no overload of {name} for {tc_name(first_type)}" : "нет {name} для {tc_name(first_type)}"))
            return builtins.int_id
        }
        return kc_typecheck_arguments(expression, procedure, 0, true, false)
    }
    return kc_typecheck_arguments(expression, procedure, 0, false, false)
}
