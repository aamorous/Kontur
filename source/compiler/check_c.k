when build.os != "web" {
    struct CheckReport {
        count, analyzed, warnings, executed, failures: int
        gcc, msan: bool
    }

    fun self_analyze(summary: *CheckReport, work, file: int, name: &string) {
        cmd := kc_cli_args()
        cli_words(cmd, "gcc -std=c99 -O1 -fanalyzer -Wno-analyzer-malloc-leak -c -o")
        kc_cli_push(cmd, package_child(work, "{name}.o"))
        kc_cli_push(cmd, file)
        result := cli_capture(cmd)
        if result.code == 0 {
            summary.analyzed += 1
        }
        warnings: list[string]
        for line in sh_lines(&result.errors) {
            if kb_contains(&line, "warning:") {
                warnings.push(line)
            }
        }
        if warnings.len != 0 {
            cli_write((kc_english() ? "analyzer, {name}: {warnings.len}\n" : "анализатор, {name}: {warnings.len}\n"))
            for i in 0..warnings.len {
                if i == 5 {
                    break
                }
                cli_write("    {warnings[i]}\n")
            }
            summary.warnings += warnings.len
        }
    }

    fun self_msan(summary: *CheckReport, work, file, program: int, name: &string) {
        binary := package_child(work, name)
        cmd := kc_cli_args()
        cli_words(cmd, "clang -std=c99 -O1 -g -w -fsanitize=memory -fno-omit-frame-pointer -o")
        kc_cli_push(cmd, binary)
        kc_cli_push(cmd, file)
        cli_words(cmd, "-lm -lpthread")
        if cli_capture(cmd).code != 0 {
            return
        }
        caller := kc_path_full(tc_native_text("."))
        if !kc_cli_chdir(kc_path_parent(program)) {
            cli_fatal((kc_english() ? "kontur self check-c: program directory not found: {tr_text(program)}" : "kontur self check-c: нет папки программы {tr_text(program)}"))
        }
        result := cli_capture(host_args({"timeout", "30", tr_text(binary)}))
        if !kc_cli_chdir(caller) {
            cli_fatal((kc_english() ? "kontur self check-c: cannot return to {tr_text(caller)}" : "kontur self check-c: не вернуться в {tr_text(caller)}"))
        }
        at := text_find(&result.errors, "MemorySanitizer", 0)
        if at >= 0 {
            cli_write("MemorySanitizer, {name}:\n")
            lines := sh_lines(result.errors[at..])
            for i in 0..lines.len {
                if i == 4 {
                    break
                }
                cli_write("    {lines[i]}\n")
            }
            summary.failures += 1
        } else if result.code == 0 {
            summary.executed += 1
        }
    }

    fun self_inspect(summary: *CheckReport, work: int, path: &string) {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        program := tc_native_text(path)
        base := tr_text(kc_cli_base(program))
        name := &base[..base.len - 2]
        // These examples interact with other programs, SDL, a database or the network.
        if (name.len >= 3 && name[0] == '3' && name[1] >= '1' && name[1] <= '5' && name[2] == '_') ||
        sh_starts(name, "50_") || name == "18_sdl" {
            return
        }
        code := developer_export(kc_sh_fs(6, 0, 0), path)
        if code.code != 0 || code.output.len == 0 {
            return
        }
        file := package_child(work, "{name}.c")
        if !cli_save(file, &code.output) {
            cli_fatal((kc_english() ? "kontur self check-c: cannot write {tr_text(file)}" : "kontur self check-c: не записать {tr_text(file)}"))
        }
        summary.count += 1
        if summary.gcc {
            self_analyze(*summary, work, file, name)
        }
        if summary.msan {
            self_msan(*summary, work, file, program, name)
        }
        kc_cli_flush()
    }

    fun self_check_c(root: int) -> bool {
        checks := CheckReport{gcc: info_on_path("gcc"), msan: info_on_path("clang") && info_on_path("timeout")}
        if !checks.gcc && !checks.msan {
            cli_write((kc_english() ? "kontur self check-c: requires GCC or Clang and timeout\n" : "kontur self check-c: нужен GCC или Clang с timeout\n"), true)
            return false
        }
        work := developer_work()
        defer kc_cli_remove_tree(work)
        for path in developer_programs(root, false) {
            self_inspect(*checks, work, &path)
        }
        cli_write((kc_english() ? "programs: {checks.count}, analyzed by GCC: {checks.analyzed}, findings: {checks.warnings}\n" : "программ: {checks.count}, GCC проверил {checks.analyzed}, замечаний: {checks.warnings}\n"))
        cli_write((kc_english() ? "MemorySanitizer: {checks.executed} successful runs, {checks.failures} failures\n" : "MemorySanitizer: успешных запусков {checks.executed}, ошибок {checks.failures}\n"))
        if checks.analyzed + checks.executed + checks.failures == 0 {
            cli_write((kc_english() ? "kontur self check-c: no programs were checked\n" : "kontur self check-c: ни одна программа не проверена\n"), true)
            return false
        }
        return checks.failures == 0
    }
}
