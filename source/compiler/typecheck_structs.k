@safe extern fun kc_ts_struct(type_id, field, index: int) -> int

@safe extern fun kc_ts_position(type_id, kind, index: int) -> int

@safe extern fun kc_ts_field(type_id, index, field: int) -> int

@safe extern fun kc_ts_actual(type_id, index, field: int) -> int

@safe extern fun kc_ts_type_set(type_id, field, value: int)

@safe extern fun kc_ts_append(type_id, index, field_type, storage: int, visible: bool, c_name: int, c_override: bool)

@safe extern fun kc_ts_bound_field(type_id, name: int) -> int

@safe extern fun kc_ts_scope_put(scope, name, symbol: int)

@safe extern fun kc_ts_parameter_at(parameter: int) -> int

@safe extern fun kc_ts_package_files(owner: int) -> int

@safe extern fun kc_ts_file(owner, file, index: int) -> int

@safe extern fun kc_ts_proc(procedure, field, index: int) -> int

@safe extern fun kc_ts_proc_drop(procedure, type_id: int)

@safe extern fun kc_ts_map_get(table, key: int) -> int

@safe extern fun kc_ts_type_args(type_id, index: int) -> int

@safe extern fun kc_ts_private(type_id: int) -> int

@safe extern fun kc_ts_union(type_id, field, index: int) -> int

@safe extern fun kc_ts_union_push(type_id, variant: int)

fun ts_own_name(type_id: int) -> string {
    if type_id == builtins.text_view {
        return "string"
    }
    return tc_name(type_id)
}

fun ts_field_name(type_id, index: int) -> string = tr_text(kc_ts_actual(type_id, index, 3))

fun ts_compute_owning(type_id: int) {
    if tc_kind(type_id) != TcTypeKind.Struct {
        return
    }
    owning := kc_tc_type(type_id, 27) != 0 || kc_tc_type(type_id, 26) != 0
    for index in 0..kc_tc_type(type_id, 23) {
        owning = owning || kc_tc_type(kc_tc_field(type_id, index, 0), 12) != 0
    }
    kc_ts_type_set(type_id, 2, owning ? 1 : 0)
}

fun ts_finish_optional(type_id: int) {
    current := type_id
    for kc_tc_type(current, 12) != 0 {
        option := ti_existing_option(current)
        if option == 0 || kc_tc_type(option, 12) != 0 {
            return
        }
        kc_ts_type_set(option, 2, 1)
        current = option
    }
}

fun ts_file_type(type_id: int) -> int {
    if type_id == 0 {
        return 0
    }
    if kc_ts_private(type_id) != 0 {
        return type_id
    }
    index_type := kc_tc_type(type_id, 9)
    if index_type != 0 && kc_ts_private(index_type) != 0 {
        return index_type
    }
    for index in 0..kc_ts_type_args(type_id, -1) {
        hidden := ts_file_type(kc_ts_type_args(type_id, index))
        if hidden != 0 {
            return hidden
        }
    }
    kind := tc_kind(type_id)
    signature := kc_tc_type(type_id, 15)
    if kind == TcTypeKind.Procedure && signature != 0 {
        hidden := ts_file_type(kc_tc_proc(signature, 1))
        if hidden != 0 {
            return hidden
        }
        for index in 0..kc_tc_proc(signature, 6) {
            hidden = ts_file_type(kc_tc_parameter(signature, index, 0))
            if hidden != 0 {
                return hidden
            }
        }
    }
    if kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            hidden := ts_file_type(kc_tc_field(type_id, index, 0))
            if hidden != 0 {
                return hidden
            }
        }
    }
    hidden := ts_file_type(kc_tc_type(type_id, 1))
    return hidden != 0 ? hidden : ts_file_type(kc_tc_type(type_id, 2))
}

fun ts_exposed_type(type_id, origin: int, name: &string) {
    hidden := ts_file_type(type_id)
    if hidden != 0 {
        sp_error(origin, (kc_english() ? "{name} is visible to the package, but type {tc_name(hidden)} is file-private. Expose the type or mark the declaration file" : "{name} открыто пакету, но тип {tc_name(hidden)} объявлен file; откройте тип пакету или сделайте объявление file"))
    }
}

fun ts_has_attr(procedure: int, name: &string) -> bool {
    for index in 0..kc_ts_proc(procedure, 0, 0) {
        if tc_text(11, kc_ts_proc(procedure, 1, index)) == name {
            return true
        }
    }
    return false
}

