// Each registry belongs to the application that requested it. Keep declarations
// bound directly to their file, including private hooks in imported packages.
@safe extern fun kc_sr_visibility(file: int, entry: bool)

@safe extern fun kc_sr_local(procedure: int)

@safe extern fun kc_sr_new(position, owner, name: int, local: bool) -> int

@safe extern fun kc_sr_body(procedure, body: int)

@safe extern fun kc_sr_parameter(procedure, parameter, name: int)

@safe extern fun kc_sr_registry(owner, factory: int)

@safe extern fun kc_sr_schema(text: int)

@safe extern fun kc_sr_soa(index, field: int) -> int

fun sr_import(file: int, path: &string) -> bool {
    for i in 0..kc_sp_count(3, file) {
        d := kc_sp_item(3, file, i)
        if DeclKind(kc_sp_decl(d, 0)) == DeclKind.Import && tr_text(kc_sp_decl(d, 2)) == path {
            return true
        }
    }
    return false
}

fun sr_name(file: int) -> string = tr_text(kc_call_source(kc_sp_file(file), 4))

fun kc_script_entry(file: int) -> bool {
    name := sr_name(file)
    return ep_script_file(&name) || (name == "main.k" && sr_import(file, "engine:config"))
}

fun sr_hook(procedure: int) -> int {
    if kc_tc_proc(procedure, 3) != 0 || kc_tc_proc(procedure, 5) != 0 || kc_ts_proc(procedure, 5, 0) != 0 {
        return -1
    }
    switch tc_text(6, procedure) {
    case "init":
        return 0
    case "update":
        return 1
    case "draw":
        return 2
    case "gui":
        return 3
    case "final":
        return 4
    case "lifecycle":
        return 5
    }
    return -1
}

fun sr_visibility(owner: int) {
    for i in 0..kc_sp_count(1, owner) {
        file := kc_sp_item(1, owner, i)
        automatic := kc_script_entry(file)
        kc_sr_visibility(file, sr_name(file) == "main.k" && (automatic || sr_import(file, "engine:system")))
        if !automatic {
            continue
        }
        for j in 0..kc_sp_count(3, file) {
            d := kc_sp_item(3, file, j)
            if DeclKind(kc_sp_decl(d, 0)) != DeclKind.Function {
                continue
            }
            procedure := kc_sp_decl(d, 5)
            if sr_hook(procedure) >= 0 {
                kc_sr_local(procedure)
            }
        }
    }
}

fun sr_expression(kind: ExprKind, position: int) -> int = kc_cv_new_expression(int(kind), 0, position)

fun sr_bound(procedure: int) -> int {
    e := sr_expression(ExprKind.Procedure, kc_sp_position(2, procedure))
    kc_tc_expr_set(e, 7, procedure)
    return e
}

fun sr_name_ref(position, name: int) -> int {
    e := sr_expression(ExprKind.Ident, position)
    kc_la_ident_name(e, name)
    return e
}

fun sr_return(block, position, value: int) {
    ret := kc_sc_new_statement(int(StmtKind.Return), position)
    kc_sc_append_expression(ret, 0, value)
    kc_sc_append_statement(block, ret)
}

fun sr_factory(expression, result: int) -> int {
    position := kc_cv_expression_position(expression)
    owner := tc_context(12)
    procedure := kc_sr_new(position, owner, tc_native_text("#script_registry"), false)
    kc_sp_proc_cname(procedure, ci_procedure_default(procedure, kc_call_proc(procedure, 3, 0)))
    kc_tc_proc_set(procedure, 1, result)
    block := kc_sc_new_statement(int(StmtKind.Block), position)
    sr_return(block, position, sr_expression(ExprKind.Literal, position))
    kc_sr_body(procedure, block)
    kc_tc_proc_append(procedure)
    kc_sr_registry(owner, procedure)
    return procedure
}

