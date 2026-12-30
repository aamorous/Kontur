when build.os != "web" {
    @safe extern fun kc_process_start(command, output, errors: int) -> int

    @safe extern fun kc_process_wait(child: int, stop: bool, peak: ptr[int]) -> int

    @safe extern fun kc_process_pause()

    @safe extern fun kc_process_hz() -> int

    @safe extern fun kc_jv_real(value: int) -> f64

    struct Bench {
        root, work, compiler: string
        out, errors: int
    }

    struct BenchSample {
        elapsed: f64
        peak: int
        output: string
    }

    fun bench_read(path: int) -> string {
        data := cli_text(path)
        return data.data == 0 || data.nul ? "" : tr_text(data.data)
    }

    fun bench_start(b: &Bench, words: &list[string]) -> int {
        args := host_args(words)
        defer kc_cli_release(args)
        return kc_process_start(args, b.out, b.errors)
    }

    fun bench_wait(child: int, stop: bool, peak: *int) -> int {
        unsafe {
            return kc_process_wait(child, stop, addr(peak))
        }
    }

    fun bench_run(b: &Bench, words: &list[string]) -> BenchSample or string {
        sample: BenchSample
        start := kc_ir_tick()
        child := bench_start(b, words)
        if child <= 0 {
            return fail (kc_english() ? "cannot start {words[0]}" : "не запустить {words[0]}").clone()
        }
        code := bench_wait(child, false, *sample.peak)
        sample.elapsed = kc_ir_tick() - start
        text := bench_read(b.out)
        sample.output = sh_trim(&text)
        if code != 0 || sample.output.len == 0 {
            return fail (kc_english() ? "{words[0]} failed (code {code}): {sample.output} {bench_read(b.errors)}" : "сбой {words[0]} (код {code}): {sample.output} {bench_read(b.errors)}").clone()
        }
        return ok sample
    }

    fun bench_command(words: &list[string], cwd: int = 0) -> void or string {
        result := cwd == 0 ? cli_capture(host_args(words)) : host_in(cwd, words)
        if result.code != 0 {
            command := cg_join(words, " ")
            return fail "{command}:\n{result.output}{result.errors}"
        }
        return ok
    }

    fun bench_build(words: &list[string], folder: int = 0, source: &string = "") -> f64 or string {
        best := -1.0
        for i in 0..3 {
            // Invalidate Go's final program without rebuilding the standard library.
            if folder != 0 && !cli_save(package_child(folder, "main.go"), "{source}\n// {i} {kc_ir_tick()}\n") {
                return fail (kc_english() ? "cannot write main.go" : "не записать main.go").clone()
            }
            start := kc_ir_tick()
            bench_command(words, folder)?
            elapsed := kc_ir_tick() - start
            if best < 0.0 || elapsed < best {
                best = elapsed
            }
        }
        return ok best
    }

    fun bench_number(s: &string) -> f64 or string {
        if s.len != 0 && digit(s[0]) && jv_number_end(s, 0) == s.len {
            number := kc_jv_new('n', tc_native_text(s))
            if number != 0 {
                return ok kc_jv_real(number)
            }
        }
        return fail (kc_english() ? "invalid benchmark time: {s}" : "некорректное время в выводе теста: {s}").clone()
    }

    fun bench_integer(s: &string) -> int {
        i := 0
        value := rg_decimal(s, *i, true) or -1
        return i == s.len ? value : -1
    }

    fun bench_suite(b: &Bench, option, duration: &string) -> void or string {
        switch option {
        case "tasks":
            return bench_tasks(b)
        case "http":
            return bench_http(b, duration)
        }
        return bench_programs(b)
    }

    fun self_bench(root, args: int) -> int {
        if kc_sp_host_windows() {
            cli_fatal((kc_english() ? "kontur self bench runs on Linux and macOS" : "kontur self bench — на Linux и macOS"))
        }
        count := kc_native_word(args, -1)
        option := count > 3 ? driver_arg(args, 3) : ""
        duration := count > 4 ? driver_arg(args, 4) : "5"
        if (count > 3 && option != "tasks" && option != "http") || count > (option == "http" ? 5 : 4) {
            cli_fatal("kontur self bench [tasks|http [seconds]]")
        }
        work := developer_work()
        defer kc_cli_remove_tree(work)
        b := Bench{root: tr_text(development_path(root, "bench")), work: tr_text(work), compiler: tr_text(kc_sh_fs(6, 0, 0)),
            out: package_child(work, "stdout"), errors: package_child(work, "stderr")}
        switch error in bench_suite(&b, &option, &duration) {
        case fail:
            cli_write("kontur self bench: {error}\n", true)
            return 1
        case ok:
            return 0
        }
    }
}
