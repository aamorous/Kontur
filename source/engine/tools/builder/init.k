package builder

import "std:embed"
import "std:fmt"
import "std:os"
import "std:strings"

fun builder_english() -> bool = env("KONTUR_LANG") != "ru"

// The same template is checked with the compiler and embedded in the full CLI.
// No checkout, SDK extraction, project hook or renderer is needed to create it.
fun engine_starter() -> string = embed.file("template/main.k").clone()

fun create_starter(folder: &string) -> void or string {
    if kind(folder) == 1 {
        if builder_english() {
            return fail "{folder} is a file. Choose a directory for your project"
        }
        return fail "{folder} — файл. Укажите папку для нового проекта"
    }
    for name in &list[string] {
        "main.k", "scripts/main.k", "project.manifest"
    } {
        path := os.path_join(folder, name)
        if kind(&path) != 0 || is_link(&path) {
            if builder_english() {
                return fail "{path} already exists. Preview the template with kontur init --engine --print"
            }
            return fail "{path} уже существует. Посмотреть шаблон можно через kontur init --engine --print"
        }
    }
    mkdir(folder)?
    target := os.path_join(folder, "main.k")
    // Another process may have created the entry after the check above.
    return os.write_atomic(&target, engine_starter(), replace_existing: false)
}

fun init_command(args: &list[string]) -> void or string {
    init_usage := builder_english() ? "kontur init --engine [DIR] | kontur init --engine --print" : "kontur init --engine [папка] | kontur init --engine --print"
    engine, preview: bool
    folder: string
    for i in 2..args.len {
        arg := &args[i]
        if arg == "--help" || arg == "-h" {
            fmt.println(init_usage)
            fmt.println((builder_english() ? "Create main.k with engine settings in the given directory or the current directory." : "Создать main.k с настройками движка. По умолчанию используется текущая папка."))
            fmt.println((builder_english() ? "Use --print to preview the template without writing files." : "--print выводит шаблон без записи файлов."))
            return ok
        }
        if arg == "--engine" && !engine {
            engine = true
        } else if arg == "--print" && !preview {
            preview = true
        } else if arg.len > 0 && !strings.starts(arg, "-") && folder.len == 0 {
            folder = arg.clone()
        } else {
            return fail init_usage.clone()
        }
    }
    if !engine || (preview && folder.len > 0) {
        return fail init_usage.clone()
    }
    if preview {
        fmt.print(engine_starter())
        return ok
    }
    if folder.len == 0 {
        folder = "."
    }
    create_starter(&folder)?
    fmt.println((builder_english() ? "Created {os.path_join(&folder, "main.k")}" : "Создан {os.path_join(&folder, "main.k")}"))
    fmt.println((builder_english() ? "Open the project directory and run kontur run ." : "Для запуска откройте папку проекта и выполните kontur run ."))
    return ok
}