fun sr_fits(hook, signature: int) -> bool {
    count := kc_tc_proc(hook, 6)
    if kc_tc_proc(hook, 0) != 0 || count > kc_tc_proc(signature, 6) {
        return false
    }
    actual := kc_tc_proc(hook, 1)
    expected := kc_tc_proc(signature, 1)
    if actual != expected && !(actual == builtins.void_id && sp_entry_result(expected)) {
        return false
    }
    for i in 0..count {
        if kc_tc_parameter(hook, i, 2) != 0 || kc_tc_parameter(hook, i, 0) != kc_tc_parameter(signature, i, 0) ||
        tc_signature_mode(kc_gu_parameter(hook, i)) != tc_signature_mode(kc_gu_parameter(signature, i)) {
            return false
        }
    }
    return true
}

// A hook can accept a prefix of the engine arguments or omit a fallible
// return. Adapt only in these cases. Exact matches keep their identity.
fun sr_adapter(hook, wanted: int) -> int {
    if kc_ep_proc_type(hook) == wanted {
        return hook
    }
    position := kc_sp_position(2, hook)
    name := tc_native_text("#script_adapter_{kc_sp_count(11, 0)}")
    procedure := kc_sr_new(position, kc_tc_proc(hook, 4), name, true)
    kc_sp_proc_cname(procedure, ci_procedure_default(procedure, kc_call_proc(procedure, 3, 0)))
    signature := kc_tc_type(wanted, 15)
    result := kc_tc_proc(signature, 1)
    kc_tc_proc_set(procedure, 1, result)
    block := kc_sc_new_statement(int(StmtKind.Block), position)
    call := sr_expression(ExprKind.Call, position)
    kc_tc_expr_set(call, 3, sr_bound(hook))
    for i in 0..kc_tc_proc(signature, 6) {
        arg_name := tc_native_text("script_arg_{i}")
        kc_sr_parameter(procedure, kc_gu_parameter(signature, i), arg_name)
        if i >= kc_tc_proc(hook, 6) {
            continue
        }
        arg := sr_name_ref(position, arg_name)
        if ParameterMode(kc_tc_parameter(hook, i, 1)) == ParameterMode.Mutate {
            borrow := sr_expression(ExprKind.Unary, position)
            kc_tc_expr_set(borrow, 1, int(LexKind.Amp))
            kc_tc_expr_set(borrow, 3, arg)
            arg = borrow
        }
        kc_ga_push_named(call, arg, tc_native_text(""))
    }
    if kc_tc_proc(hook, 1) != builtins.void_id {
        sr_return(block, position, call)
    } else {
        invoke := kc_sc_new_statement(int(StmtKind.Expression), position)
        kc_sc_statement_set(invoke, 1, call)
        kc_sc_append_statement(block, invoke)
        if result != builtins.void_id {
            success := sr_expression(ExprKind.Call, position)
            kc_tc_expr_set(success, 3, sr_name_ref(position, tc_native_text("ok")))
            sr_return(block, position, success)
        }
    }
    kc_sr_body(procedure, block)
    kc_tc_proc_append(procedure)
    return procedure
}

fun sr_signature(script: int, name: &string) -> int {
    for i in 0..kc_tc_type(script, 23) {
        if tc_text(15, script, i) != name {
            continue
        }
        t := kc_tc_field(script, i, 0)
        if tc_kind(t) == TcTypeKind.Option {
            t = kc_tc_type(t, 1)
        }
        return tc_kind(t) == TcTypeKind.Procedure ? t : 0
    }
    return 0
}

