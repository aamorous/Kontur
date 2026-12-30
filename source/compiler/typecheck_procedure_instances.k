@safe extern fun kc_gi_instances(procedure: int) -> int

@safe extern fun kc_gi_new_scope(parent: int) -> int

@safe extern fun kc_gi_proc_write(procedure, field, value: int)

@safe extern fun kc_gi_c_name(procedure: int) -> int

@safe extern fun kc_gi_global_names() -> int

@safe extern fun kc_gi_note_save() -> int

@safe extern fun kc_gi_note_write(note: int)

@safe extern fun kc_gi_note_restore(saved: int)

@safe extern fun kc_gi_parse_body(procedure, text: int, schema_binding: bool)

fun tc_instance_starts(text, prefix: &string) -> bool {
    if text.len < prefix.len {
        return false
    }
    for index in 0..prefix.len {
        if text[index] != prefix[index] {
            return false
        }
    }
    return true
}

fun tc_generic_db_package(owner: int) -> bool = owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == "db"

fun tc_generic_db_type(type_id: int, name: &string) -> bool {
    return type_id != 0 && tc_generic_db_package(kc_tc_type(type_id, 24)) && kc_gu_type(type_id, 0, 0) != 0 && kc_tc_type(type_id, 25) != 0 && tc_text(16, type_id) == name && kc_gu_type(type_id, 1, -1) != 0
}

fun tc_db_blob(type_id: int) -> bool {
    return tc_kind(type_id) == TcTypeKind.Struct && tc_generic_db_package(kc_tc_type(type_id, 24)) && kc_tc_type(type_id, 25) != 0 && tc_text(16, type_id) == "Blob"
}

fun tc_db_row_schema(row, from, origin: int) -> bool {
    if row == 0 || tc_kind(row) != TcTypeKind.Struct || kc_tc_type(row, 26) != 0 || kc_tc_type(row, 27) != 0 || kc_tc_type(row, 20) != 0 || kc_tc_type(row, 30) != 0 || kc_tc_type(row, 23) == 0 || kc_tc_type(row, 23) > 1024 {
        tc_error(origin, (kc_english() ? "std:db requires a row struct with id: int and at most 1024 fields" : "std:db: нужна структура строки с полем id: int (до 1024 полей)"))
        return false
    }
    id := false
    owner := kc_tc_type(row, 24)
    for index in 0..kc_tc_type(row, 23) {
        name := tc_text(15, row, index)
        if kc_tc_field(row, index, 2) != 0 || (from != 0 && owner != 0 && owner != from && kc_tc_field(row, index, 1) == 0) {
            tc_error(origin, (kc_english() ? "std:db: field {tc_name(row)}.{name} is inaccessible or bound to an arena" : "std:db: недоступное или связанное с ареной поле {tc_name(row)}.{name}"))
            return false
        }
        type_id := kc_tc_field(row, index, 0)
        if type_id != builtins.int_id && type_id != builtins.bool_id && type_id != builtins.string_id && type_id != builtins.f64_id && !tc_db_blob(type_id) {
            tc_error(origin, (kc_english() ? "std:db: {tc_name(row)}.{name} must be int, string, bool, f64 or db.Blob" : "std:db: {tc_name(row)}.{name} — нужен int, string, bool, f64 или db.Blob"))
            return false
        }
        if name == "id" && type_id == builtins.int_id {
            id = true
        }
    }
    if !id {
        tc_error(origin, (kc_english() ? "std:db: {tc_name(row)} requires a primary key id: int" : "std:db: у {tc_name(row)} нужен первичный ключ id: int"))
    }
    return id
}

fun tc_db_schema(schema, from, origin: int) -> bool {
    if schema == 0 || tc_kind(schema) != TcTypeKind.Struct || kc_tc_type(schema, 23) == 0 || kc_tc_type(schema, 23) > 4096 || kc_tc_type(schema, 26) != 0 || kc_tc_type(schema, 27) != 0 || kc_tc_type(schema, 20) != 0 || kc_tc_type(schema, 30) != 0 {
        tc_error(origin, (kc_english() ? "std:db requires a struct with db.Table[T] fields" : "std:db: нужна структура с полями db.Table[T]"))
        return false
    }
    owner := kc_tc_type(schema, 24)
    for index in 0..kc_tc_type(schema, 23) {
        type_id := kc_tc_field(schema, index, 0)
        if kc_tc_field(schema, index, 2) != 0 || !tc_generic_db_type(type_id, "Table") || (from != 0 && owner != 0 && owner != from && kc_tc_field(schema, index, 1) == 0) {
            tc_error(origin, (kc_english() ? "std:db: {tc_name(schema)}.{tc_text(15, schema, index)} must be an accessible db.Table[T]" : "std:db: {tc_name(schema)}.{tc_text(15, schema, index)} должно быть доступной таблицей db.Table[T]"))
            return false
        }
        if !tc_db_row_schema(kc_gu_type(type_id, 1, 0), from, origin) {
            return false
        }
    }
    return true
}