fun ts_stored_struct(type_id: int) {
    current := type_id
    for tc_kind(current) == TcTypeKind.Option {
        current = kc_tc_type(current, 1)
    }
    if tc_kind(current) == TcTypeKind.Struct {
        kc_typecheck_resolve_struct(current)
    }
}

fun kc_typecheck_resolve_struct(type_id: int) {
    if kc_tc_type(type_id, 16) != 0 {
        return
    }
    if kc_tr_type(type_id, 1) != 0 {
        sp_error(kc_ts_position(type_id, 0, 0), (kc_english() ? "struct {tc_name(type_id)} contains itself. Use box, list or handle" : "структура {tc_name(type_id)} содержит саму себя (используйте box, list или handle)"))
        return
    }
    kc_ts_type_set(type_id, 0, 1)
    saved_owner := tc_context(12)
    saved_global := tc_context(20)
    saved_scope := tc_context(19)
    saved_file := tc_context(18)
    owner := kc_tc_type(type_id, 24)
    tc_set_context(12, owner)
    tc_set_context(20, kc_tc_package_scope(owner))
    tc_set_context(19, kc_tc_package_scope(owner))
    tc_set_context(18, kc_ts_struct(type_id, 0, 0))
    template := kc_ts_struct(type_id, 1, 0) != 0
    if template {
        kc_tc_scope(true)
        for index in 0..kc_tr_type(type_id, 2) {
            parameter := kc_tr_struct_parameter(type_id, index)
            name := kc_tr_constraint(parameter, 1)
            symbol := kc_typecheck_generic_symbol(name, kc_ts_parameter_at(parameter), kc_ts_struct(type_id, 8, index))
            kc_ts_scope_put(tc_context(19), name, symbol)
        }
    }
    count := kc_ts_struct(type_id, 2, 0)
    for index in 0..count {
        name := tr_text(kc_ts_field(type_id, index, 0))
        origin := kc_ts_position(type_id, 1, index)
        for previous in 0..kc_tc_type(type_id, 23) {
            if ts_field_name(type_id, previous) == name {
                sp_error(origin, (kc_english() ? "duplicate field {name}" : "поле {name} уже есть"))
            }
        }
        field_type := kc_typecheck_resolve_type(kc_ts_field(type_id, index, 1))
        if kc_ts_struct(type_id, 3, 0) == 0 && !template {
            ts_exposed_type(field_type, origin, &name)
        }
        ts_stored_struct(field_type)
        if tr_contains_view(0, field_type) {
            sp_error(origin, (kc_english() ? "field {name}: structs own their data. A borrow could expire first. Use {ts_own_name(field_type)} or store an iterator position (at: int) and pass the string as an argument" : "поле {name}: структура хранит своё, а это вид (он освободился бы раньше неё); своё — {ts_own_name(field_type)}, а итератору хватит номера (at: int), строку — параметром"))
        }
        if field_type == builtins.void_id {
            sp_error(origin, (kc_english() ? "a field cannot have type void" : "у поля не может быть типа void"))
        }
        stored_type := field_type
        storage := 0
        arena_name := kc_ts_field(type_id, index, 2)
        if arena_name != 0 {
            arena_text := tr_text(arena_name)
            arena_origin := kc_ts_position(type_id, 2, index)
            at := -1
            for previous in 0..kc_tc_type(type_id, 23) {
                if ts_field_name(type_id, previous) == arena_text {
                    at = previous
                }
            }
            if at < 0 {
                later := false
                for next in index + 1..count {
                    if tr_text(kc_ts_field(type_id, next, 0)) == arena_text {
                        later = true
                    }
                }
                if later {
                    sp_error(arena_origin, (kc_english() ? "declare arena {arena_text} before {name} so it outlives its contents" : "арена {arena_text} — объявите её выше {name}: она освобождается после того, что в ней"))
                }
                else {
                    sp_error(arena_origin, (kc_english() ? "{tc_name(type_id)} has no arena field {arena_text}. Declare mem: arena before {name}: list[T] in mem" : "в {tc_name(type_id)} нет поля {arena_text} (арены): mem: arena, потом {name}: list[T] in mem"))
                }
            } else if kc_tc_type(kc_tc_field(type_id, at, 0), 29) == 0 {
                sp_error(arena_origin, (kc_english() ? "{arena_text} has type {tc_name(kc_tc_field(type_id, at, 0))}. Expected mem: arena" : "{arena_text} — не арена, а {tc_name(kc_tc_field(type_id, at, 0))}: mem: arena"))
            }
            else if !tc_string(field_type) && tc_kind(field_type) != TcTypeKind.Map && (tc_kind(field_type) != TcTypeKind.List || kc_tc_type(field_type, 18) != 0) {
                sp_error(arena_origin, (kc_english() ? "an arena can store string, list[T] or map[K, V]. Field {name} in {arena_text} has type {tc_name(field_type)}" : "в арене — string, list[T] или map[K, V]: {name} in {arena_text} (а здесь {tc_name(field_type)})"))
            }
            else {
                storage = at + 1
                if tc_string(field_type) {
                    stored_type = builtins.text_view
                }
            }
        }
        bound := kc_tc_type(type_id, 30) != 0
        c_name := 0
        if bound {
            c_name = kc_ts_bound_field(type_id, tc_native_text("{tc_text(11, kc_ts_struct(type_id, 4, 0))}.{name}"))
            if c_name == 0 {
                c_name = kc_ts_field(type_id, index, 0)
            }
        }
        if kc_ts_field(type_id, index, 4) != 0 {
            kind := tc_kind(field_type)
            empty := kind == TcTypeKind.Int || kind == TcTypeKind.Float || kind == TcTypeKind.Bool || tc_string(field_type) || kind == TcTypeKind.List || kind == TcTypeKind.Map || kind == TcTypeKind.Set || kind == TcTypeKind.Option
            if !empty {
                suffix := template ? (kc_english() ? " in {tc_name(type_id)}" : " в {tc_name(type_id)}") : ""
                sp_error(kc_ts_position(type_id, 3, index), (kc_english() ? "field {name}{suffix}: omitempty supports numbers, bool, string, list, map, set and T?. Type {tc_name(field_type)} has no empty value" : "поле {name}{suffix}: omitempty — для чисел, bool, string, list, map, set и T? (у {tc_name(field_type)} нет «пусто»)"))
            }
        }
        kc_ts_append(type_id, index, stored_type, storage, kc_ts_field(type_id, index, 3) != 0 || bound, c_name, bound)
    }
    for index in 0..kc_tc_type(type_id, 23) {
        json := kc_ts_actual(type_id, index, 0)
        name := json != 0 ? tr_text(json) : ts_field_name(type_id, index)
        for previous in 0..index {
            previous_json := kc_ts_actual(type_id, previous, 0)
            previous_name := previous_json != 0 ? tr_text(previous_json) : ts_field_name(type_id, previous)
            if kc_ts_actual(type_id, index, 1) == 0 && kc_ts_actual(type_id, previous, 1) == 0 && name == previous_name {
                sp_error(kc_ts_actual(type_id, index, 2), (kc_english() ? "{tc_text(15, type_id, previous)} and {tc_text(15, type_id, index)} share the JSON name '{name}'" : "в json у {tc_text(15, type_id, previous)} и {tc_text(15, type_id, index)} одно имя «{name}»"))
            }
        }
    }
    drop_name := kc_ts_struct(type_id, 5, 0)
    if drop_name != 0 {
        qualifier := tc_text(11, kc_ts_struct(type_id, 6, 0))
        imports := tc_file_imports(owner, kc_ts_struct(type_id, 7, 0))
        binding := imports != 0 ? kc_ts_map_get(imports, tc_native_text(&qualifier)) : 0
        drop := binding != 0 && kc_tc_binding_package(binding) ? kc_tc_name(0, drop_name, kc_tc_package_scope(binding), 0) : 0
        origin := kc_ts_position(type_id, 4, 0)
        if drop == 0 || TcSymbolKind(kc_tc_symbol(drop, 0)) != TcSymbolKind.Procedure {
            sp_error(origin, (kc_english() ? "@resource {tc_name(type_id)}: no function {qualifier}.{tc_text(11, drop_name)}" : "@resource {tc_name(type_id)}: нет функции {qualifier}.{tc_text(11, drop_name)}"))
        }
        else {
            procedure := kc_tc_item(2, drop, 0)
            if kc_tc_proc(procedure, 6) != 1 {
                sp_error(origin, (kc_english() ? "@resource {tc_name(type_id)}: the release function {qualifier}.{tc_text(11, drop_name)} needs one pointer parameter, got {kc_tc_proc(procedure, 6)}" : "@resource {tc_name(type_id)}: {qualifier}.{tc_text(11, drop_name)} отпускает — у неё один параметр, указатель (а здесь {kc_tc_proc(procedure, 6)})"))
            }
            else {
                kc_ts_type_set(type_id, 3, procedure)
            }
        }
    }
    if !template && owner != 0 && kc_tc_type(type_id, 27) == 0 {
        declaration_name := tc_text(11, kc_ts_struct(type_id, 4, 0))
        for source_index in 0..kc_ts_package_files(owner) {
            for index in 0..kc_ts_file(owner, source_index, -1) {
                procedure := kc_ts_file(owner, source_index, index)
                if procedure == 0 || !ts_has_attr(procedure, "drop") || kc_tc_proc(procedure, 6) < 1 {
                    continue
                }
                syntax := kc_ts_proc(procedure, 2, 0)
                if syntax == 0 || tr_qual(syntax).len != 0 || kc_tr_node(syntax, 3, 0) != 0 || tr_name(syntax) != declaration_name {
                    continue
                }
                existing := kc_tc_type(type_id, 26)
                if existing != 0 {
                    tc_error_at(2, procedure, (kc_english() ? "{tc_name(type_id)} already has @drop {tc_text(6, existing)} on line {kc_ts_proc(existing, 4, 0)}" : "у {tc_name(type_id)} уже есть @drop — {tc_text(6, existing)} (строка {kc_ts_proc(existing, 4, 0)})"))
                    continue
                }
                if kc_tc_proc(procedure, 6) != 1 || kc_tc_parameter(procedure, 0, 1) == 0 {
                    tc_error_at(2, procedure, (kc_english() ? "@drop {tc_text(6, procedure)} requires one parameter, *{tc_name(type_id)} to modify and release or {tc_name(type_id)} to take ownership" : "@drop {tc_text(6, procedure)}: один параметр — *{tc_name(type_id)} (поменять и отпустить) или {tc_name(type_id)} (забрать)"))
                }
                if kc_ts_proc(procedure, 3, 0) != 0 {
                    tc_error_at(2, procedure, (kc_english() ? "@drop {tc_text(6, procedure)} must return nothing. The compiler calls it implicitly" : "@drop {tc_text(6, procedure)} ничего не возвращает: его зовёт компилятор — результат некому взять"))
                }
                if kc_tc_proc(procedure, 0) != 0 {
                    tc_error_at(2, procedure, (kc_english() ? "@drop {tc_text(6, procedure)} cannot be generic" : "@drop {tc_text(6, procedure)} — не обобщённая"))
                }
                kc_ts_type_set(type_id, 4, procedure)
                kc_ts_proc_drop(procedure, type_id)
            }
        }
    }
    kc_ts_type_set(type_id, 0, 0)
    kc_ts_type_set(type_id, 1, 1)
    ts_compute_owning(type_id)
    ts_finish_optional(type_id)
    tc_set_context(12, saved_owner)
    tc_set_context(20, saved_global)
    tc_set_context(19, saved_scope)
    tc_set_context(18, saved_file)
}

