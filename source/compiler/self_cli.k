@safe extern fun kc_self_origin() -> int

@safe extern fun kc_self_print(data: int, skip_line: bool) -> bool

fun self_root_if_present() -> int {
    env := kc_path_environment(tc_native_text("KONTUR_ROOT"))
    if tr_text(env).len != 0 && kc_path_kind(package_child(env, "kontur.c")) == 1 {
        return kc_path_full(env)
    }
    folder := kc_path_parent(kc_sh_fs(6, 0, 0))
    if kc_path_kind(package_child(folder, "kontur.c")) == 1 {
        return kc_path_full(folder)
    }
    original := kc_path_parent(kc_path_full(kc_self_origin()))
    if kc_path_kind(package_child(original, "kontur.c")) == 1 {
        return original
    }
    return 0
}

export fun kc_self_root() -> int {
    root := self_root_if_present()
    if root != 0 {
        return root
    }
    folder := kc_path_parent(kc_sh_fs(6, 0, 0))
    cli_fatal((kc_english() ? "kontur.c not found in KONTUR_ROOT or next to the compiler ({tr_text(folder)}). kontur self requires the compiler source" : "нет kontur.c: ни в KONTUR_ROOT, ни рядом с компилятором ({tr_text(folder)}) — kontur self работает с исходниками языка"))
    return 0
}

fun self_usage() -> int {
    cli_write((kc_english() ? "kontur self — compiler development\n" : "kontur self — работа над компилятором\n"), true)
    cli_write((kc_english() ? "  kontur self pack [--check] [--minimal]   generate kontur.c from source/ or check it without writing\n" : "  kontur self pack [--check] [--minimal]   собрать kontur.c из source/ или сверить без записи\n"), true)
    cli_write((kc_english() ? "  kontur self build [--minimal [--with-tcc] | --with-web] [--check] [--debug] [-o program]   build the compiler and optionally compare generated C\n" : "  kontur self build [--minimal [--with-tcc] | --with-web] [--check] [--debug] [-o программа]   собрать компилятор на Kontur, сверить повторную генерацию C\n"), true)
    cli_write((kc_english() ? "    --with-tcc   fetch verified TinyCC sources and embed the compiler for Linux x86-64\n" : "    --with-tcc   скачать и проверить исходники TinyCC, встроить компилятор для Linux x86-64\n"), true)
    cli_write((kc_english() ? "  kontur self engine DIR     extract engine sources and shaders to a new directory\n" : "  kontur self engine ПАПКА    извлечь исходники движка и шейдеры в новую папку\n"), true)
    cli_write((kc_english() ? "  kontur self stage          show the language of this compiler stage\n" : "  kontur self stage          язык текущей ступени компилятора\n"), true)
    cli_write((kc_english() ? "  kontur self seed [--check|--write]   verify or update the bootstrap section in kontur.c\n" : "  kontur self seed [--check|--write]   сверить или обновить загрузочную секцию kontur.c\n"), true)
    cli_write((kc_english() ? "  kontur self source         print the Kontur source at the start of kontur.c\n" : "  kontur self source         исходник на Kontur из начала kontur.c\n"), true)
    cli_write((kc_english() ? "  kontur self fmt [--check]  format or check the Kontur source in kontur.c\n" : "  kontur self fmt [--check]  форматировать или проверить исходник на Kontur в kontur.c\n"), true)
    cli_write((kc_english() ? "  kontur self c              translate the compiler source to C\n" : "  kontur self c              C, полученный из этого исходника\n"), true)
    cli_write((kc_english() ? "  kontur self toc            refresh contents and section numbers in kontur.c\n" : "  kontur self toc            оглавление kontur.c и номера разделов (после правок kontur.c)\n"), true)
    cli_write((kc_english() ? "  kontur self file NAME      print a bundled file, e.g. std/math.k\n" : "  kontur self file ИМЯ       вывести встроенный файл, например std/math.k\n"), true)
    cli_write((kc_english() ? "  kontur self files out.h    embed the runtime and standard library in a C header\n" : "  kontur self files out.h    рантайм и std строкой C (компилятор для песочницы, без файлов)\n"), true)
    cli_write((kc_english() ? "  kontur self same-c         check C output across bootstrap compilers (GCC, Clang, TCC)\n" : "  kontur self same-c         тот же C от компилятора, чем бы он ни был собран (gcc, clang, tcc …)\n"), true)
    cli_write((kc_english() ? "  kontur self check-c        analyze generated C with GCC and Clang MemorySanitizer\n" : "  kontur self check-c        сделанный C — анализатором gcc и MemorySanitizer clang\n"), true)
    cli_write((kc_english() ? "  kontur self web [-o DIR] [--single] [--xz]   export a compact browser compiler without the engine\n" : "  kontur self web [-o папка] [--single] [--xz]   компактный компилятор для браузера без движка\n"), true)
    cli_write((kc_english() ? "  kontur self web --refresh  rebuild docs/kontur-web.js from source with XCC\n" : "  kontur self web --refresh   пересобрать docs/kontur-web.js из исходников через XCC\n"), true)
    cli_write((kc_english() ? "  kontur self docs           build docs/index.html from docs/guide and check examples\n" : "  kontur self docs           главы docs/guide → docs/index.html, каждый пример собран и запущен\n"), true)
    cli_write((kc_english() ? "  kontur self bench          compare Kontur, Odin and Go (lang/dev/bench)\n" : "  kontur self bench          замеры: Kontur, Odin и Go (lang/dev/bench) — время, сборка, память, размер\n"), true)
    cli_write((kc_english() ? "  kontur self bench tasks    compare Kontur tasks and Go goroutines (bench/tasks)\n" : "  kontur self bench tasks    задачи Kontur и горутины Go (bench/tasks)\n"), true)
    cli_write((kc_english() ? "  kontur self bench http [s] compare Kontur HTTP and Go net/http (bench/http, Linux, 4 cores)\n" : "  kontur self bench http [с] HTTP-сервер Kontur и net/http Go (bench/http; Linux, 4 ядра)\n"), true)
    cli_write((kc_english() ? "  kontur self lab [out.apk|out.apk.xz]  build Kontur Lab benchmarks and mobile sandbox\n" : "  kontur self lab [out.apk|out.apk.xz]  Kontur Lab: замеры на телефоне и песочница\n"), true)
    cli_write((kc_english() ? "    KONTUR_LAB_REFERENCE=/path/to/kontur  compare two compilers on identical sources\n" : "    KONTUR_LAB_REFERENCE=/путь/к/kontur  сравнить две версии на одних исходниках\n"), true)
    cli_write((kc_english() ? "  kontur self lab-assets DIR  prepare examples, benchmark sources, theme and syntax highlighting for the APK\n" : "  kontur self lab-assets п   только страницы для APK: примеры, код тестов, тема, подсветка\n"), true)
    return 2
}

