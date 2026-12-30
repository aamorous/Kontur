when build.os != "web" {
    @safe extern fun kc_cli_here(command: int) -> int

    @safe extern fun kc_cli_temporary(path: int, folder: bool)

    @safe extern fun kc_cc_invoke(options, driver, output, file, profile: int, terminal: bool) -> bool

    // Stage the instrumented image beside the output. The user may have
    // a working executable there already, even if merging this profile fails.
    fun kc_profile_build(options, driver, output, file, args: int) -> bool {
        if CcMode(kc_cc_mode(options)) != CcMode.Release {
            cli_fatal((kc_english() ? "--pgo requires a standard Clang build" : "--pgo — для обычной сборки Clang"))
            return false
        }
        work := kc_cli_workdir(kc_path_parent(kc_path_full(output)))
        if work == 0 {
            cli_fatal((kc_english() ? "kontur --pgo: cannot create a directory next to {tr_text(output)}" : "kontur --pgo: не удалось создать папку рядом с {tr_text(output)}"))
            return false
        }
        kc_cli_temporary(work, true)
        instrumented := package_child(work, kc_sp_host_windows() ? "measure.exe" : "measure")
        raw := package_child(work, "p.profraw")
        merged := package_child(work, "p.profdata")
        kc_cli_temporary(instrumented, false)
        kc_cli_temporary(raw, false)
        kc_cli_temporary(merged, false)
        generate := tc_native_text("-fprofile-instr-generate={tr_text(raw)}")
        if !kc_cc_invoke(options, driver, instrumented, file, generate, false) {
            return false
        }
        run := kc_cli_args()
        kc_cli_push(run, instrumented)
        cli_append(run, args, 0)
        cli_write((kc_english() ? "kontur: --pgo: starting the profiling run\n" : "kontur: --pgo: запуск для замера\n"))
        code := kc_cli_here(run)
        kc_cli_release(run)
        if code != 0 {
            cli_write((kc_english() ? "kontur: --pgo: program exited with code {code}. Using the collected profile\n" : "kontur: --pgo: программа вышла с кодом {code} (замер всё равно взят)\n"), true)
        }
        merge := kc_cli_args()
        cli_word(merge, "llvm-profdata")
        cli_word(merge, "merge")
        cli_word(merge, "-o")
        kc_cli_push(merge, merged)
        kc_cli_push(merge, raw)
        result := cli_capture(merge)
        if result.code != 0 {
            cli_fatal((kc_english() ? "--pgo with Clang requires llvm-profdata\n{result.errors}" : "--pgo с clang: нужен llvm-profdata\n{result.errors}"))
            return false
        }
        profile := tc_native_text("-fprofile-instr-use={tr_text(merged)}")
        return kc_cc_invoke(options, driver, output, file, profile, false)
    }

    fun suite_header(name: &string, path: int) -> bool {
        driver := cc_driver()
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        if kc_sh_fs(9, path, tc_native_text("#include <{name}>\n")) == 0 {
            return false
        }
        command := kc_native_words(driver)
        cli_word(command, "-E")
        cc_inputs(command, CliInputs.Include, true, "-I")
        kc_cli_push(command, path)
        result := kc_cli_capture(command, 0)
        kc_cli_release(command)
        kc_sh_fs(11, path, 0)
        return kc_cli_result(result, 0) == 0
    }
}