fun kc_typecheck_resolve_union(type_id: int) {
    if kc_tc_type(type_id, 16) != 0 {
        return
    }
    name := tc_text(11, kc_ts_union(type_id, 0, 0))
    origin := kc_ts_union(type_id, 4, 0)
    if kc_tr_type(type_id, 1) != 0 {
        sp_error(origin, (kc_english() ? "union {name} contains itself. Use list or box" : "union {name} содержит сам себя (используйте list или box)"))
        return
    }
    kc_ts_type_set(type_id, 0, 1)
    saved_owner := tc_context(12)
    saved_global := tc_context(20)
    saved_scope := tc_context(19)
    saved_file := tc_context(18)
    owner := kc_tc_type(type_id, 24)
    tc_set_context(12, owner)
    tc_set_context(20, kc_tc_package_scope(owner))
    tc_set_context(19, kc_tc_package_scope(owner))
    tc_set_context(18, -1)
    if kc_ts_union(type_id, 1, 0) == 0 {
        sp_error(origin, (kc_english() ? "union {name} has no variants" : "в union {name} нет типов"))
    }
    for index in 0..kc_ts_union(type_id, 1, 0) {
        node := kc_ts_union(type_id, 2, index)
        variant := kc_typecheck_resolve_type(node)
        ts_stored_struct(variant)
        at := tr_position(node)
        if variant == builtins.void_id {
            sp_error(at, (kc_english() ? "a union cannot contain void" : "в union не бывает void"))
        }
        if kc_ts_union(type_id, 3, 0) == 0 {
            ts_exposed_type(variant, at, &name)
        }
        if tr_contains_view(0, variant) {
            sp_error(at, (kc_english() ? "a union cannot store a borrowed string. Use string" : "union не хранит вид на чужую строку: string"))
        }
        if tc_union_case(type_id, variant) >= 0 {
            sp_error(at, (kc_english() ? "{tc_name(variant)} is already present in {name}" : "{tc_name(variant)} в {name} уже есть"))
        }
        kc_ts_union_push(type_id, variant)
        kc_ts_type_set(type_id, 2, kc_tc_type(type_id, 12) != 0 || kc_tc_type(variant, 12) != 0 ? 1 : 0)
    }
    kc_ts_type_set(type_id, 0, 0)
    kc_ts_type_set(type_id, 1, 1)
    ts_finish_optional(type_id)
    tc_set_context(12, saved_owner)
    tc_set_context(20, saved_global)
    tc_set_context(19, saved_scope)
    tc_set_context(18, saved_file)
}

