@safe extern fun kc_cp_copy(output, source: int)

@safe extern fun kc_cp_restore_lines(output: int)

@safe extern fun kc_cp_mark_program(output: int)

fun cp_init_value(value, symbol, t: int) {
    s := kc_gv_read(value, 4)
    scope := s != 0 ? cg_temps(s) : 0
    expr := cg_symbol_kind(symbol) == TcSymbolKind.Constant ? ce_initializer(symbol) : kc_tc_symbol(symbol, 20)
    x: string
    if expr != 0 {
        x = cg_value(expr, t)
    } else {
        x = cg_default(t)
    }
    cg_flush()
    cg_line("{cg_name(symbol)} = {x};")
    if s != 0 {
        cg_end_scope(scope)
    }
}

// Expose the host globals to a replacement module. The host keeps sole
// ownership of initialization and teardown, including after failed reloads.
fun cp_global_lifetime(output: int) {
    hot := cp_flag(CpFlag.Hot)
    cp_put(output, "\nstatic void k_globals_drop(void) {{\n")
    count := cp_count(CpTable.Values)
    for i in 0..count {
        value := cp_item(CpTable.Values, count - i - 1)
        symbol := kc_gv_read(value, 1)
        type_id := kc_tc_symbol(symbol, 1)
        if kc_tc_type(type_id, 12) != 0 && kc_sp_package(kc_sp_decl(value, 6), 1) == 0 {
            cp_put(output, "\t{cp_name(CpName.Drop, type_id)}(&{cp_name(CpName.Symbol, symbol)});\n")
        }
    }
    storage := hot ? "" : "static "
    cp_put(output, "}}\n{storage}void k_globals_start(void) {{\n\tstatic bool started;\n\tif (started) return;\n\tstarted = true;\n")
    if hot {
        cp_put(output, "\tkh_auto_register(&k_hot_exports);\n\tatexit(kh_auto_shutdown);\n")
    }
    if !cp_flag(CpFlag.Shared) {
        cp_put(output, "\tatexit(k_globals_drop);\n")
    }
    cg_begin(output, 0, false, false)
    scope := cg_scope(false)
    // Materialize constant aggregates in dependency order before any
    // mutable initializer (including calls that read those constants).
    for i in 0..cp_count(CpTable.Globals) {
        value := cp_item(CpTable.Globals, i)
        symbol := kc_gv_read(value, 1)
        if cg_symbol_kind(symbol) == TcSymbolKind.Constant && kc_sp_package(kc_sp_decl(value, 6), 1) == 0 {
            t := kc_tc_symbol(symbol, 1)
            if cp_needs_runtime(symbol, value, t) {
                cp_init_value(value, symbol, t)
            }
        }
    }
    for i in 0..count {
        value := cp_item(CpTable.Values, i)
        if kc_sp_package(kc_sp_decl(value, 6), 1) != 0 {
            continue
        }
        symbol := kc_gv_read(value, 1)
        type_id := kc_tc_symbol(symbol, 1)
        if cg_symbol_kind(symbol) == TcSymbolKind.Constant {
            continue
        }
        if (kc_tc_type(type_id, 12) != 0 && kc_tc_symbol(symbol, 20) != 0) || cp_needs_runtime(symbol, value, type_id) {
            cp_init_value(value, symbol, type_id)
        }
    }
    cg_end_scope(scope)
    cg_end()
    cp_put(output, "}}\n")
}

fun cp_shutdown(output: int) {
    // A process exit hook could point into an unloaded shared object.
    // Instead the loader calls shutdown once before releasing the image.
    cp_put(output, "\nK_EXPORT void kontur_module_shutdown(void) {{\n")
    if cp_flag(CpFlag.Spawns) {
        cp_put(output, "\tk_task_wait_all();\n")
    }
    cp_put(output, "\tk_globals_drop();\n\tk_temp_release();\n\tk_small_release();\n}}\n")
    cp_put(output, "\nK_EXPORT void kontur_module_frame_end(void) {{ k_temp_reset(); }}\n")
}

fun cp_panic_handler(output: int) -> bool {
    found := false
    for index in 0..cp_count(CpTable.Procedures) {
        procedure := cp_item(CpTable.Procedures, index)
        if tc_text(6, procedure) != "on_panic" || kc_sp_package(kc_tc_proc(procedure, 4), 2) == 0 || kc_tc_proc(procedure, 0) != 0 {
            continue
        }
        name := cp_name(CpName.Procedure, procedure)
        cp_put(output, "\nstatic void k_on_panic_call(const char *text) {{ {name}(k_str_from_c((const u8 *)text)); }}\n")
        found = true
    }
    return found
}

fun cp_check_error(output, type_id: int, indent: &string) {
    cp_put(output, "{indent}if (!e.ok) {{\n{indent}\tk_str message = k_String_view(e.data.error);\n")
    cp_put(output, "{indent}\tfflush(stdout);\n{indent}\tfprintf(stderr, \"ошибка: %.*s\\n\", (int)message.len, (const char *)message.ptr);\n")
    cp_put(output, "{indent}\t{cp_name(CpName.Drop, type_id)}(&e);\n{indent}\treturn 1;\n{indent}}}\n")
}

