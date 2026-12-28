when build.os != "web" {
    struct BenchCpu {
        set, other: string
    }

    fun bench_field(text, name: &string) -> string {
        for line in sh_lines(text) {
            if sh_starts(&line, name) && line.len > name.len && line[name.len] == ':' {
                words := lex_words(line[name.len + 1..])
                if words.len > 0 {
                    return words[0].clone()
                }
            }
        }
        return ""
    }

    // Containers and taskset may expose a sparse subset, e.g. 2,4-6.
    fun bench_cpus() -> list[string] or string {
        status := bench_read(tc_native_text("/proc/self/status"))
        mask := bench_field(&status, "Cpus_allowed_list")
        cpus: list[string]
        for entry in library_split(&mask, ',') {
            dash := text_find(&entry, "-", 0)
            first := bench_integer(entry[..dash == -1 ? entry.len : dash])
            last := dash == -1 ? first : bench_integer(entry[dash + 1..])
            if first < 0 || last < first || last > 1048575 {
                return fail "неверная маска доступных процессоров {mask}"
            }
            for core in first..=last {
                cpus.push("{core}")
            }
        }
        if cpus.len < 4 {
            return fail "нужно 4 доступных ядра или больше, чтобы разделить сервер и нагрузку"
        }
        return ok cpus
    }

    fun bench_placement(cpus: &list[string], count: int) -> BenchCpu {
        result: BenchCpu
        for i in 0..cpus.len {
            if i < count {
                if i != 0 {
                    result.set.push(",")
                }
                result.set.push(&cpus[i])
            } else {
                if i != count {
                    result.other.push(",")
                }
                result.other.push(&cpus[i])
            }
        }
        return result
    }

    fun bench_ticks(child: int) -> int {
        text := bench_read(tc_native_text("/proc/{child}/stat"))
        // The executable name may contain whitespace and parentheses.
        end := text.len
        for end > 0 && text[end - 1] != ')' {
            end -= 1
        }
        if end == 0 {
            return -1
        }
        fields := lex_words(text[end..])
        if fields.len < 13 || fields[0] == "Z" {
            return -1
        }
        user := bench_integer(&fields[11])
        kernel := bench_integer(&fields[12])
        return user < 0 || kernel < 0 ? -1 : user + kernel
    }

    fun bench_server_stop(pid: int) {
        ignored := 0
        _ = bench_wait(pid, true, *ignored)
    }

    fun bench_ready(b: &Bench, pid: int) -> int or string {
        for _ in 0..200 {
            status := bench_read(b.out)
            if text_find(&status, "\n", 0) >= 0 {
                words := lex_words(&status)
                if words.len == 2 && words[0] == "ready" {
                    port := bench_integer(&words[1])
                    if port > 0 && port <= 65535 {
                        return ok port
                    }
                }
                break
            }
            if bench_ticks(pid) < 0 {
                break
            }
            kc_process_pause()
        }
        return fail "сервер не запустился: {bench_read(b.out)}{bench_read(b.errors)}"
    }

    fun bench_request(b: &Bench, cpu: &BenchCpu, duration, name, extra: &string, native: bool) -> void or string {
        exe := native ? "server_k" : "server_go"
        // Both servers bind 127.0.0.1:0. Wait for this child's actual port,
        // never probe or benchmark a different listener on a fixed port.
        pid := bench_start(b, {"taskset", "-c", cpu.set.clone(), "stdbuf", "-oL", "{b.work}/{exe}", "0"})
        if pid <= 0 {
            return fail "не удалось запустить {exe}"
        }
        defer bench_server_stop(pid)
        port := bench_ready(b, pid)?
        args: list[string] = {"taskset", "-c", cpu.other.clone(), "{b.work}/load", "-addr",
            "127.0.0.1:{port}", "-d", "{duration}s"}
        for word in lex_words(extra) {
            args.push(word.clone())
        }
        before := bench_ticks(pid)
        start := kc_ir_tick()
        run := cli_capture(host_args(&args))
        elapsed := kc_ir_tick() - start
        last := bench_ticks(pid)
        hz := kc_process_hz()
        if run.code != 0 {
            return fail "нагрузка завершилась с ошибкой: {run.errors}"
        }
        if before < 0 || last < before || hz <= 0 || elapsed <= 0.0 {
            return fail "нет статистики процесса {exe}: {bench_read(b.errors)}"
        }
        values := lex_words(&run.output)
        if values.len != 4 {
            return fail "неверный ответ нагрузки: {run.output}"
        }
        for v in &values {
            if bench_integer(v) < 0 {
                return fail "неверный ответ нагрузки: {run.output}"
            }
        }
        if values[0] == "0" && values[3] != "0" {
            return fail "{exe}: нет успешных запросов: {run.errors}"
        }
        status := bench_read(tc_native_text("/proc/{pid}/status"))
        rss := bench_integer(bench_field(&status, "VmRSS"))
        hwm := bench_integer(bench_field(&status, "VmHWM"))
        threads := bench_integer(bench_field(&status, "Threads"))
        if rss < 0 || hwm < 0 || threads <= 0 {
            return fail "нет статистики памяти процесса {exe}"
        }
        used := f64(last - before) / (f64(hz) * elapsed)
        label := native ? "Kontur" : "Go"
        title := native ? name.clone() : ""
        cli_write("| {title} | {label} | {values[0]} | {values[1]} мкс | {values[2]} мкс | {values[3]} | {used:.2} | {rss / 1024} МиБ | {hwm / 1024} МиБ | {threads} |\n")
        kc_cli_flush()
        return ok
    }

    fun bench_http(b: &Bench, duration: &string) -> void or string {
        if tr_text(kc_cli_host(true)) != "linux" {
            return fail "HTTP-тест использует Linux и /proc"
        }
        if bench_number(duration)? <= 0.0 {
            return fail "длительность должна быть положительной"
        }
        cpus := bench_cpus()?
        one := bench_placement(&cpus, 1)
        two := bench_placement(&cpus, 2)
        here := "{b.root}/http"
        bench_command({"go", "build", "-o", "{b.work}/load", "{here}/load.go"})?
        bench_command({"go", "build", "-o", "{b.work}/server_go", "{here}/server.go"})?
        bench_command({b.compiler.clone(), "build", "{here}/server.k", "-o", "{b.work}/server_k"})?
        cli_write("{duration} с на случай, сервер на {one.set} или {two.set}, нагрузка на остальных доступных ядрах\n\n")
        cli_write("| случай | | запросов/с | p50 | p99 | ошибок | ядер | память | пик | потоков |\n|---|---|---:|---:|---:|---:|---:|---:|---:|---:|\n")
        names: list[string] = {"50 соединений, у сервера 1 ядро", "50 соединений", "1000 соединений",
            "новое соединение на запрос (50)", "10 000 молчат + 50 работают"}
        args: list[string] = {"-c 50", "-c 50", "-c 1000", "-c 50 -close", "-c 50 -idle 10000"}
        for i in 0..names.len {
            for native in & {true, false} {
                if i == 0 {
                    bench_request(b, &one, duration, &names[i], &args[i], native)?
                } else {
                    bench_request(b, &two, duration, &names[i], &args[i], native)?
                }
            }
        }
        return ok
    }
}
