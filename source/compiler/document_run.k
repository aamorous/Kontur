when build.os != "web" {
    struct DocBuilder {
        root, work, count: int
        failed: list[string]
        source: string
        rule: bool
    }

    struct ExampleResult {
        shown, extra, code: string
    }

    fun host_in(folder: int, command: &list[string]) -> CliProcess {
        cwd := kc_path_full(tc_native_text("."))
        if !kc_cli_chdir(folder) {
            cli_fatal("не войти в {tr_text(folder)}")
        }
        result := cli_capture(host_args(command))
        if !kc_cli_chdir(cwd) {
            cli_fatal("не вернуться в {tr_text(cwd)}")
        }
        return result
    }

    fun doc_hints(folder: int, compiler, code: &string) -> string {
        checked := host_in(folder, {compiler.clone(), "check", "пример.k", "--hints"})
        copies := jv_get(jv_parse(&checked.output), "copies")
        if kc_jv_count(copies) == 0 {
            return code.clone()
        }
        out: string
        lines := sh_lines(code)
        for i in 0..lines.len {
            hints: list[string]
            for j in 0..kc_jv_count(copies) {
                item := kc_jv_at(copies, j)
                if jv_int(item, "line") == i + 1 {
                    label := jv_text(item, "msg")
                    hints.push("копия: {label}")
                }
            }
            line := &lines[i]
            if i > 0 {
                out.push("\n")
            }
            out.push(line)
            if hints.len == 0 {
                continue
            }
            if !kb_contains(line, "//") {
                out.push("   // ")
                out.push(cg_join(&hints, "; "))
            } else {
                start := 0
                for start < line.len && sh_space(line[start]) {
                    start += 1
                }
                for hint in &hints {
                    out.push("\n{line[..start]}// ↑ {hint}")
                }
            }
        }
        return out
    }

    fun doc_run(builder: *DocBuilder, code, mode, where: &string) -> ExampleResult {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        builder.count += 1
        folder := package_child(builder.work, "ex{builder.count}")
        kc_sh_fs(8, folder, 0)
        if !cli_save(package_child(folder, "пример.k"), "{code}\n") {
            cli_fatal("не записать пример {where}")
        }
        example := ExampleResult{code: code.clone()}
        compiler := tr_text(kc_sh_fs(6, 0, 0))
        built := host_in(folder, {compiler.clone(), "build", "пример.k", "-o", "x", "--debug"})
        if mode == "check" {
            if built.code != 0 {
                builder.failed.push("{where}: должен собраться, а:\n{doc_diagnostics(&built.errors)}")
            }
            return example
        }
        if mode == "error" {
            if built.code == 0 {
                builder.failed.push("{where}: должен не собраться, а собрался")
                example.shown = "(собирается — пример неверный)"
            } else {
                example.shown = doc_diagnostics(&built.errors)
            }
            return example
        }
        if built.code != 0 {
            example.shown = doc_diagnostics(&built.errors)
            builder.failed.push("{where}: не собирается:\n{example.shown}")
            return example
        }
        example.code = doc_hints(folder, &compiler, code)
        result := host_in(folder, {"timeout", "60", "./x"})
        if result.code == 124 {
            builder.failed.push("{where}: не кончился за минуту")
        } else if mode == "panic" {
            if result.code == 0 {
                builder.failed.push("{where}: должен упасть, а кончился хорошо")
            }
            example.extra = doc_newlines(&result.output).clone()
            example.shown = doc_newlines(&result.errors, true).clone()
        } else {
            if result.code != 0 {
                builder.failed.push("{where}: упал (код {result.code}):\n{result.errors}")
            }
            example.extra = doc_newlines(&result.errors).clone()
            example.shown = doc_newlines(&result.output).clone()
        }
        return example
    }
}
