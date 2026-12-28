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
            e.group = "Движок Kontur"
        } else if db {
            e.group = "База данных и задачи"
        } else if key == "rpc_game" {
            e.group = "Игра, RPC и база данных"
        } else if key == "list_retain" {
            e.group = "Списки Kontur"
        } else if key == "task_latency" {
            e.group = "Задержки задач Kontur"
        } else if key == "http_routes" {
            e.group = "HTTP в Kontur и Go"
        } else if local {
            e.group = "Kontur: RPC и JSON"
        } else if sh_starts(key, "goose_") {
            e.group = "Сравнение с Goose"
        } else if sh_starts(file, "bench/compare/") {
            e.group = "Сравнение с Rust и Zig"
        } else if sh_starts(key, "sc_") {
            e.group = "Сравнение: сценарии"
        } else {
            e.group = "Сравнение с Go и Odin (замеры)"
        }
        if local || sh_starts(file, "bench/compare/") {
            e.requirements = "Нативный измеряемый тест из вкладки «Замеры»."
        } else if key == "nbody" {
            e.requirements = "Нужен нативный компилятор с заголовком math.h; импорт заголовка не поддержан xcc."
        } else if sh_starts(key, "http") {
            e.requirements = "Нужен нативный HTTP-сервер; нагрузка — bench/http/load.go. Сокеты std:net недоступны в песочнице."
        } else if sh_starts(file, "bench/tasks/") || key == "spawn" || key == "pipeline" || key == "parsum" || key == "sc_tasks" {
            e.requirements = "Нативный тест задач и потоков запускается во вкладке «Замеры». Одностековая браузерная среда не поддерживает нужное возобновление задач и обратное давление каналов."
        } else {
            e.availability = "web"
            e.requirements = "Программа сравнения с полным объёмом работы из bench/."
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