fun ts_c_compatible(type_id: int) -> bool {
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Struct && kc_tc_type(type_id, 30) != 0 {
        return true
    }
    signature := kc_tc_type(type_id, 15)
    if kind == TcTypeKind.Procedure && signature != 0 {
        for index in 0..kc_tc_proc(signature, 6) {
            parameter := kc_tc_parameter(signature, index, 0)
            if parameter == 0 || !ts_c_compatible(parameter) {
                return false
            }
        }
        result := kc_tc_proc(signature, 1)
        return result == 0 || ts_c_compatible(result)
    }
    return kind == TcTypeKind.Int || kind == TcTypeKind.Float || kind == TcTypeKind.Bool || kind == TcTypeKind.Enum || kind == TcTypeKind.Pointer || kind == TcTypeKind.Void
}

fun kc_typecheck_signature(procedure: int) {
    if kc_tc_proc(procedure, 1) != 0 {
        return
    }
    tc_set_context(18, kc_ts_proc(procedure, 6, 0))
    name := tc_text(6, procedure)
    owner := kc_tc_proc(procedure, 4)
    foreign := kc_tc_proc(procedure, 5) != 0
    exported := kc_ts_proc(procedure, 5, 0) != 0
    binding := kc_tc_binding_package(owner)
    kc_sp_proc_cname(procedure, ci_procedure(procedure, owner, &name, foreign || exported, binding))
    parameters := kc_tc_proc(procedure, 6)
    for index in 0..parameters {
        type_id := kc_typecheck_resolve_type(kc_ts_proc(procedure, 2, index))
        mode := kc_tc_parameter(procedure, index, 1)
        if type_id == builtins.string_id && mode == 0 {
            type_id = builtins.text_view
        }
        if type_id == builtins.void_id {
            sp_error(ast_parameter_at(procedure, index), (kc_english() ? "a parameter cannot have type void" : "у параметра не может быть типа void"))
        }
        if kc_tc_parameter(procedure, index, 2) != 0 {
            origin := ast_parameter_at(procedure, index)
            if index != parameters - 1 {
                sp_error(origin, (kc_english() ? "..T must be the last parameter" : "..T — только последний параметр"))
            }
            if mode != 0 {
                sp_error(origin, (kc_english() ? "..T is already read-only. Omit &" : "..T только читают: без &"))
            }
            if kc_ts_proc(procedure, 8, index) != 0 {
                sp_error(origin, (kc_english() ? "..T has no default. Without arguments it is empty" : "у ..T нет значения по умолчанию: без аргументов он пустой"))
            }
            type_id = ti_type(TcTypeKind.List, type_id, 0, TiShape.Slice)
        }
        kc_tc_parameter_set(procedure, index, 0, type_id)
    }
    results: list[int]
    for index in 0..kc_ts_proc(procedure, 3, 0) {
        results.push(kc_ts_proc(procedure, 9, index))
    }
    result := tr_results_type(&results)
    kc_tc_proc_set(procedure, 1, result)
    shader := false
    for index in 0..kc_ts_proc(procedure, 0, 0) {
        attr := tr_text(kc_ts_proc(procedure, 1, index))
        if sh_stage_name(&attr) {
            if shader || foreign || (parameters != 1 && !sh_with_uniform(procedure)) || kc_tc_parameter(procedure, 0, 0) != result ||
            ParameterMode(kc_tc_parameter(procedure, 0, 1)) != ParameterMode.Own ||
            (attr == "compute" ? result != builtins.f32_id : !sh_vec4(result)) {
                tc_error_at(2, procedure, (kc_english() ? "specify a single stage: @compute for f32 -> f32, @vertex or @fragment for vec4 -> vec4" : "нужна одна стадия, @compute для f32 -> f32, @vertex или @fragment для vec4 -> vec4"))
            }
            shader = true
        }
    }
    for index in 0..parameters {
        if kc_tc_parameter(procedure, index, 3) == 0 {
            continue
        }
        origin := ast_expression(ExprKind.Ident, ast_parameter_at(procedure, index))
        if !shader || foreign || exported || index != 1 || parameters != 2 || kc_tc_proc(procedure, 0) != 0 {
            tc_error(origin, (kc_english() ? "uniform is only valid on the second parameter of @vertex, @fragment or @compute" : "uniform допустим только вторым параметром @vertex, @fragment или @compute"))
        } else if kc_ts_proc(procedure, 8, index) != 0 || kc_tc_parameter(procedure, index, 2) != 0 {
            tc_error(origin, (kc_english() ? "uniform cannot be variadic or have a default value" : "у uniform нет значения по умолчанию или переменного числа аргументов"))
        } else {
            _ = sh_uniform_layout(kc_tc_parameter(procedure, index, 0), origin)
            if ts_has_attr(procedure, "compute") && ce_layout(kc_tc_parameter(procedure, index, 0)).size > 16384 {
                tc_error(origin, (kc_english() ? "@compute: uniform exceeds 16 KiB" : "@compute: размер uniform превышает 16 КиБ"))
            }
        }
    }
    if kc_contract_get(procedure, false, -1) > 0 {
        contract_check(procedure)
    }
    if kc_ts_proc(procedure, 7, 0) == 0 && kc_tc_proc(procedure, 7) == 0 && kc_call_proc(procedure, 0, 0) == 0 && !binding {
        for index in 0..parameters {
            ts_exposed_type(kc_tc_parameter(procedure, index, 0), ast_parameter_at(procedure, index), &name)
        }
        hidden := ts_file_type(result)
        if hidden != 0 {
            tc_error_at(2, procedure, (kc_english() ? "{name} is visible to the package, but type {tc_name(hidden)} is file-private. Expose the type or mark the declaration file" : "{name} открыто пакету, но тип {tc_name(hidden)} объявлен file; откройте тип пакету или сделайте объявление file"))
        }
    }
    if (foreign || exported) && kc_call_package(owner, 0, 0) == 0 {
        what := foreign ? (kc_english() ? "a C function" : "C-функции") : (kc_english() ? "an exported function" : "export-процедуры")
        for index in 0..parameters {
            type_id := kc_tc_parameter(procedure, index, 0)
            if !ts_c_compatible(type_id) {
                sp_error(ast_parameter_at(procedure, index), (kc_english() ? "{what} takes numbers, bool, enums or ptr[T], got {tc_name(type_id)}. Use temp.cstr(s) for a C string" : "у {what} параметр — число, bool, enum или ptr[T], а здесь {tc_name(type_id)} (строку в C: temp.cstr(s))"))
            }
            else if kc_tc_parameter(procedure, index, 1) == 1 {
                sp_error(ast_parameter_at(procedure, index), (kc_english() ? "{what} takes arguments by value. Use ptr[T] and addr(x) for C to modify a value" : "у {what} параметры — значения; изменить через C: ptr[T] и addr(x)"))
            }
        }
        if !ts_c_compatible(result) {
            tc_error_at(2, procedure, (kc_english() ? "{what} must return a number, bool, enum, ptr[T] or nothing, got {tc_name(result)}" : "{what} возвращает число, bool, enum, ptr[T] или ничего, а здесь {tc_name(result)}"))
        }
    }
    if foreign && kc_ts_proc(procedure, 10, 0) != 0 {
        tc_error_at(2, procedure, (kc_english() ? "extern fun has no body because C provides the implementation" : "у extern fun нет тела: она сделана в C"))
    }
}

fun kc_typecheck_has_attr(procedure, name: int) -> bool = ts_has_attr(procedure, tr_text(name))
