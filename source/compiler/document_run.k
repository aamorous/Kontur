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
            cli_fatal((kc_english() ? "cannot enter {tr_text(folder)}" : "не войти в {tr_text(folder)}"))
        }
        result := cli_capture(host_args(command))
        if !kc_cli_chdir(cwd) {
            cli_fatal((kc_english() ? "cannot return to {tr_text(cwd)}" : "не вернуться в {tr_text(cwd)}"))
        }
        return result
    }

    fun doc_hints(folder: int, compiler, code: &string) -> string {
        checked := host_in(folder, {compiler.clone(), "check", (kc_english() ? "example.k" : "пример.k"), "--hints"})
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
                    hints.push((kc_english() ? "copy: {label}" : "копия: {label}").clone())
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
        if !cli_save(package_child(folder, (kc_english() ? "example.k" : "пример.k")), "{code}\n") {
            cli_fatal((kc_english() ? "cannot write example {where}" : "не записать пример {where}"))
        }
        example := ExampleResult{code: code.clone()}
        compiler := tr_text(kc_sh_fs(6, 0, 0))
        built := host_in(folder, {compiler.clone(), "build", (kc_english() ? "example.k" : "пример.k"), "-o", "x", "--debug"})
        if mode == "check" {
            if built.code != 0 {
                builder.failed.push((kc_english() ? "{where}: expected a successful build, got:\n{doc_diagnostics(&built.errors)}" : "{where}: должен собраться, а:\n{doc_diagnostics(&built.errors)}").clone())
            }
            return example
        }
        if mode == "error" {
            if built.code == 0 {
                builder.failed.push((kc_english() ? "{where}: expected a compile error, but the program compiled" : "{where}: должен не собраться, а собрался").clone())
                example.shown = (kc_english() ? "(unexpectedly compiled)" : "(собирается — пример неверный)").clone()
            } else {
                example.shown = doc_diagnostics(&built.errors)
            }
            return example
        }
        if built.code != 0 {
            example.shown = doc_diagnostics(&built.errors)
            builder.failed.push((kc_english() ? "{where}: build failed:\n{example.shown}" : "{where}: не собирается:\n{example.shown}").clone())
            return example
        }
        example.code = doc_hints(folder, &compiler, code)
        result := host_in(folder, {"timeout", "60", "./x"})
        if result.code == 124 {
            builder.failed.push((kc_english() ? "{where}: timed out after one minute" : "{where}: не кончился за минуту").clone())
        } else if mode == "panic" {
            if result.code == 0 {
                builder.failed.push((kc_english() ? "{where}: expected a panic, but the program completed" : "{where}: должен упасть, а кончился хорошо").clone())
            }
            example.extra = doc_newlines(&result.output).clone()
            example.shown = doc_newlines(&result.errors, true).clone()
        } else {
            if result.code != 0 {
                builder.failed.push((kc_english() ? "{where}: failed (exit code {result.code}):\n{result.errors}" : "{where}: упал (код {result.code}):\n{result.errors}").clone())
            }
            example.extra = doc_newlines(&result.errors).clone()
            example.shown = doc_newlines(&result.output).clone()
        }
        return example
    }
}