fun sr_script(registry, script, file: int, main_seen: *bool) {
    filename := sr_name(file)
    hooks: int[6]
    duplicate: bool[6]
    for i in 0..kc_sp_count(3, file) {
        d := kc_sp_item(3, file, i)
        if DeclKind(kc_sp_decl(d, 0)) != DeclKind.Function {
            continue
        }
        hook := kc_sp_decl(d, 5)
        slot := sr_hook(hook)
        if slot < 0 {
            continue
        }
        if hooks[slot] != 0 {
            line := kc_ts_proc(hooks[slot], 4, 0)
            tc_error_at(2, hook, (kc_english() ? "system.scripts: {filename} has multiple {tc_text(6, hook)} callbacks (previous one on line {line})" : "system.scripts: в {filename} несколько callbacks {tc_text(6, hook)} (предыдущий на строке {line})"))
            duplicate[slot] = true
        } else {
            hooks[slot] = hook
        }
    }
    item := sr_expression(ExprKind.Literal, sp_file_start(file))
    schema: list[int]
    for slot in 0..hooks.len {
        hook := hooks[slot]
        if hook == 0 || duplicate[slot] {
            continue
        }
        name := tc_text(6, hook)
        wanted := sr_signature(script, &name)
        if wanted == 0 {
            continue
        }
        signature := kc_tc_type(wanted, 15)
        if !sr_fits(hook, signature) {
            suffix := kc_tc_proc(signature, 1) != builtins.void_id ? (kc_english() ? " returning void" : " с результатом void") : ""
            actual := kc_tc_proc(hook, 0) > 0 ? (kc_english() ? "generic function" : "обобщённая процедура") : tc_name(kc_ep_proc_type(hook))
            tc_error_at(2, hook, (kc_english() ? "system.scripts: {name} in {filename} expects {tc_name(wanted)} or a prefix of its parameters{suffix}, got {actual}" : "system.scripts: {name} в {filename} — нужна {tc_name(wanted)} или её префикс параметров{suffix}; здесь {actual}"))
            continue
        }
        kc_ga_push_named(item, sr_bound(sr_adapter(hook, wanted)), tc_native_text(&name))
        schema.push(tc_native_text("hook:{name}:{tc_name(kc_tc_proc(hook, 1))}"))
        for j in 0..kc_tc_proc(hook, 6) {
            schema.push(tc_native_text("param:{kc_tc_parameter(hook, j, 1)}:{tc_name(kc_tc_parameter(hook, j, 0))}"))
        }
        schema.push(tc_native_text("end-hook"))
    }
    if schema.len == 0 {
        return
    }
    id := filename == "main.k" ? "main" : filename[..filename.len - "_script.k".len].clone()
    if id == "main" {
        if main_seen {
            tc_error(item, "system.scripts: main.k and main_script.k both define main callbacks")
        }
        main_seen = true
    }
    if id.len == 0 {
        id = "_script"
    }
    path := tr_text(kc_call_source(kc_sp_file(file), 3))
    kc_sr_schema(tc_native_text("file:{path}"))
    kc_sr_schema(tc_native_text("name:{id}"))
    for mark in &schema {
        kc_sr_schema(mark)
    }
    kc_sr_schema(tc_native_text("end-file"))
    value := ast_like(ExprKind.String, item)
    kc_tc_expr_text(value, tc_native_text(&id))
    kc_ga_push_named(item, value, tc_native_text("name"))
    kc_ga_push_named(registry, item, tc_native_text(""))
}

fun sr_registry(owner, factory: int) {
    kc_sr_schema(tc_native_text("kontur-auto-scripts-v3"))
    kc_sr_schema(tc_native_text("registry:{tr_text(kc_sp_package(owner, 6))}"))
    script := kc_tc_type(kc_tc_proc(factory, 1), 1)
    position := kc_sp_position(2, factory)
    registry := sr_expression(ExprKind.Literal, position)
    first := kc_sp_count(11, 0)
    main_seen := false
    // The loader has already sorted the active files by name.
    for i in 0..kc_sp_count(1, owner) {
        file := kc_sp_item(1, owner, i)
        if kc_script_entry(file) {
            sr_script(registry, script, file, *main_seen)
        }
    }
    block := kc_sc_new_statement(int(StmtKind.Block), position)
    sr_return(block, position, registry)
    kc_sr_body(factory, block)
    // Check the generated body and every adapter with the ordinary ownership rules.
    sp_enter(owner)
    kc_check_procedure_body(factory)
    index := first
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        sp_enter(kc_tc_proc(procedure, 4))
        kc_check_procedure_body(procedure)
        index += 1
    }
}
