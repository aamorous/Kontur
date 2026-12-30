@safe extern fun kc_gs_types(vector, index: int) -> int

@safe extern fun kc_gs_cached(type_id, key: int) -> int

@safe extern fun kc_gs_init(instance, type_id, arguments: int)

@safe extern fun kc_gs_store(type_id, key, instance: int)

@safe extern fun kc_gs_requirement(parameter, index: int) -> int

fun tc_type_has(parameter, type_id, of, origin: int) -> bool {
    if kc_tr_constraint(parameter, 0) != 0 {
        return type_id != 0 && kc_tr_generic_const(type_id)
    }
    for index in 0..kc_gs_requirement(parameter, -1) {
        native_name := kc_gs_requirement(parameter, index)
        name := tr_text(native_name)
        found := false
        if tc_kind(type_id) == TcTypeKind.Struct {
            kc_typecheck_resolve_struct(type_id)
            for field in 0..kc_tc_type(type_id, 23) {
                if found {
                    break
                }
                found = tc_text(15, type_id, field) == name
            }
        }
        kind := tc_kind(type_id)
        if !found && name == "len" {
            found = tc_string(type_id) || kind == TcTypeKind.List || kind == TcTypeKind.Array || kind == TcTypeKind.Map || kind == TcTypeKind.Pool
        }
        selected: TcProcedurePick
        symbol := found ? 0 : tc_lookup_name(native_name, tc_context(18), false)
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Procedure {
            candidates := tc_symbol_candidates(symbol)
            selected = tc_pick_candidates(&candidates, type_id)
        }
        owner := kc_tc_type(type_id, 24)
        if !found && selected.concrete == 0 && selected.generic == 0 && owner != 0 && kc_tc_package_scope(owner) != 0 {
            candidate := kc_tc_name(0, native_name, kc_tc_package_scope(owner), 0)
            if candidate != 0 && TcSymbolKind(kc_tc_symbol(candidate, 0)) == TcSymbolKind.Procedure {
                candidates := tc_symbol_candidates(candidate)
                selected = tc_pick_candidates(&candidates, type_id)
                procedure := selected.concrete != 0 ? selected.concrete : selected.generic
                if procedure != 0 && owner != tc_context(12) && kc_tc_proc(procedure, 3) == 0 {
                    selected = TcProcedurePick{}
                }
            }
        }
        if !found && selected.concrete == 0 && selected.generic == 0 {
            parameter_name := tr_text(kc_tr_constraint(parameter, 1))
            type_name := tc_name(type_id)
            tc_error(origin, (kc_english() ? "{tr_text(of)}: {parameter_name} = {type_name}, but {type_name} has no field {name} or function {name}(x: {type_name}). Required: [{parameter_name}: has {name}]" : "{tr_text(of)}: {parameter_name} = {type_name}, а у {type_name} нет {name} — ни поля, ни процедуры {name}(x: {type_name}) (нужно: [{parameter_name}: has {name}])"))
            return false
        }
    }
    return true
}

export fun kc_typecheck_instantiate_struct(type_id, arguments, origin: int) -> int {
    count := kc_gs_types(arguments, -1)
    parameters := kc_tr_type(type_id, 2)
    name := tc_name(type_id)
    if count != parameters {
        tc_error(origin, (kc_english() ? "{name} expects {parameters} type arguments in brackets" : "{name}: типов в [ ] нужно {parameters}"))
        return builtins.int_id
    }
    native_name := tc_native_text(&name)
    for index in 0..count {
        _ = tc_type_has(kc_tr_struct_parameter(type_id, index), kc_gs_types(arguments, index), native_name, origin)
    }
    key: string
    names: string
    for index in 0..count {
        argument := kc_gs_types(arguments, index)
        if index != 0 {
            key.push("__")
            names.push(", ")
        }
        key.push(ti_part(argument))
        names.push(tc_name(argument))
    }
    native_key := tc_native_text(&key)
    instance := kc_gs_cached(type_id, native_key)
    if instance != 0 {
        return instance
    }
    code := ci_unique("{cp_type(type_id)}__{key}")
    instance = ti_create(TcTypeKind.Struct, "{name}[{names}]", tr_text(code), false)
    kc_gs_init(instance, type_id, arguments)
    kc_gs_store(type_id, native_key, instance)
    kc_typecheck_resolve_struct(instance)
    return instance
}