fun cp_tests(output: int) {
    cp_put(output, "\nstatic int k_run_tests(int argc, char **argv) {{\n")
    cp_put(output, "\tif (argc > 1 && strcmp(argv[1], \"--k-list\") == 0) {{\n")
    count := cp_count(CpTable.Tests)
    for index in 0..count {
        procedure := cp_item(CpTable.Tests, index)
        escaped := cp_name(CpName.Escaped, tc_native_text(tc_text(6, procedure)))
        cp_put(output, "\t\tputs(\"{escaped}\");\n")
    }
    cp_put(output, "\t\treturn 0;\n\t}}\n\tif (argc < 3 || strcmp(argv[1], \"--k-test\") != 0) return -1;\n")
    for index in 0..count {
        procedure := cp_item(CpTable.Tests, index)
        escaped := cp_name(CpName.Escaped, tc_native_text(tc_text(6, procedure)))
        cp_put(output, "\tif (strcmp(argv[2], \"{escaped}\") == 0) {{\n")
        type_id := kc_tc_proc(procedure, 1)
        result := tc_kind(type_id) == TcTypeKind.Result
        prefix := result ? "{cp_type(type_id)} e = " : type_id == builtins.error_id ? "k_Error e = " : ""
        cp_put(output, "\t\t{prefix}{cp_name(CpName.Procedure, procedure)}();\n")
        if cp_flag(CpFlag.Spawns) {
            cp_put(output, "\t\tk_task_wait_all();\n")
        }
        cp_put(output, "\t\tk_temp_reset();\n")
        if result {
            cp_check_error(output, type_id, "\t\t")
        } else if type_id == builtins.error_id {
            cp_put(output, "\t\tif (e.set) {{\n\t\t\tfflush(stdout);\n\t\t\tfprintf(stderr, \"ошибка: %.*s\\n\", (int)e.msg.len, (const char *)e.msg.ptr);\n")
            cp_put(output, "\t\t\tk_Error_drop(&e);\n\t\t\treturn 1;\n\t\t}}\n")
        }
        cp_put(output, "\t\treturn 0;\n\t}}\n")
    }
    cp_put(output, "\tfprintf(stderr, \"нет теста %s\\n\", argv[2]);\n\treturn 2;\n}}\n")
}

fun cp_main(output: int) {
    entry := kc_sp_context(4, 0, false)
    tests := cp_flag(CpFlag.Tests)
    handler := cp_panic_handler(output)
    if tests {
        cp_tests(output)
    }
    cp_put(output, "\nint main(int argc, char **argv) {{\n")
    when build.os != "web" {
        if measure_destination.len != 0 {
            cp_put(output, "\tk_measure_start(\"{cp_escape(&measure_destination)}\");\n")
        }
    }
    if !tests || entry != 0 {
        cp_put(output, "\t(void)argc;\n\t(void)argv;\n")
    }
    cp_put(output, "#ifdef K_STD_OS\n\tk_os_args_init(argc, argv);\n#endif\n\tk_crash_init();\n\tk_globals_start();\n")
    if tests && entry == 0 {
        cp_put(output, "\tint r = k_run_tests(argc, argv);\n\treturn r < 0 ? 0 : r;\n}}\n")
        return
    }
    if handler {
        cp_put(output, "\tk_on_panic_fn = k_on_panic_call;\n")
    }
    if tests {
        cp_put(output, "\t{{\n\t\tint r = k_run_tests(argc, argv);\n\t\tif (r >= 0) return r;\n\t}}\n")
    }
    with_args := entry != 0 && kc_tc_proc(entry, 6) != 0
    if with_args {
        storage := cp_type(kc_tc_parameter(entry, 0, 0))
        cp_put(output, "\t{storage} args = {{0}};\n\t{storage}_reserve(&args, argc, \"main\");\n")
        cp_put(output, "\tfor (int i = 0; i < argc; i++)\n\t\t{storage}_push(&args, k_String_from(k_str_from_c((const u8 *)argv[i])));\n")
    }
    result_type := kc_tc_proc(entry, 1)
    result := result_type != 0 && tc_kind(result_type) == TcTypeKind.Result
    prefix := result ? "{cp_type(result_type)} e = " : ""
    argument := with_args ? "args" : ""
    cp_put(output, "\t{prefix}k_main({argument});\n")
    if cp_flag(CpFlag.Spawns) {
        cp_put(output, "\tk_task_wait_all();\n")
    }
    cp_put(output, "\tk_temp_release();\n")
    if result {
        cp_check_error(output, result_type, "\t")
    }
    cp_put(output, "\treturn 0;\n}}\n")
}

export fun kc_cp_unit(output, from, program, steps, codecs: int) {
    cg_folds.clear()
    cp_preamble(output, from)
    cp_types(output)
    cp_values(output)
    // Binary walkers add private standard library callees before reachability.
    cg_plan_reuse()
    cp_binary(codecs)
    cp_reachability()
    cp_prototypes(output)
    cp_callbacks(output)
    cp_frames(output, steps)
    cp_type_helpers(output, false)
    cp_json(output)
    kc_cp_copy(output, codecs)
    cp_printers(output)
    kc_cp_copy(output, steps)
    cp_bodies(output, program)
    if cp_flag(CpFlag.Hot) {
        cp_put(output, "\n#line 1 \"KONTUR_HOT_TAIL\"\n")
        cp_hot_table(output)
        if cp_flag(CpFlag.Module) {
            return
        }
    }
    kc_cp_restore_lines(output)
    cp_global_lifetime(output)
    if cp_flag(CpFlag.Shared) {
        cp_shutdown(output)
        return
    }
    if cp_flag(CpFlag.Readable) {
        kc_cp_mark_program(output)
        cp_put(output, "\n/* Kontur program */\n")
        kc_cp_copy(output, program)
    }
    cp_main(output)
}

