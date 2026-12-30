@safe extern fun kc_sp_count(kind, owner: int) -> int

@safe extern fun kc_sp_item(kind, owner, index: int) -> int

@safe extern fun kc_sp_package(node, field: int) -> int

@safe extern fun kc_sp_file(node: int) -> int

@safe extern fun kc_sp_decl(node, field: int) -> int

@safe extern fun kc_sp_imports(pkg, file: int) -> int

@safe extern fun kc_sp_key(imports, index: int) -> int

@safe extern fun kc_sp_package_scope(node, scope: int)

@safe extern fun kc_sp_new_scope() -> int

@safe extern fun kc_sp_new_symbol(kind, name, position, type_id: int, track: bool) -> int

@safe extern fun kc_sp_symbol_set(node, field, value: int)

@safe extern fun kc_sp_scope_get(scope, name: int) -> int

@safe extern fun kc_sp_scope_put(scope, name, symbol: int)

@safe extern fun kc_sp_append(kind, owner, node: int)

@safe extern fun kc_sp_position(kind, node: int) -> int

@safe extern fun kc_sp_make_position(line, column, file: int) -> int

@safe extern fun kc_sp_error(position, text: int, suppress_followups: bool)

@safe extern fun kc_sp_proc(node, field: int) -> int

@safe extern fun kc_sp_proc_cname(node, text: int)

@safe extern fun kc_sp_overlap(first, second: int) -> bool

@safe extern fun kc_sp_context(field, value: int, write: bool) -> int

@safe extern fun kc_sp_import(pkg, qualifier, file: int) -> int

@safe extern fun kc_sp_error_note(procedure: int)

fun sp_error(position: int, message: &string, suppress_followups: bool = false) {
    kc_sp_error(position, tc_native_text(message), suppress_followups)
}

fun sp_enter(pkg: int) {
    tc_set_context(12, pkg)
    tc_set_context(18, -1)
    tc_set_context(20, kc_sp_package(pkg, 4))
    tc_set_context(19, kc_sp_package(pkg, 4))
}

fun sp_entry_result(type_id: int) -> bool {
    return type_id == builtins.void_id || (type_id != 0 && tc_kind(type_id) == TcTypeKind.Result &&
        kc_tc_type(type_id, 1) == builtins.void_id && kc_tc_type(type_id, 2) == builtins.string_id)
}

fun sp_file_start(file: int) -> int = kc_sp_make_position(1, 1, kc_sp_file(file))

