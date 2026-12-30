when build.os != "web" {
    @safe extern fun kc_cli_new_options() -> int

    @safe extern fun kc_cli_format(enabled: bool)

    @safe extern fun kc_cli_gdb() -> int

    fun cli_stem(file: int) -> string {
        path := tr_text(file)
        end := path.len
        for end > 0 && path[end - 1] == '/' {
            end -= 1
        }
        if kc_path_kind(file) != 2 {
            if path_suffix(path[..end], ".k") {
                end -= 2
            }
            return path[..end].clone()
        }
        folder := kc_path_full(tc_native_text(path[..end]))
        name := kc_cli_base(folder)
        // Building a directory from its parent must not replace the directory.
        if kc_path_kind(name) == 2 && tr_text(kc_path_full(name)) == tr_text(kc_path_full(file)) {
            return tr_text(kc_path_join(file, name))
        }
        return tr_text(name)
    }

    fun cli_output(file: int, os: &string, shared: bool) -> int {
        stem := cli_stem(file)
        if shared {
            path := tc_native_text(&stem)
            base := tr_text(kc_cli_base(path))
            name := os == "windows" ? "{base}.dll" : os == "macos" || os == "ios" ? "lib{base}.dylib" : "lib{base}.so"
            if kb_contains(&stem, "/") || (kc_sp_host_windows() && kb_contains(&stem, "\\")) {
                return package_child(kc_path_parent(path), &name)
            }
            return tc_native_text(&name)
        }
        suffix := os == "web" ? ".js" : os == "windows" ? ".exe" : ""
        return tc_native_text("{stem}{suffix}")
    }

    fun cli_build(args: int, keep: bool) -> int {
        explicit := kc_native_word(args, -1) > 2 && !sh_starts(driver_arg(args, 2), "-")
        file := explicit ? kc_native_word(args, 2) : tc_native_text(".")
        kc_ed_project(tc_native_text("."))
        options := kc_cli_new_options()
        out := kc_build_options(args, explicit ? 3 : 2, options, kc_cc_profile_args(options))
        if out == 0 {
            out = cli_output(file, tc_text(13, 0), kc_cc_flag(options, 5))
        }
        kc_cli_format(!kc_cc_flag(options, 13) && !kc_cc_flag(options, 6) && cli_env("KONTUR_FORMAT_ON_BUILD") != "0")
        return kc_program_build(file, out, options, true, false, keep) ? 0 : 1
    }

    fun cli_host_only(db: bool) {
        os := tr_text(kc_cli_host(true))
        arch := tr_text(kc_cli_host(false))
        target := tc_text(13, 0)
        if target == os && tc_text(14, 0) == arch {
            return
        }
        if db {
            cli_fatal((kc_english() ? "kontur db runs on the host only" : "kontur db: команда для этой машины"))
        }
        cli_fatal((kc_english() ? "run targets this host ({os}, {arch}). For {target} use kontur build ... --os {target}" : "run — только для этой машины ({os}, {arch}); под {target}: kontur build ... --os {target}"))
    }

    // Use a private directory for every run, even for repeated invocations
    // with the same PID or when the program has its own build hooks.
    fun cli_temp_program(name: &string) -> int {
        dir := kc_cli_workdir(kc_cli_tmp())
        if dir == 0 {
            cli_fatal((kc_english() ? "kontur: cannot prepare command {name}" : "kontur: не подготовить команду {name}"))
        }
        kc_cli_temporary(dir, true)
        suffix := kc_sp_host_windows() ? ".exe" : ""
        out := package_child(dir, "{name}{suffix}")
        kc_cli_temporary(out, false)
        kc_cli_temporary(tc_native_text("{tr_text(out)}.c"), false)
        return out
    }

    fun cli_development(file, out: int, dev, report, keep: bool) -> bool {
        options := kc_cli_new_options()
        kc_cli_compile(options, !report, dev && !report, false, false, false, false, false, report)
        return kc_program_build(file, out, options, false, false, keep)
    }

    fun cli_db(args: int, keep: bool) -> int {
        cli_host_only(true)
        out := cli_temp_program("db_tool")
        src := package_child(kc_path_parent(out), "db_tool.k")
        kc_cli_temporary(src, false)
        if kc_sh_fs(9, src, kc_resource_text(tc_native_text("tools/db.k"))) == 0 {
            cli_fatal((kc_english() ? "kontur db: cannot write {tr_text(src)}" : "kontur db: не записать {tr_text(src)}"))
        }
        if !cli_development(src, out, false, false, keep) {
            return 1
        }
        cmd := kc_cli_args()
        kc_cli_push(cmd, out)
        cli_append(cmd, args, 2)
        // The internal tool returns its command report on stdout. Route a
        // failed command to stderr without matching localized text.
        report := cli_capture(cmd)
        cli_write(&report.output, report.code != 0)
        cli_write(&report.errors, true)
        return report.code
    }

    fun cli_debugger(command, out: int) {
        script := tc_native_text("{tr_text(out)}.py")
        kc_cli_temporary(script, false)
        if kc_sh_fs(9, script, kc_cli_gdb()) == 0 {
            cli_fatal((kc_english() ? "kontur debug: cannot write {tr_text(script)}" : "kontur debug: не записать {tr_text(script)}"))
        }
        cli_word(command, "gdb")
        cli_word(command, "-q")
        cli_word(command, "-x")
        kc_cli_push(command, script)
        cli_word(command, "--args")
    }

    fun cli_run(args: int, debug, keep: bool) -> int {
        count := kc_native_word(args, -1)
        first := 2
        file := tc_native_text(".")
        if count > 2 {
            path := kc_native_word(args, 2)
            name := tr_text(path)
            if debug && name == "--gdb-script" {
                kc_cli_write(kc_cli_gdb(), false)
                return 0
            }
            if path_suffix(&name, ".k") || kc_path_kind(path) == 2 {
                file = path
                first = 3
            }
        }
        kc_ed_project(tc_native_text("."))
        if !debug {
            cli_host_only(false)
        }
        out := cli_temp_program(debug ? "kontur-debug" : "kontur-run")
        cmd := kc_cli_args()
        defer kc_cli_release(cmd)
        if debug {
            cli_debugger(cmd, out)
        }
        kc_cli_push(cmd, out)
        report, trailing: bool
        for i in first..count {
            word := driver_arg(args, i)
            if !trailing && word == "--" && (!debug || i == first) {
                trailing = true
            } else if !debug && !trailing && word == "--opt-report" {
                report = true
            } else {
                kc_cli_push(cmd, kc_native_word(args, i))
            }
        }
        if !cli_development(file, out, !debug, report, keep) {
            return 1
        }
        if debug {
            kc_cli_environment(tc_native_text("KONTUR_DEBUG"), tc_native_text("1"))
        }
        return kc_cli_here(cmd)
    }
}
