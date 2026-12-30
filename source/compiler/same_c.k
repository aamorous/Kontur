when build.os != "web" {
    struct SelfVariant {
        name, driver, flags: string
        files: bool
    }

    struct SelfTool {
        name: string
        binary: int
    }

    fun self_variants() -> list[SelfVariant] {
        return {
            {
                name: "gcc_O2", driver: "gcc", flags: "-O2"
            },
            {
                name: "gcc_O0", driver: "gcc", flags: "-O0"
            },
            {
                name: "clang_O2", driver: "clang", flags: "-O2"
            },
            {
                name: "clang_san", driver: "clang", flags: "-O1 -fsanitize=address,undefined"
            },
            {
                name: "tcc", driver: "tcc"
            },
            {
                name: "clang19_embed", driver: "clang-19", flags: "-O2"
            },
            {
                name: "gcc15_embed", driver: "gcc-15", flags: "-O2"
            },
            {
                name: "gcc_files", driver: "gcc", flags: "-O2", files: true
            },
            {
                name: "gcc_read", driver: "gcc", flags: "-O2 -DK_READ_SELF"
            }
        }
    }

    // Build each compiler directly from the translated unit. A plain C
    // bootstrap would delegate all variants to a single cached executable.
    fun self_build_variants(source, work: int) -> list[SelfTool] {
        unit := package_child(work, "compiler.c")
        header := package_child(work, "files.h")
        if kc_sh_fs(9, unit, kc_self_source(source, true)) == 0 || kc_sh_fs(9, header, kc_self_files(source)) == 0 {
            cli_fatal((kc_english() ? "kontur self same-c: cannot write sources" : "kontur self same-c: не записать исходники"))
        }
        names: list[string]
        tools: list[SelfTool]
        for config in self_variants() {
            if !info_on_path(&config.driver) {
                continue
            }
            exe := kc_sp_host_windows() ? "{config.name}.exe" : config.name.clone()
            output := package_child(work, &exe)
            cmd := kc_cli_args()
            cli_word(cmd, &config.driver)
            cli_words(cmd, &config.flags)
            if config.driver != "tcc" {
                cli_words(cmd, "-std=c99 -fwrapv -fno-strict-aliasing")
            }
            if !kc_sp_host_windows() {
                cli_word(cmd, "-pthread")
            }
            if config.files {
                cli_word(cmd, "-DK_FILES=\"{tr_text(header)}\"")
            }
            cli_words(cmd, "-DKONTUR_SELF_HOSTED -DKONTUR_LANGUAGE_ONLY -o")
            kc_cli_push(cmd, output)
            kc_cli_push(cmd, source)
            kc_cli_push(cmd, unit)
            cli_word(cmd, "-lm")
            built := cli_capture(cmd)
            if built.code == 0 && kc_path_kind(output) == 1 {
                tools.push({name: config.name.clone(), binary: output})
                names.push(config.name.clone())
            } else {
                cli_write((kc_english() ? "kontur self same-c: cannot build {config.name}\n{built.errors}" : "kontur self same-c: не собран {config.name}\n{built.errors}"), true)
            }
        }
        built_names := cg_join(&names, " ")
        cli_write((kc_english() ? "compilers: {built_names}\n" : "компиляторы: {built_names}\n"))
        kc_cli_flush()
        return tools
    }

    // Compare the exit status and both output streams separately, including
    // diagnostics from deliberately invalid programs. Bound temporary memory
    // to a single program even when the full suite is selected.
    fun self_same_program(tools: &list[SelfTool], path: &string) -> int {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        environment := kc_sp_host_windows() ? 0 : tc_native_text("ASAN_OPTIONS=detect_leaks=0 ")
        first := developer_export(tools[0].binary, path, environment)
        for round in 1..2 * tools.len {
            tool := &tools[round % tools.len]
            got := developer_export(tool.binary, path, environment)
            if got.code != first.code || got.output != first.output || got.errors != first.errors {
                cli_write((kc_english() ? "mismatch: {path} ({tool.name})\n" : "не то же: {path} ({tool.name})\n"))
                return -1
            }
        }
        if first.code == 0 && first.output.len != 0 {
            return 1
        }
        return 0
    }

    fun self_same_c(root: int) -> bool {
        programs := developer_programs(root, true)
        if programs.len == 0 {
            cli_write((kc_english() ? "kontur self same-c: no tests or examples found\n" : "kontur self same-c: нет тестов и примеров\n"), true)
            return false
        }
        work := developer_work()
        defer kc_cli_remove_tree(work)
        tools := self_build_variants(package_child(root, "kontur.c"), work)
        if tools.len < 2 {
            cli_write((kc_english() ? "kontur self same-c: at least two compiler builds are required\n" : "kontur self same-c: нужны хотя бы две сборки компилятора\n"), true)
            return false
        }
        count, bad, generated: int
        for path in &programs {
            if kb_contains(path, "_bind") || path_suffix(path, "/18_sdl.k") {
                continue
            }
            outcome := self_same_program(&tools, path)
            if outcome < 0 {
                bad += 1
            } else {
                generated += outcome
            }
            count += 1
        }
        cli_write((kc_english() ? "files: {count}, C output mismatches: {bad}\n" : "файлов: {count}, разный C: {bad}\n"))
        if generated == 0 {
            cli_write((kc_english() ? "kontur self same-c: no program generated C\n" : "kontur self same-c: ни одна программа не дала C\n"), true)
        }
        return bad == 0 && generated > 0
    }
}