export fun kc_check_program() {
    mv_begin()
    borrow_reset(ast_symbol(TcSymbolKind.Global, tc_native_text("temp"), kc_sp_make_position(0, 0, 0)))
    _ = kc_sp_context(0, 0, true)
    packages := kc_sp_count(0, 0)
    for index in 0..packages {
        kc_sp_append(0, 0, kc_sp_item(0, 0, index))
    }
    target := tc_text(13, 0)
    for index in 0..packages {
        pkg := kc_sp_item(0, 0, index)
        if kc_sp_package(pkg, 0) == 0 || tc_text(10, pkg) != "net" {
            continue
        }
        tc_set_context(9, 1)
        if target == "web" || target == "windows" {
            sp_error(sp_file_start(kc_sp_item(1, pkg, 0)), (kc_english() ? "std:net is unavailable on {target}. Sockets are supported on Linux, macOS and Android" : "std:net под {target} пока нет (сокеты: Linux, macOS, Android)"))
        }
    }
    if target == "web" {
        for index in 0..packages {
            pkg := kc_sp_item(0, 0, index)
            if kc_sp_package(pkg, 0) != 0 && (tc_text(10, pkg) == "http" || tc_text(10, pkg) == "ws") {
                _ = kc_sp_context(1, 1, true)
            }
        }
    }
    for package_index in 0..packages {
        pkg := kc_sp_item(0, 0, package_index)
        sr_visibility(pkg)
        kc_sp_package_scope(pkg, kc_sp_new_scope())
        sp_enter(pkg)
        for file_index in 0..kc_sp_count(1, pkg) {
            file := kc_sp_item(1, pkg, file_index)
            imports := kc_sp_imports(pkg, kc_sp_file(file))
            for index in 0..kc_sp_count(5, imports) {
                name := kc_sp_key(imports, index)
                position := sp_file_start(file)
                for decl_index in 0..kc_sp_count(3, file) {
                    declaration := kc_sp_item(3, file, decl_index)
                    if DeclKind(kc_sp_decl(declaration, 0)) == DeclKind.Import && tc_text(11, kc_sp_decl(declaration, 1)) == tc_text(11, name) {
                        position = kc_sp_position(0, declaration)
                    }
                }
                symbol := ast_symbol(TcSymbolKind.Package, name, position)
                kc_sp_symbol_set(symbol, 0, kc_sp_item(5, imports, index))
                kc_sp_symbol_set(symbol, 1, pkg)
                kc_sp_symbol_set(symbol, 2, 1)
                _ = gd_insert(symbol, name)
            }
            for decl_index in 0..kc_sp_count(3, file) {
                declaration := kc_sp_item(3, file, decl_index)
                if DeclKind(kc_sp_decl(declaration, 0)) == DeclKind.Import && kc_sp_decl(declaration, 3) != 0 {
                    alias := kc_sp_decl(declaration, 1)
                    name := tc_text(11, alias).len > 0 ? alias : kc_sp_decl(declaration, 2)
                    symbol := ast_symbol(TcSymbolKind.Module, name, kc_sp_position(0, declaration))
                    kc_sp_symbol_set(symbol, 3, kc_sp_decl(declaration, 2))
                    kc_sp_symbol_set(symbol, 1, pkg)
                    kc_sp_symbol_set(symbol, 2, 1)
                    _ = gd_insert(symbol, name)
                }
            }
        }
        task_name := tc_native_text("task")
        if kc_sp_scope_get(tc_context(20), task_name) == 0 {
            symbol := ast_symbol(TcSymbolKind.Module, task_name, kc_sp_make_position(0, 0, 0))
            kc_sp_symbol_set(symbol, 3, task_name)
            kc_sp_scope_put(tc_context(20), task_name, symbol)
        }
        for file_index in 0..kc_sp_count(1, pkg) {
            file := kc_sp_item(1, pkg, file_index)
            for decl_index in 0..kc_sp_count(3, file) {
                gd_declare(kc_sp_item(3, file, decl_index), pkg)
            }
        }
    }
    for index in 0..packages {
        pkg := kc_sp_item(0, 0, index)
        symbol_index := 0
        for symbol_index < kc_sp_count(2, pkg) {
            kc_typecheck_resolve_alias(kc_sp_item(2, pkg, symbol_index))
            symbol_index += 1
        }
    }
    index := 0
    for index < kc_sp_count(9, 0) {
        kc_typecheck_resolve_struct(kc_sp_item(7, 0, index))
        index += 1
    }
    index = 0
    for index < kc_sp_count(10, 0) {
        kc_typecheck_resolve_union(kc_sp_item(8, 0, index))
        index += 1
    }
    for package_index in 0..packages {
        pkg := kc_sp_item(0, 0, package_index)
        for file_index in 0..kc_sp_count(1, pkg) {
            file := kc_sp_item(1, pkg, file_index)
            for decl_index in 0..kc_sp_count(3, file) {
                declaration := kc_sp_item(3, file, decl_index)
                if DeclKind(kc_sp_decl(declaration, 0)) == DeclKind.Function {
                    kc_lower_procedure_returns(kc_sp_decl(declaration, 5))
                }
            }
        }
    }
    kc_infer_view_results()
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        sp_enter(kc_tc_proc(procedure, 4))
        kc_typecheck_signature(procedure)
        index += 1
    }
    for package_index in 0..packages {
        pkg := kc_sp_item(0, 0, package_index)
        symbol_index := 0
        for symbol_index < kc_sp_count(2, pkg) {
            symbol := kc_sp_item(2, pkg, symbol_index)
            symbol_index += 1
            if TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure {
                continue
            }
            name := tc_text(4, symbol)
            if kc_sp_count(6, symbol) <= 1 || kc_sp_package(pkg, 3) != 0 {
                continue
            }
            procedure_index := 0
            for procedure_index < kc_sp_count(6, symbol) {
                procedure := kc_sp_item(6, symbol, procedure_index)
                if kc_tc_proc(procedure, 0) > 0 {
                    for previous_index in 0..procedure_index {
                        previous := kc_sp_item(6, symbol, previous_index)
                        if kc_tc_proc(previous, 0) != 0 && kc_sp_overlap(procedure, previous) {
                            tc_error_at(2, procedure, (kc_english() ? "{name}: overlapping generic overloads (line {kc_sp_proc(previous, 5)}). The first argument must uniquely identify the function" : "{name}: обобщённые перегрузки пересекаются (строка {kc_sp_proc(previous, 5)}); первый аргумент должен однозначно выбирать процедуру"))
                        }
                    }
                    procedure_index += 1
                    continue
                }
                if kc_tc_proc(procedure, 6) == 0 {
                    other := false
                    for previous_index in 0..procedure_index {
                        previous := kc_sp_item(6, symbol, previous_index)
                        if kc_tc_proc(previous, 6) == 0 && kc_tc_proc(previous, 0) == 0 {
                            other = true
                        }
                    }
                    if other {
                        tc_error_at(2, procedure, (kc_english() ? "overloads of {name} must have distinct first parameter types. Only one may take no arguments" : "процедур {name} несколько: у каждой должен быть первый параметр своего типа (без параметров — только одна)"))
                    }
                    procedure_index += 1
                    continue
                }
                first_type := kc_tc_parameter(procedure, 0, 0)
                for previous_index in 0..procedure_index {
                    previous := kc_sp_item(6, symbol, previous_index)
                    if kc_tc_proc(previous, 0) == 0 && kc_tc_proc(previous, 6) > 0 && kc_tc_parameter(previous, 0, 0) == first_type {
                        tc_error_at(2, procedure, (kc_english() ? "{name} is already defined for {tc_name(first_type)} on line {kc_sp_proc(previous, 5)}" : "{name} для {tc_name(first_type)} уже есть (строка {kc_sp_proc(previous, 5)})"))
                    }
                }
                base := tr_text(ci_procedure_default(procedure, kc_tc_symbol(symbol, 37)))
                part := ti_part(first_type)
                kc_sp_proc_cname(procedure, ci_unique("{base}__{part}"))
                procedure_index += 1
            }
        }
    }
    for package_index in 0..packages {
        pkg := kc_sp_item(0, 0, package_index)
        sp_enter(pkg)
        for file_index in 0..kc_sp_count(1, pkg) {
            file := kc_sp_item(1, pkg, file_index)
            slot := cw_slots.get(file) or -1
            if slot < 0 {
                continue
            }
            for mark in &cw_files[slot].permissions {
                qualifier, name := tr_text(mark.qualifier), tr_text(mark.name)
                binding := kc_sp_import(pkg, mark.qualifier, kc_sp_file(file))
                position := mark.position
                if binding == 0 && tc_builtin_module(&qualifier) {
                    sp_error(position, (kc_english() ? "@safe {qualifier}.{name} applies only to imported C functions (import sdl \"x.h\"). {qualifier} is already safe" : "@safe {qualifier}.{name} — только для функций C (из заголовка: import sdl \"x.h\"); {qualifier} и так безопасен"))
                    continue
                }
                if binding == 0 {
                    sp_error(position, (kc_english() ? "package {qualifier} not found. Import a C header with import {qualifier} \"x.h\"" : "нет пакета {qualifier}: заголовок C — import {qualifier} \"x.h\""))
                    continue
                }
                if kc_sp_package(binding, 1) == 0 {
                    sp_error(position, (kc_english() ? "@safe {qualifier}.{name} requires a C header (import {qualifier} \"x.h\"). For your own declarations put @safe before extern fun" : "@safe {qualifier}.{name} — для функций из заголовка C (import {qualifier} \"x.h\"); у своих — @safe перед extern fun"))
                    continue
                }
                symbol := kc_sp_scope_get(kc_sp_package(binding, 4), mark.name)
                if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure {
                    saved := tc_context(19)
                    tc_set_context(19, kc_sp_package(binding, 4))
                    likely := tc_near_name(&name, false)
                    tc_set_context(19, saved)
                    if likely.len > 0 {
                        sp_error(position, (kc_english() ? "{qualifier} has no function {name}. Did you mean {likely}?" : "в {qualifier} нет функции {name} — может, {likely}?"))
                    }
                    else {
                        sp_error(position, (kc_english() ? "{qualifier} has no function {name}" : "в {qualifier} нет функции {name}"))
                    }
                    continue
                }
                for procedure_index in 0..kc_sp_count(6, symbol) {
                    cw_trusted[cw_trust_key(pkg, kc_sp_item(6, symbol, procedure_index))] = true
                }
            }
        }
    }
    cw_reset()
    index = 0
    for index < kc_sp_count(12, 0) {
        value := kc_sp_item(10, 0, index)
        sp_enter(kc_sp_decl(value, 6))
        gv_check(value)
        index += 1
    }
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        sp_enter(kc_tc_proc(procedure, 4))
        if kc_tc_proc(procedure, 18) != 0 {
            tc_set_context(19, kc_tc_proc(procedure, 18))
            if kc_sp_proc(procedure, 4) != 0 {
                kc_sp_error_note(procedure)
            }
        }
        kc_check_procedure_body(procedure)
        kc_sp_error_note(0)
        index += 1
    }
    index = 0
    for index < kc_sp_count(13, 0) {
        sr_registry(kc_tc_registry(index, 0), kc_tc_registry(index, 1))
        index += 1
    }
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        if kc_sp_proc(procedure, 1) != 0 && !ce_prepare_procedure(procedure) && kc_sp_proc(procedure, 2) != 0 {
            sp_error(kc_sp_position(3, procedure), "const fun {tc_text(6, procedure)}: {tc_text(11, kc_sp_proc(procedure, 2))}")
        }
        index += 1
    }
    kc_check_call_effects()
    gv_check_effects()
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        index += 1
        if tc_text(6, procedure) != "on_panic" || kc_sp_package(kc_tc_proc(procedure, 4), 2) == 0 {
            continue
        }
        valid := kc_tc_proc(procedure, 6) == 1 && ParameterMode(kc_tc_parameter(procedure, 0, 1)) == ParameterMode.Read &&
        kc_tc_parameter(procedure, 0, 0) != 0 && tc_string(kc_tc_parameter(procedure, 0, 0)) &&
        kc_tc_proc(procedure, 1) == builtins.void_id && kc_tc_proc(procedure, 0) == 0
        if !valid {
            tc_error_at(2, procedure, (kc_english() ? "on_panic runs when the program panics. Use fun on_panic(message: &string) with no return value" : "on_panic — то, что программа делает при панике (сохранить, записать отчёт), её зовут так: on_panic fun(message: &string), без результата"))
        }
    }
    index = 0
    for index < kc_sp_count(14, 0) {
        tc_worker_globals(kc_sp_item(12, 0, index), false)
        index += 1
    }
    index = 0
    for index < kc_sp_count(15, 0) {
        use := kc_sp_item(13, 0, index)
        tc_worker_globals(use, true)
        index += 1
    }
    sp_soa_uses()
    kc_typecheck_transfer_uses()
    kc_typecheck_slice_passes()
    main_package := kc_sp_item(0, 0, packages - 1)
    sp_enter(main_package)
    for file_index in 0..kc_sp_count(1, main_package) {
        file := kc_sp_item(1, main_package, file_index)
        for decl_index in 0..kc_sp_count(3, file) {
            declaration := kc_sp_item(3, file, decl_index)
            if DeclKind(kc_sp_decl(declaration, 0)) != DeclKind.Function {
                continue
            }
            procedure := kc_sp_decl(declaration, 5)
            if !ts_has_attr(procedure, "test") {
                continue
            }
            if kc_tc_proc(procedure, 0) > 0 || kc_tc_proc(procedure, 6) > 0 || !sp_entry_result(kc_tc_proc(procedure, 1)) || kc_tc_proc(procedure, 5) != 0 {
                tc_error_at(2, procedure, (kc_english() ? "@test requires a parameterless function returning void or void or string, as in @test fun {tc_text(6, procedure)}() {{ ... }}" : "@test — процедура без параметров с результатом void или void or string: @test fun {tc_text(6, procedure)}() {{ ... }}"))
                continue
            }
            kc_sp_append(1, 0, procedure)
        }
    }
    main_name := tc_native_text("main")
    main_symbol := kc_sp_scope_get(tc_context(20), main_name)
    entry := main_symbol != 0 && TcSymbolKind(kc_tc_symbol(main_symbol, 0)) == TcSymbolKind.Procedure ? kc_sp_item(6, main_symbol, 0) : 0
    index = 0
    for index < kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        index += 1
        if kc_tc_proc(procedure, 4) != main_package || tc_text(6, procedure) != "main" || kc_sp_proc(procedure, 0) == 0 {
            continue
        }
        if entry != 0 {
            tc_error_at(2, procedure, (kc_english() ? "multiple main functions. The previous one is on line {kc_sp_proc(entry, 5)}" : "в программе несколько main: предыдущая на строке {kc_sp_proc(entry, 5)}"))
        }
        entry = procedure
    }
    if main_symbol == 0 && entry != 0 {
        main_symbol = ast_symbol(TcSymbolKind.Procedure, main_name, kc_sp_position(2, entry))
        kc_sp_append(2, main_symbol, entry)
    }
    if (kc_sp_context(2, 0, false) != 0 || kc_sp_context(3, 0, false) != 0) &&
    (main_symbol == 0 || TcSymbolKind(kc_tc_symbol(main_symbol, 0)) != TcSymbolKind.Procedure) {
    } else if main_symbol == 0 || TcSymbolKind(kc_tc_symbol(main_symbol, 0)) != TcSymbolKind.Procedure {
        sp_error(sp_file_start(kc_sp_item(1, main_package, 0)), (kc_english() ? "missing main function" : "нет процедуры main"))
    } else {
        entry = kc_sp_item(6, main_symbol, 0)
        _ = kc_sp_context(4, entry, true)
        if kc_sp_count(6, main_symbol) > 1 {
            tc_error_at(2, kc_sp_item(6, main_symbol, 1), (kc_english() ? "a program may have only one main function" : "в программе может быть только одна процедура main"))
        }
        count := kc_tc_proc(entry, 6)
        valid_args := count == 0
        if count > 0 {
            type_id := kc_tc_parameter(entry, 0, 0)
            valid_args = count == 1 && ParameterMode(kc_tc_parameter(entry, 0, 1)) == ParameterMode.Own &&
            kc_sp_proc(entry, 3) == 0 && kc_tc_parameter(entry, 0, 2) == 0 && type_id != 0 &&
            tc_kind(type_id) == TcTypeKind.List && kc_tc_type(type_id, 17) == 0 && kc_tc_type(type_id, 18) == 0 &&
            kc_tc_type(type_id, 1) == builtins.string_id
        }
        if !valid_args || !sp_entry_result(kc_tc_proc(entry, 1)) || kc_tc_proc(entry, 0) != 0 || kc_tc_proc(entry, 5) != 0 {
            tc_error_at(2, entry, (kc_english() ? "use fun main() or fun main(args: list[string]) returning void or void or string" : "точка входа — fun main() или fun main(args: list[string]) с результатом void или void or string"))
        }
    }
}

