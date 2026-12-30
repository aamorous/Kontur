when build.os != "web" {
    struct LabCase {
        key, source, go, odin, note: string
    }

    struct LabFamily {
        name: string
        cases: list[string]
    }

    fun lab_task_names() -> list[string] = {"spawn_done", "pingpong", "ring", "collect", "wait", "sleepers"}

    fun lab_programs() -> list[string] = {"spawn", "pipeline", "parsum", "fib", "nbody", "sort", "sieve", "words", "particles"}

    fun lab_scenes() -> list[string] = {"data", "tasks", "world", "text", "json"}

    fun lab_engine_file() -> string = "lang/dev/graphics/bench/loops/main.k"

    fun lab_families() -> list[LabFamily] {
        return {
            {
                name: "simd", cases: {"aos", "soa", "soa_columns", "aosoa8", "aosoa16", "mat4", "sqrt4"}
            },
            {
                name: "general", cases: {"sort", "map", "dense", "text"}
            },
            {
                name: "tcp", cases: {"rtt", "rtt_tasks", "bulk", "bulk_stream"}
            },
            {
                name: "goose", cases: {"scan", "grow", "nested"}
            },
            {
                name: "rpc", cases: {"64", "4096", "65536"}
            },
            {
                name: "codec", cases: {"numeric"}
            }
        }
    }

    fun lab_cases() -> list[LabCase] {
        items: list[LabCase]
        for task_name in lab_task_names() {
            items.push({key: task_name.clone(), source: "bench/tasks/{task_name}.k", go: "bench/tasks/tasks.go",
                note: (kc_english() ? "Go: run go run tasks.go {task_name} from bench/tasks" : "Go: из bench/tasks выполнить go run tasks.go {task_name}").clone()})
        }
        for name in lab_programs() {
            items.push({key: name.clone(), source: "bench/{name}.k", go: "bench/{name}.go", odin: "bench/{name}.odin"})
        }
        for scene in lab_scenes() {
            items.push({key: "sc_{scene}", source: "bench/scenes/{scene}.k", go: "bench/scenes/{scene}.go", odin: "bench/scenes/{scene}.odin"})
        }
        for family in lab_families() {
            for name in &family.cases {
                entry := LabCase{key: "{family.name}_{name}", source: "bench/compare/{family.name}/main.k"}
                if family.name == "tcp" {
                    entry.go = "bench/compare/tcp/main.go"
                }
                if family.name == "codec" {
                    entry.source = "bench/codec/main.k"
                    entry.note = (kc_english() ? "Pass lab 1 or lab 3. Read and write without the network. Times are nanoseconds per message." : "Аргументы lab 1 или lab 3. Запись и чтение без сети, время на сообщение в наносекундах.").clone()
                } else if family.name == "rpc" {
                    entry.note = (kc_english() ? "Five Kontur modes. Pass all {name}. Times are in nanoseconds." : "Пять режимов Kontur. Аргументы all {name}. Время указано в наносекундах.").clone()
                } else {
                    entry.note = (kc_english() ? "Pass {name} as the first argument." : "Сценарий {name} передаётся первым аргументом.").clone()
                }
                items.push(entry)
            }
        }
        items.push({key: "db_memory", source: "bench/db/lab/main.k",
            note: (kc_english() ? "Run memory. In-memory std:db with every row checked." : "Запуск memory. std:db без файла. Проверяется каждая строка.")})
        items.push({key: "db_disk", source: "bench/db/lab/main.k",
            note: (kc_english() ? "Run disk. Synchronized writes and verification after reopening without a cache." : "Запуск disk. Файл с синхронизацией записи и проверкой после открытия без кэша.")})
        items.push({key: "db_tasks", source: "bench/db/tasks/main.k",
            note: (kc_english() ? "Run db_tasks 3. One or four tasks distribute players across one or four independent in-memory stores." : "Запуск db_tasks 3. Одна или четыре задачи. Игроки распределены по одной или четырём независимым базам в памяти.")})
        items.push({key: "db_pipe", source: "bench/db/tasks/main.k",
            note: (kc_english() ? "Run db_pipe 3. Each move gets a separate reply. Measure latency per group of 1 or 32 TCP requests." : "Запуск db_pipe 3. Отдельный ответ на каждый ход. Задержка за группу из 1 или 32 запросов по TCP.")})
        items.push({key: "db_compute", source: "bench/db/tasks/main.k",
            note: (kc_english() ? "Run db_compute 3 with one shared store. Each turn performs 1024 steps in update or on a row copy in try_update." : "Запуск db_compute 3. Одна общая база. На ход 1 024 шага внутри update или на копии строки в try_update.")})
        items.push({key: "list_retain", source: "bench/lists/retain.k",
            note: (kc_english() ? "Run lab 1 or lab 3. Sort a million numbers from identical inputs and verify the order after each pass." : "Запуск lab 1 или lab 3. Миллион чисел, одинаковый вход и проверка порядка после каждого прохода.")})
        items.push({key: "rpc_game", source: "bench/game/main.k",
            note: (kc_english() ? "Beacon. Run lab 1 or lab 3. The client and server communicate over TCP. The server validates moves and writes the result to std:db." : "Игра «Маяк». Запуск lab 1 или lab 3. Клиент и сервер соединены по TCP. Сервер проверяет ходы и записывает результат в std:db.")})
        items.push({key: "task_latency", source: "bench/tasks/latency.k",
            note: (kc_english() ? "Run lab 1 or lab 3. Percentiles for launch, transfer and timer delay." : "Запуск lab 1 или lab 3. Перцентили запуска, передачи и опоздания таймера.")})
        for name in & {"engine_sprites", "engine_particles", "engine_physics", "engine_labels", "engine_flow"} {
            items.push({key: name.clone(), source: lab_engine_file(),
                note: (kc_english() ? "Run {name} 1 or {name} 3. CPU time without a window or GPU." : "Запуск {name} 1 или {name} 3. Время работы CPU без окна и видеокарты.").clone()})
        }
        for name in & {"frame_geometry", "frame_cover"} {
            items.push({key: name.clone(), source: "lang/dev/graphics/bench/frames/main.k",
                note: (kc_english() ? "Run {name} 1 or {name} 3. Compare pairs of GLES 3 frames, waiting for the GPU and verifying pixels." : "Запуск {name} 1 или {name} 3. Парные кадры на GLES 3 с ожиданием завершения GPU и сверкой пикселей.").clone()})
        }
        for name in & {"http50", "http1000", "httpnew", "http_routes"} {
            items.push({key: name.clone(), source: name == "http_routes" ? "bench/http/routes.k" : "bench/http/server.k", go: "bench/http/server.go",
                note: (kc_english() ? "Use bench/http/load.go to send GET requests and await replies. The measurements cover the server." : "Нагрузка — bench/http/load.go (Go): клиенты шлют GET и ждут ответ; меряется сервер.")})
        }
        return items
    }
}
