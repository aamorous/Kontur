when build.os != "web" {
    struct TaskMeasure {
        best, elapsed, prepare, exchange: f64
        peak: int
        answer: string
        phased: bool
    }

    fun bench_task(b: &Bench, name: &string, words: &list[string]) -> TaskMeasure or string {
        summary: TaskMeasure
        for i in 0..3 {
            run := bench_run(b, words)?
            fields := lex_words(&run.output)
            if (fields.len != 3 && fields.len != 5) || fields[0] != name {
                return fail "{words[0]}: неверный вывод: {run.output}"
            }
            phased := fields.len == 5
            if i > 0 && (fields[2] != summary.answer || summary.phased != phased) {
                return fail "{name}: другой результат при повторном запуске: {run.output}"
            }
            t := bench_number(&fields[1])?
            prepare, exchange: f64
            if phased {
                if !sh_starts(&fields[3], "prepare=") || !sh_starts(&fields[4], "exchange=") {
                    return fail "{name}: неверное время этапов: {run.output}"
                }
                prepare = bench_number(fields[3][8..])?
                exchange = bench_number(fields[4][9..])?
            }
            if run.peak > summary.peak {
                summary.peak = run.peak
            }
            if i == 0 || t < summary.best {
                summary.best = t
                summary.answer = fields[2].clone()
                summary.elapsed = run.elapsed
                summary.prepare = prepare
                summary.exchange = exchange
                summary.phased = phased
            }
        }
        return ok summary
    }

    fun bench_tasks(b: &Bench) -> void or string {
        go := "{b.work}/tasks_go"
        bench_command({"go", "build", "-o", go.clone(), "{b.root}/tasks/tasks.go"})?
        cli_write("| программа | тест, Kontur / Go | подготовка, Kontur / Go | обмен, Kontur / Go | весь процесс, Kontur / Go | пик памяти, Kontur / Go |\n|---|---:|---:|---:|---:|---:|\n")
        for name in & {"spawn_done", "pingpong", "ring", "collect", "wait", "sleepers"} {
            binary := "{b.work}/{name}"
            bench_command({b.compiler.clone(), "build", "{b.root}/tasks/{name}.k", "-o", binary.clone()})?
            k := bench_task(b, name, {binary.take()})?
            g := bench_task(b, name, {go.clone(), name.clone()})?
            if k.answer != g.answer || k.phased != g.phased {
                return fail "{name}: разные результаты: {k.answer} / {g.answer}"
            }
            line := "| {name} | {k.best:.3} / {g.best:.3} с |"
            if k.phased {
                line.push(" {k.prepare:.3} / {g.prepare:.3} с | {k.exchange:.3} / {g.exchange:.3} с |")
            } else {
                line.push(" — | — |")
            }
            line.push(" {k.elapsed:.3} / {g.elapsed:.3} с | {k.peak / 1024} / {g.peak / 1024} МиБ |\n")
            cli_write(&line)
            kc_cli_flush()
        }
        return ok
    }
}
