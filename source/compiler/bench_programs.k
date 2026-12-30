when build.os != "web" {
    struct BenchProgram {
        name: string
        runs: list[BenchSample]
        build, quick: list[f64]
        size, stripped: list[int]
    }

    fun bench_program(b: &Bench, name: &string) -> BenchProgram or string {
        row := BenchProgram{name: name.clone()}
        src := "{b.root}/{name}"
        base := "{b.work}/{name}"
        k := "{base}_kontur"
        odin := "{base}_odin"
        go := "{base}_go"
        row.build.push(bench_build({b.compiler.clone(), "build", "{src}.k", "-o", k.clone()})?)
        row.build.push(bench_build({"odin", "build", "{src}.odin", "-file", "-o:speed", "-out:{odin}"})?)
        folder := tc_native_text("{base}_src")
        kc_sh_fs(8, folder, 0)
        text := bench_read(tc_native_text("{src}.go"))
        if text.len == 0 {
            return fail (kc_english() ? "missing {src}.go" : "нет {src}.go").clone()
        }
        row.build.push(bench_build({"go", "build", "-o", go.clone(), "main.go"}, folder, &text)?)
        row.quick.push(bench_build({b.compiler.clone(), "build", "{src}.k", "--dev", "-o", "{k}_dev"})?)
        row.quick.push(bench_build({"odin", "build", "{src}.odin", "-file", "-o:none", "-debug", "-out:{odin}_dev"})?)
        row.quick.push(row.build[2])
        answer: string
        for exe in & {k.take(), odin.take(), go.take()} {
            best: BenchSample
            for i in 0..5 {
                run := bench_run(b, {exe.clone()})?
                if answer.len == 0 {
                    answer = run.output.clone()
                } else if answer != run.output {
                    return fail (kc_english() ? "{name}: output mismatch: {answer} / {run.output}" : "{name}: выводы разные: {answer} / {run.output}").clone()
                }
                if i == 0 || run.elapsed < best.elapsed {
                    best.elapsed = run.elapsed
                }
                if run.peak > best.peak {
                    best.peak = run.peak
                }
            }
            row.runs.push(best.take())
            slim := "{exe}.s"
            bench_command({"cp", exe.clone(), slim.clone()})?
            bench_command({"strip", slim.clone()})?
            row.size.push(kc_info_size(tc_native_text(exe)))
            row.stripped.push(kc_info_size(tc_native_text(&slim)))
        }
        return ok row
    }

    fun bench_programs(b: &Bench) -> void or string {
        rows: list[BenchProgram]
        for name in & {"fib", "nbody", "sort", "sieve", "words", "particles", "spawn", "pingpong", "pipeline", "parsum"} {
            rows.push(bench_program(b, name)?)
            cli_write((kc_english() ? "finished {name}\n" : "готово: {name}\n"), true)
        }
        titles: list[string] = { (kc_english() ? "Run time (best of 5)" : "Время работы (лучшее из 5)"), (kc_english() ? "Release build" : "Сборка для выпуска"), (kc_english() ? "Quick build" : "Быстрая сборка"),
            (kc_english() ? "Executable size (original / stripped)" : "Размер программы (как есть / после strip)"), (kc_english() ? "Peak memory" : "Память (пик)")}
        for table in 0..titles.len {
            header := table == 2 ? "Kontur --dev (Clang) | Odin -o:none -debug" : "Kontur (Clang) | Odin -o:speed"
            cli_write((kc_english() ? "\n### {titles[table]}\n\n| Program | {header} | Go |\n|---|---:|---:|---:|\n" : "\n### {titles[table]}\n\n| программа | {header} | Go |\n|---|---:|---:|---:|\n"))
            for row in &rows {
                line := "| {row.name} |"
                for i in 0..row.runs.len {
                    switch table {
                    case 0:
                        line.push((kc_english() ? " {row.runs[i].elapsed:.2} s |" : " {row.runs[i].elapsed:.2} с |"))
                    case 1:
                        line.push((kc_english() ? " {row.build[i] * 1000.0:.0} ms |" : " {row.build[i] * 1000.0:.0} мс |"))
                    case 2:
                        line.push((kc_english() ? " {row.quick[i] * 1000.0:.0} ms |" : " {row.quick[i] * 1000.0:.0} мс |"))
                    case 3:
                        line.push((kc_english() ? " {f64(row.size[i]) / 1024.0:.1} KiB / {f64(row.stripped[i]) / 1024.0:.1} KiB |" : " {f64(row.size[i]) / 1024.0:.1} КиБ / {f64(row.stripped[i]) / 1024.0:.1} КиБ |"))
                    case 4:
                        line.push((kc_english() ? " {f64(row.runs[i].peak) / 1024.0:.1} MiB |" : " {f64(row.runs[i].peak) / 1024.0:.1} МиБ |"))
                    }
                }
                cli_write("{line}\n")
            }
        }
        return ok
    }
}