fun self_file(name: int) -> int {
    data := 0
    when build.os != "web" {
        if sh_starts(tr_text(name), "compiler/") {
            source := kc_self_source(package_child(kc_self_root(), "kontur.c"), false)
            unsafe {
                data = compiler_section(string(ptr[u8](source)), tr_text(name))
            }
            if data == 0 {
                cli_fatal((kc_english() ? "embedded file not found: {tr_text(name)}" : "нет встроенного файла {tr_text(name)}"))
            }
            return kc_self_print(data, false) ? 0 : 1
        }
    }
    data = kc_bundled_file(name)
    if data == 0 {
        cli_fatal((kc_english() ? "embedded file not found: {tr_text(name)}" : "нет встроенного файла {tr_text(name)}"))
    }
    return kc_self_print(data, false) ? 0 : 1
}

when build.os != "web" {
    @safe extern fun kc_self_bootstrap() -> bool
}

fun cli_self(args: int) -> int {
    count := kc_native_word(args, -1)
    what := count > 2 ? driver_arg(args, 2) : ""
    option := count > 3 ? kc_native_word(args, 3) : 0
    if what == "file" {
        if count != 4 {
            cli_fatal((kc_english() ? "kontur self file NAME" : "kontur self file ИМЯ"))
        }
        return self_file(option)
    }
    when build.os != "web" {
        switch what {
        case "pack":
            return self_pack(args)
        case "stage":
            cli_write(kc_self_bootstrap() ? "c-bootstrap\n" : "kontur\n")
            return 0
        case "fmt":
            check := count == 4 && tr_text(option) == "--check"
            if count != 3 && !check {
                cli_fatal("kontur self fmt [--check]")
            }
            return kc_self_edit(kc_self_root(), false, check)
        case "seed":
            write := count == 4 && tr_text(option) == "--write"
            if count != 3 && !write && !(count == 4 && tr_text(option) == "--check") {
                cli_fatal("kontur self seed [--check|--write]")
            }
            return kc_self_edit(kc_self_root(), true, write)
        case "verify-ir":
            if count == 3 {
                return self_verify_ir()
            }
        case "build":
            return kc_self_build(kc_self_root(), args, 3)
        case "project-c":
            if count == 4 && !kc_self_language_only() {
                return kc_self_print(kc_export_source(option, false, false, false), false) ? 0 : 1
            }
        case "source", "c":
            if count != 3 && !(what == "c" && count == 4 && tr_text(option) == "--debug") {
                tail := what == "c" ? " [--debug]" : ""
                cli_fatal("kontur self {what}{tail}")
            }
            code := kc_self_source(package_child(kc_self_root(), "kontur.c"), what == "c")
            return kc_self_print(code, what == "source") ? 0 : 1
        case "toc":
            path := package_child(kc_self_root(), "kontur.c")
            message := self_toc(path) ? (kc_english() ? "updated contents and section headings" : "оглавление и заголовки обновлены") : (kc_english() ? "already up to date" : "уже как надо")
            cli_write("{tr_text(path)}: {message}\n")
            return 0
        case "same-c":
            return self_same_c(kc_self_root()) ? 0 : 1
        case "check-c":
            return self_check_c(kc_self_root()) ? 0 : 1
        case "docs":
            return self_docs(kc_self_root()) ? 0 : 1
        case "web":
            return self_web(self_root_if_present(), args)
        case "lab":
            return self_lab(kc_self_root(), option) ? 0 : 1
        case "lab-assets":
            if option == 0 {
                cli_fatal((kc_english() ? "kontur self lab-assets DIR" : "kontur self lab-assets папка"))
            }
            self_assets(kc_self_root(), option)
            return 0
        case "bench":
            return self_bench(kc_self_root(), args)
        }
    }
    switch what {
    case "files":
        if option == 0 {
            cli_fatal("kontur self files out.h")
        }
        if kc_sh_fs(9, option, kc_self_files(package_child(kc_self_root(), "kontur.c"))) == 0 {
            cli_fatal((kc_english() ? "cannot write {tr_text(option)}" : "не записать {tr_text(option)}"))
        }
        return 0
    }
    return self_usage()
}

