when build.os != "web" {
    fun lab_bench_example(test: &LabCase, code: &string) -> LabExample {
        key := &test.key
        file := &test.source
        engine := sh_starts(key, "engine_") || sh_starts(key, "frame_")
        db := file == "bench/db/tasks/main.k"
        local := db || engine || key == "list_retain" || sh_starts(key, "rpc_") || sh_starts(key, "codec_")
        e := LabExample{section: file.clone(), title: file.clone(), code: code.clone(), source: file.clone(), anchor: file.clone(),
            kind: "run", origin: "bench", line: 1, availability: "native"}
        if engine {
            e.group = (kc_english() ? "Kontur engine" : "Движок Kontur").clone()
        } else if db {
            e.group = (kc_english() ? "Database and tasks" : "База данных и задачи").clone()
        } else if key == "rpc_game" {
            e.group = (kc_english() ? "Game, RPC and database" : "Игра, RPC и база данных").clone()
        } else if key == "list_retain" {
            e.group = (kc_english() ? "Kontur lists" : "Списки Kontur").clone()
        } else if key == "task_latency" {
            e.group = (kc_english() ? "Kontur task latency" : "Задержки задач Kontur").clone()
        } else if key == "http_routes" {
            e.group = (kc_english() ? "HTTP in Kontur and Go" : "HTTP в Kontur и Go").clone()
        } else if local {
            e.group = (kc_english() ? "Kontur RPC and JSON" : "Kontur: RPC и JSON").clone()
        } else if sh_starts(key, "goose_") {
            e.group = (kc_english() ? "Goose comparison" : "Сравнение с Goose").clone()
        } else if sh_starts(file, "bench/compare/") {
            e.group = (kc_english() ? "Rust and Zig comparison" : "Сравнение с Rust и Zig").clone()
        } else if sh_starts(key, "sc_") {
            e.group = (kc_english() ? "Scenario comparisons" : "Сравнение: сценарии").clone()
        } else {
            e.group = (kc_english() ? "Go and Odin benchmarks" : "Сравнение с Go и Odin (замеры)").clone()
        }
        if local || sh_starts(file, "bench/compare/") {
            e.requirements = (kc_english() ? "Native test from the Benchmarks tab." : "Нативный измеряемый тест из вкладки «Замеры».").clone()
        } else if key == "nbody" {
            e.requirements = (kc_english() ? "Requires a native compiler with math.h. xcc does not import headers." : "Нужен нативный компилятор с заголовком math.h; импорт заголовка не поддержан xcc.").clone()
        } else if sh_starts(key, "http") {
            e.requirements = (kc_english() ? "Requires a native HTTP server and bench/http/load.go. The sandbox has no std:net sockets." : "Нужен нативный HTTP-сервер; нагрузка — bench/http/load.go. Сокеты std:net недоступны в песочнице.").clone()
        } else if sh_starts(file, "bench/tasks/") || key == "spawn" || key == "pipeline" || key == "parsum" || key == "sc_tasks" {
            e.requirements = (kc_english() ? "Run the native task and thread benchmark in the Benchmarks tab. The browser uses a single stack." : "Нативный тест задач и потоков запускается во вкладке «Замеры». Одностековая браузерная среда не поддерживает нужное возобновление задач и обратное давление каналов.").clone()
        } else {
            e.availability = "web"
            e.requirements = (kc_english() ? "Full comparison workload from bench/." : "Программа сравнения с полным объёмом работы из bench/.").clone()
        }
        return e
    }

    struct LabSources {
        root: int
        files: map[string, int]
        texts: list[string]
        examples: map[string, int]
        output: string
    }

    fun lab_source(table: *LabSources, language, file: &string) -> int {
        index := table.files.get(file) or -1
        if index < 0 {
            index = table.texts.len
            path := sh_starts(file, "lang/") ? package_child(kc_path_parent(table.root), file) : development_path(table.root, file)
            table.texts.push(asset_text(path))
            table.files[file.clone()] = index
        }
        if language != "kontur" {
            table.output.push(", ")
        }
        table.output.push("\"{language}\": {{\"file\": ")
        table.output.push(jv_quote(file, false))
        lab_member(*table.output, "code", &table.texts[index])
        table.output.push("}}")
        return index
    }

    fun lab_peers(table: *LabSources, test: &LabCase) {
        if test.go.len != 0 {
            _ = lab_source(*table, "go", test.go)
        }
        if test.odin.len != 0 {
            _ = lab_source(*table, "odin", test.odin)
        }
        if sh_starts(test.key, "goose_") {
            _ = lab_source(*table, "goose", "bench/compare/goose/main.goose")
            return
        }
        prefix: string
        if sh_starts(test.key, "http") && test.key != "http_routes" {
            prefix = "bench/compare/http/server"
        } else if sh_starts(test.key, "simd_") || sh_starts(test.key, "general_") || sh_starts(test.key, "tcp_") {
            prefix = test.source[..test.source.len - 2].clone()
        } else {
            return
        }
        _ = lab_source(*table, "rust", "{prefix}.rs")
        _ = lab_source(*table, "zig", "{prefix}.zig")
    }

    fun lab_sources(root: int, catalog: *LabCatalog, cases: &list[LabCase]) -> string {
        table := LabSources{root: root}
        table.output.push("// made by kontur self lab: not to be edited\nvar KONTUR_SOURCES = {{")
        for i in 0..cases.len {
            test := &cases[i]
            if i != 0 {
                table.output.push(", ")
            }
            table.output.push(jv_quote(test.key, false))
            table.output.push(": {{")
            source := lab_source(*table, "kontur", test.source)
            lab_peers(*table, test)
            if test.note.len > 0 {
                lab_member(*table.output, "note", test.note)
            }
            table.output.push("}}")
            example := table.examples.get(test.source) or -1
            if example < 0 {
                example = catalog.examples.len
                lab_add(*catalog, lab_bench_example(test, &table.texts[source]))
                table.examples[test.source.clone()] = example
            }
            catalog.aliases.push(test.key.clone())
            catalog.targets.push(catalog.examples[example].key.clone())
        }
        table.output.push("}};\n")
        return table.output.take()
    }
}