fun tc_db_bind_body(procedure, bindings, origin: int) {
    if !tc_generic_db_package(kc_tc_proc(procedure, 4)) {
        return
    }
    schema := kc_gu_bindings(bindings, 1, tc_native_text("S"), 0)
    name := tc_text(6, procedure)
    body: string
    if name == "row_id" {
        if !tc_db_row_schema(kc_gu_bindings(bindings, 1, tc_native_text("T"), 0), 0, origin) {
            return
        }
        body.push("{{ return row.id }}")
    } else if schema != 0 && (name == "attach" || name == "source") {
        if !tc_db_schema(schema, 0, origin) {
            return
        }
        count := kc_tc_type(schema, 23)
        body.push("{{\n")
        if name == "source" {
            for index in 0..count {
                body.push("check_access(game.{tc_text(15, schema, index)})?\n")
            }
            body.push("link := game.{tc_text(15, schema, 0)}.link.clone()\nlock session := *link {{\n")
            body.push("if !session.active || session.store.tables.len != {count} {{ return fail \"db: inactive or incomplete schema\" }}\n")
            for index in 0..count {
                field_name := tc_text(15, schema, index)
                body.push("check_table(game.{field_name}, session, \"{field_name}\")?\n")
            }
            body.push("}}\nreturn ok link\n}}\n")
        } else {
            for index in 0..count {
                field_name := tc_text(15, schema, index)
                row := kc_gu_type(kc_tc_field(schema, index, 0), 1, 0)
                body.push("bind_table(*game.{field_name}, link, \"{field_name}\", \"")
                for column in 0..kc_tc_type(row, 23) {
                    if column != 0 {
                        body.push(",")
                    }
                    field_type := kc_tc_field(row, column, 0)
                    body.push("{tc_text(15, row, column)}:")
                    body.push(tc_db_blob(field_type) ? "blob" : tc_name(field_type))
                }
                body.push("\", setup)?\n")
            }
            body.push("return ok\n}}\n")
        }
    } else {
        return
    }
    kc_gi_parse_body(procedure, tc_native_text(&body), true)
}

export fun kc_typecheck_instantiate_proc(procedure, bindings, origin: int) -> int {
    kc_typecheck_transport_schema(procedure, bindings, origin)
    owner := kc_tc_proc(procedure, 4)
    if tc_generic_db_package(owner) && kc_tc_proc(procedure, 3) != 0 && !tc_generic_db_package(tc_context(12)) {
        schema := kc_gu_bindings(bindings, 1, tc_native_text("S"), 0)
        row := kc_gu_bindings(bindings, 1, tc_native_text("T"), 0)
        if schema != 0 {
            _ = tc_db_schema(schema, tc_context(12), origin)
        }
        if row != 0 {
            _ = tc_db_row_schema(row, tc_context(12), origin)
        }
    }
    parameters := tc_generic_parameters(kc_gu_proc_parameters(procedure))
    key: string
    for index in 0..parameters.len {
        if index != 0 {
            key.push("__")
        }
        argument := kc_gu_bindings(bindings, 1, kc_tr_constraint(parameters[index], 1), 0)
        key.push(ti_part(argument))
    }
    native_key := tc_native_text(&key)
    instances := kc_gi_instances(procedure)
    instance := kc_gu_bindings(instances, 1, native_key, 0)
    if instance != 0 {
        return instance
    }
    instance = syntax_procedure(procedure)
    kc_gi_proc_write(instance, 0, procedure)
    kc_gi_proc_write(instance, 1, 0)
    kc_gi_proc_write(instance, 2, origin)
    scope := kc_gi_new_scope(kc_tc_package_scope(owner))
    for parameter in &parameters {
        name := kc_tr_constraint(parameter, 1)
        type_id := kc_gu_bindings(bindings, 1, name, 0)
        kc_gi_proc_write(instance, 3, type_id)
        symbol := kc_typecheck_generic_symbol(name, kc_ts_parameter_at(parameter), type_id)
        kc_gu_scope_put(scope, name, symbol)
    }
    kc_tc_proc_set(instance, 18, scope)
    tc_db_bind_body(instance, bindings, origin)
    _ = kc_gu_bindings(instances, 2, native_key, instance)
    saved := tc_generic_enter(owner)
    note := kc_gi_note_save()
    tc_set_context(19, scope)
    kc_gi_note_write(kc_typecheck_instance_note(instance))
    kc_tc_proc_append(instance)
    if kc_declares_view_result(instance) {
        kc_infer_view_results()
    }
    kc_typecheck_signature(instance)
    tc_generic_restore(saved)
    kc_gi_note_restore(note)
    base_name := tr_text(kc_gi_c_name(instance))
    kc_sp_proc_cname(instance, ci_unique("{base_name}__{key}"))
    list_owner := tc_context(25)
    name := tc_text(6, procedure)
    if list_owner != 0 && owner == list_owner && tc_instance_starts(&name, "retain") {
        kc_call_proc_name(instance, tc_native_text(tc_instance_starts(&name, "retain_each") ? "retain(...).each" : "retain"))
    }
    return instance
}
