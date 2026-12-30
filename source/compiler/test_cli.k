when build.os != "web" {
    struct TestSuite {
        driver, os, arch, cc, temp, runner: int
        strict, tsan, plain, incremental, foreign, web, windows, wine: bool
        passed_label, failed_label: string
        total, failed: int
    }

    // A directory containing one library package is a single test target.
    fun suite_package(path: int) -> bool {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        files := kc_directory(path)
        if files == 0 {
            return false
        }
        defer kc_directory_close(files)
        package_name: string
        for i in 0..kc_directory_length(files) {
            name := kc_directory_entry(files, i, false)
            if kc_directory_entry(files, i, true) != 0 || !path_suffix(tr_text(name), ".k") {
                continue
            }
            input := cli_text(kc_path_join(path, name))
            if input.data == 0 || input.nul {
                return false
            }
            source := tr_text(input.data)
            start := -1
            for n in 0..source.len {
                if source[n] == 'p' && sh_starts(source[n..], "package ") {
                    if n == 0 || source[n - 1] == '\n' {
                        start = n + 8
                    }
                    break
                }
            }
            if start < 0 {
                return false
            }
            for start < source.len && source[start] <= ' ' {
                start += 1
            }
            end := start
            for end < source.len && source[end] > ' ' {
                end += 1
            }
            if end == start || (package_name.len != 0 && package_name != source[start..end]) {
                return false
            }
            if package_name.len == 0 {
                package_name = source[start..end].clone()
            }
        }
        return package_name.len != 0
    }

    fun suite_is_program(path: int) -> bool =
    kc_path_kind(package_child(path, "main.k")) == 1 || suite_package(path)

    fun suite_collect(path, programs, fixtures: int) {
        if kc_path_kind(path) == 1 {
            kc_cli_push(programs, path)
            return
        }
        entries := kc_directory(path)
        if entries == 0 {
            cli_fatal((kc_english() ? "directory not found: {tr_text(path)}" : "нет папки {tr_text(path)}"))
            return
        }
        defer kc_directory_close(entries)
        single := suite_is_program(path)
        if single {
            kc_cli_push(programs, path)
        }
        for i in 0..kc_directory_length(entries) {
            raw := kc_directory_entry(entries, i, false)
            name := tr_text(raw)
            folder := kc_directory_entry(entries, i, true) != 0
            if !folder && path_suffix(&name, ".k.in") {
                kc_cli_push(fixtures, kc_path_join(path, raw))
            } else if !single {
                child := kc_path_join(path, raw)
                if (folder ? suite_is_program(child) : path_suffix(&name, ".k")) {
                    kc_cli_push(programs, child)
                }
            }
        }
        kc_cli_sort(programs)
        kc_cli_sort(fixtures)
    }

    fun suite_report(s: *TestSuite, name, reason: &string, newline: bool = true) {
        s.total += 1
        if reason.len == 0 {
            cli_write("  {s.passed_label}   {name}\n")
        } else {
            s.failed += 1
            cli_write("  {s.failed_label} {name}{reason}")
            if newline {
                cli_write("\n")
            }
        }
    }

    // Verify both idempotence and token preservation independently of the golden file.
    fun suite_format(s: *TestSuite, path: int) {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        base := tr_text(kc_cli_base(path))
        file := tr_text(path)
        want := cli_text(tc_native_text("{file[..file.len - 3]}.want"))
        input := cli_text(path)
        if want.data == 0 {
            suite_report(*s, &base, (kc_english() ? ": missing {base[..base.len - 3]}.want" : ": нет {base[..base.len - 3]}.want"))
        } else if input.data == 0 || input.nul || want.nul {
            suite_report(*s, &base, (kc_english() ? ": cannot read the formatting example" : ": не удалось прочесть текст примера"))
        } else {
            source := tr_text(input.data)
            formatted := kf_format(&source)
            if formatted != tr_text(want.data) || kf_format(&formatted) != formatted || !kf_same_tokens(&source, &formatted) {
                suite_report(*s, &base, (kc_english() ? ": unexpected kontur fmt output:\n{formatted}" : ": kontur fmt даёт другое:\n{formatted}"), false)
            } else {
                suite_report(*s, &base, "")
            }
        }
    }

    fun suite_skip(s: &TestSuite, expect: &TestExpectation) -> string {
        for os in &expect.excluded {
            if os == tr_text(s.os) {
                return (kc_english() ? "unavailable on {os}" : "не для {os}").clone()
            }
        }
        if s.plain && suite_checked_only(&expect.panic) {
            return (kc_english() ? "panic requires checked mode. Omit --plain" : "паника только с проверками: без --plain").clone()
        }
        for name in &expect.variables {
            if cli_env(name).len == 0 {
                return (kc_english() ? "missing {name}" : "нет {name}").clone()
            }
        }
        for name in &expect.headers {
            if !suite_header(name, package_child(s.temp, "header.c")) {
                return (kc_english() ? "missing {name}" : "нет {name}").clone()
            }
        }
        for name in &expect.programs {
            if !kc_host_program(tc_native_text(name), true) {
                return (kc_english() ? "missing {name}" : "нет {name}").clone()
            }
        }
        return ""
    }

    fun suite_build(s: &TestSuite, file, bin: int, locale: &string) -> CliProcess {
        cmd := kc_cli_args()
        kc_cli_push(cmd, s.driver)
        // A fixture can check exact diagnostics in either language.
        if locale.len > 0 {
            cli_word(cmd, "--lang")
            cli_word(cmd, locale)
        }
        cli_word(cmd, "build")
        kc_cli_push(cmd, file)
        cli_word(cmd, "-o")
        kc_cli_push(cmd, bin)
        cli_word(cmd, "--tests")
        if s.incremental {
            cli_word(cmd, "--incremental")
        }
        if s.foreign {
            cli_word(cmd, "--debug")
        } else if !s.plain {
            cli_word(cmd, s.tsan ? "--tsan" : "--asan")
        }
        if s.strict {
            cli_word(cmd, "--strict-c")
        }
        kc_forward_options(cmd, s.os, s.arch, s.cc)
        return cli_capture(cmd)
    }

    fun suite_compile(s: &TestSuite, expect: &TestExpectation, file, bin: int) -> string {
        built := suite_build(s, file, bin, &expect.locale)
        if expect.errors.len > 0 {
            if built.code == 0 {
                return (kc_english() ? "expected compilation to fail, but it succeeded" : "должна была быть ошибка компиляции, а собралось").clone()
            }
            if built.code != 1 {
                return (kc_english() ? "compiler exited with code {built.code} while checking an expected error:\n{built.errors}" : "компилятор завершился с кодом {built.code} при проверке ожидаемой ошибки:\n{built.errors}").clone()
            }
            for reason in &expect.errors {
                if !kb_contains(&built.errors, reason) {
                    return (kc_english() ? "missing expected error '{reason}'. Received:\n{built.errors}" : "нет ошибки «{reason}»; было:\n{built.errors}").clone()
                }
            }
        } else if built.code != 0 {
            return (kc_english() ? "build failed:\n{built.errors}" : "не собралось:\n{built.errors}").clone()
        } else if expect.has_copies {
            cmd := kc_cli_args()
            kc_cli_push(cmd, s.driver)
            cli_word(cmd, "check")
            kc_cli_push(cmd, file)
            cli_word(cmd, "--copies")
            checked := cli_capture(cmd)
            if checked.code != 0 {
                return (kc_english() ? "cannot check copies:\n{checked.errors}" : "не удалось проверить копии:\n{checked.errors}").clone()
            }
            actual := suite_copies(&checked.output)
            if actual != expect.copies {
                return (kc_english() ? "expected copies on lines {expect.copies}, got {actual}" : "копии не там: ожидались на строках {expect.copies}, а были на {actual}").clone()
            }
        }
        return ""
    }

    fun suite_command(s: &TestSuite, bin: int) -> int {
        cmd := kc_cli_args()
        if s.runner != 0 {
            kc_cli_push(cmd, s.runner)
        }
        kc_cli_push(cmd, bin)
        return cmd
    }

    fun suite_main(expect: &TestExpectation, result: &CliProcess) -> string {
        if expect.panic.len > 0 {
            if result.code == 0 {
                return (kc_english() ? "expected a panic, but the program exited normally" : "должна была быть паника, а программа завершилась").clone()
            }
            if !kb_contains(&result.errors, &expect.panic) {
                return (kc_english() ? "missing expected panic '{expect.panic}'. Received:\n{result.errors}" : "нет паники «{expect.panic}»; было:\n{result.errors}").clone()
            }
        } else if result.code != 0 {
            return (kc_english() ? "program failed (exit code {result.code}):\n{result.output}{result.errors}" : "программа упала (код {result.code}):\n{result.output}{result.errors}").clone()
        } else if expect.has_out && result.output != expect.output {
            return (kc_english() ? "stdout mismatch.\nExpected:\n{expect.output}Received:\n{result.output}" : "вывод не тот.\nожидалось:\n{expect.output}было:\n{result.output}").clone()
        } else if expect.has_err && result.errors != expect.err_output {
            return (kc_english() ? "stderr mismatch.\nExpected:\n{expect.err_output}Received:\n{result.errors}" : "в stderr не то.\nожидалось:\n{expect.err_output}было:\n{result.errors}").clone()
        }
        return ""
    }

    fun suite_execute(s: *TestSuite, expect: &TestExpectation, name: &string, file, bin: int) {
        kc_cli_scope(true)
        defer kc_cli_scope(false)
        problem := suite_compile(s, expect, file, bin)
        if problem.len != 0 {
            suite_report(*s, name, ": {problem}")
            return
        }
        if expect.errors.len != 0 {
            suite_report(*s, name, "")
            return
        }
        // Emscripten's Node preload reads <program>.data relative to the
        // working directory, both for --k-list and each isolated run.
        caller := s.web ? kc_path_full(tc_native_text(".")) : 0
        if s.web && !kc_cli_chdir(s.temp) {
            cli_fatal((kc_english() ? "kontur test: cannot enter {tr_text(s.temp)}" : "kontur test: не войти в {tr_text(s.temp)}"))
        }
        defer {
            if s.web && !kc_cli_chdir(caller) {
                cli_fatal((kc_english() ? "kontur test: cannot return to {tr_text(caller)}" : "kontur test: не вернуться в {tr_text(caller)}"))
            }
        }
        list_cmd := suite_command(s, bin)
        cli_word(list_cmd, "--k-list")
        listed := cli_capture(list_cmd, s.wine ? tc_native_text("WINEDEBUG=-all ") : 0)
        names: list[string]
        if listed.code == 0 {
            for line in library_split(&listed.output, u8('\n')) {
                entry := sh_trim(&line)
                if entry.len > 0 {
                    names.push(entry)
                }
            }
        }
        prefix: string
        if expect.seed.len > 0 {
            prefix.push("KONTUR_SEED={expect.seed} ")
        }
        if s.wine {
            prefix.push("WINEDEBUG=-all ")
        } else if s.tsan {
            prefix.push("TSAN_OPTIONS=halt_on_error=1 ")
        } else if !s.plain && !s.foreign && cli_env("ASAN_OPTIONS").len == 0 {
            // Apple Clang ships ASan without LeakSanitizer on some macOS versions.
            // Leave other targets at the runtime default and respect caller options.
            os := tr_text(s.os)
            if os == "macos" {
                prefix.push("ASAN_OPTIONS=detect_leaks=0 ")
            } else if os == "linux" {
                prefix.push("ASAN_OPTIONS=detect_leaks=1 ")
            }
        }
        environment := tc_native_text(&prefix)
        if expect.has_out || expect.has_err || expect.panic.len != 0 || names.len == 0 {
            result := cli_capture(suite_command(s, bin), environment)
            why := suite_main(expect, &result)
            if why.len != 0 {
                suite_report(*s, name, ": {why}")
                return
            }
            suite_report(*s, name, "")
        }
        // A failing @test must not prevent later tests from executing.
        for entry in &names {
            cmd := suite_command(s, bin)
            cli_word(cmd, "--k-test")
            cli_word(cmd, entry)
            run := cli_capture(cmd, environment)
            if run.code == 0 {
                suite_report(*s, "{name} {entry}", "")
            } else {
                suite_report(*s, "{name} {entry}", (kc_english() ? " (exit code {run.code}):\n{run.output}{run.errors}" : " (код {run.code}):\n{run.output}{run.errors}"), false)
            }
        }
    }

    fun suite_program(s: *TestSuite, file, index: int) {
        base := tr_text(kc_cli_base(file))
        directory := kc_path_kind(file) == 2
        source := directory ? package_child(file, "main.k") : file
        name := directory ? "{base}/" : base.clone()
        expect: TestExpectation
        if !directory || kc_path_kind(source) == 1 {
            kc_cli_scope(true)
            data := cli_text(source)
            if data.data == 0 || data.nul {
                kc_cli_scope(false)
                suite_report(*s, &name, (kc_english() ? ": cannot read test source" : ": не удалось прочесть текст теста"))
                return
            }
            expect = suite_expectation(tr_text(data.data))
            kc_cli_scope(false)
        }
        skip := suite_skip(s, &expect)
        if skip.len != 0 {
            cli_write("  --   {name} ({skip})\n")
            return
        }
        if expect.seed.len > 0 && !suite_seed(&expect.seed) {
            suite_report(*s, &name, (kc_english() ? ": seed must be an integer between 0 and 18446744073709551615" : ": зерно должно быть целым числом от 0 до 18446744073709551615"))
            return
        }
        bin_name := path_suffix(&base, ".k") ? base[..base.len - 2].clone() : base.clone()
        if bin_name.len == 0 || bin_name == "." || bin_name == ".." {
            bin_name = "test-{index}"
        }
        suffix := s.web ? ".js" : s.windows ? ".exe" : ""
        bin := package_child(s.temp, "{bin_name}{suffix}")
        suite_execute(*s, &expect, &name, file, bin)
        kc_cli_flush()
        kc_sh_fs(11, bin, 0)
        kc_sh_fs(11, package_child(s.temp, "{bin_name}{suffix}.c"), 0)
        if s.web {
            kc_sh_fs(11, package_child(s.temp, "{bin_name}.wasm"), 0)
            kc_sh_fs(11, package_child(s.temp, "{bin_name}.data"), 0)
            kc_sh_fs(11, package_child(s.temp, "index.html"), 0)
        }
    }

    fun suite_run(s: *TestSuite, path: int) -> bool {
        s.total = 0
        s.failed = 0
        programs := kc_cli_args()
        fixtures := kc_cli_args()
        defer kc_cli_release(programs)
        defer kc_cli_release(fixtures)
        suite_collect(path, programs, fixtures)
        s.temp = kc_cli_workdir(kc_cli_tmp())
        if s.temp == 0 {
            cli_fatal((kc_english() ? "kontur test: cannot create a temporary directory" : "kontur test: не удалось создать временную папку"))
            return false
        }
        if s.web {
            // Node and the command capture files must both stay reachable
            // after chdir, including when TMPDIR is relative to the caller.
            tmp := kc_cli_tmp()
            root := kc_path_full(tmp)
            if tr_text(root) != tr_text(tmp) {
                kc_cli_environment(tc_native_text("TMPDIR"), root)
            }
            s.temp = kc_path_full(s.temp)
        }
        for i in 0..kc_native_word(fixtures, -1) {
            suite_format(*s, kc_native_word(fixtures, i))
        }
        for i in 0..kc_native_word(programs, -1) {
            suite_program(*s, kc_native_word(programs, i), i)
        }
        kc_cli_rmdir(s.temp)
        cli_write((kc_english() ? "{s.total} tests, {s.failed} failed\n" : "{s.total} тестов, не прошло: {s.failed}\n"))
        return s.failed == 0
    }

    fun suite_target(s: *TestSuite) {
        os := tr_text(s.os)
        arch := tr_text(s.arch)
        host := tr_text(kc_cli_host(true))
        s.foreign = os != host || arch != tr_text(kc_cli_host(false))
        s.web = os == "web"
        s.windows = os == "windows"
        s.wine = s.windows && host != "windows"
        if s.web {
            s.runner = tc_native_text("node")
        } else if s.wine {
            s.runner = tc_native_text("wine")
        } else if os == "linux" && host == "linux" && s.foreign {
            s.runner = tc_native_text(arch == "arm64" ? "qemu-aarch64" : "qemu-x86_64")
            prefix := tc_native_text("QEMU_LD_PREFIX")
            if kc_path_environment(prefix) == 0 {
                root := tc_native_text(arch == "arm64" ? "/usr/aarch64-linux-gnu" : "/usr/x86_64-linux-gnu")
                if kc_path_kind(root) == 2 {
                    kc_cli_environment(prefix, root)
                }
            }
        }
    }

    export fun kc_test_cli(args, first, os, arch, cc: int) -> int {
        s := TestSuite{driver: kc_sh_fs(6, 0, 0), os: os, arch: arch, cc: cc, passed_label: "ok", failed_label: "FAIL"}
        dirs: list[int]
        i := first
        count := kc_native_word(args, -1)
        for i < count {
            raw := kc_native_word(args, i)
            arg := tr_text(raw)
            i += 1
            switch arg {
            case "--tsan":
                s.tsan = true
            case "--strict-c":
                s.strict = true
            case "--plain":
                s.plain = true
            case "--incremental":
                s.incremental = true
            case "--seed":
                if i == count {
                    cli_fatal((kc_english() ? "kontur test --seed: expected a value" : "kontur test --seed: нужно значение"))
                    return 1
                }
                seed := kc_native_word(args, i)
                if !suite_seed(tr_text(seed)) {
                    cli_fatal((kc_english() ? "kontur test --seed: expected an integer between 0 and 18446744073709551615" : "kontur test --seed: нужно целое число от 0 до 18446744073709551615"))
                    return 1
                }
                kc_cli_environment(tc_native_text("KONTUR_SEED"), seed)
                i += 1
            default:
                if sh_starts(&arg, "-") {
                    cli_fatal((kc_english() ? "kontur test: unknown flag {arg}" : "kontur test: неизвестный флаг {arg}"))
                    return 1
                }
                end := arg.len
                for end > 1 && arg[end - 1] == '/' {
                    end -= 1
                }
                dirs.push(end == arg.len ? raw : tc_native_text(arg[..end]))
            }
        }
        if dirs.len == 0 {
            for path in & {"lang/dev/tests", "lang/tests", "tests/lang"} {
                dir := tc_native_text(path)
                if kc_path_kind(dir) == 2 {
                    dirs.push(dir)
                    break
                }
            }
            if dirs.len == 0 && kc_path_kind(tc_native_text("kontur.c")) == 1 &&
            kc_path_kind(tc_native_text("dev/tests")) == 2 {
                dirs.push(tc_native_text("dev/tests"))
            }
        }
        suite_target(*s)
        color := cli_env("NO_COLOR").len == 0 && cli_env("TERM") != "dumb" && kc_cli_terminal(true)
        if color {
            esc: string
            esc.push(u8(27))
            s.passed_label = "{esc}[38;5;108mok{esc}[39m"
            s.failed_label = "{esc}[38;5;174mFAIL{esc}[39m"
        }
        code := 0
        // Source releases can omit the development suite. Run a real, bundled
        // program without guessing which examples need input or filesystem access.
        if dirs.len == 0 {
            if kc_path_kind(tc_native_text("lang/kontur.c")) != 1 && kc_path_kind(tc_native_text("kontur.c")) != 1 {
                cli_fatal((kc_english() ? "kontur test: specify a test file or directory" : "kontur test: укажите файл или папку с тестами"))
                return 1
            }
            source := kc_bundled_file(tc_native_text("runtime/smoke.k"))
            folder := kc_cli_workdir(kc_cli_tmp())
            if folder == 0 {
                cli_fatal((kc_english() ? "kontur test: cannot create a temporary directory" : "kontur test: не удалось создать временную папку"))
                return 1
            }
            path := package_child(folder, "smoke.k")
            defer {
                kc_sh_fs(11, path, 0)
                kc_cli_rmdir(folder)
            }
            if source == 0 || kc_sh_fs(9, path, source) == 0 {
                cli_fatal((kc_english() ? "kontur test: cannot prepare built-in tests" : "kontur test: не удалось подготовить встроенные тесты"))
                return 1
            }
            cli_write((kc_english() ? "Built-in compiler and standard library tests (without lang/dev/tests)\n" : "Встроенные проверки компилятора и стандартной библиотеки (без lang/dev/tests)\n"))
            if !suite_run(*s, path) {
                code = 1
            }
        }
        for path in &dirs {
            if !suite_run(*s, path) {
                code = 1
            }
        }
        if color {
            kc_cli_flush()
            kc_cli_terminal(false)
        }
        return code
    }
}
