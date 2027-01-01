@safe extern fun kc_info_self() -> int

@safe extern fun kc_info_stamp(text: int) -> int

@safe extern fun kc_info_origin() -> int

@safe extern fun kc_info_built_by() -> int

@safe extern fun kc_info_cpus() -> int

@safe extern fun kc_info_target(os, arch: int)

@safe extern fun kc_info_size(path: int) -> int

@safe extern fun kc_info_program(file: int) -> int

fun info_pad(value: &string, width: int) -> string {
    result := value.clone()
    for result.len < width {
        result.push(" ")
    }
    return result
}

fun info_line_count(text: &string) -> int {
    count := 0
    for i in 0..text.len {
        if text[i] == '\n' {
            count += 1
        }
    }
    return count
}

fun info_lines(raw: int) -> int {
    if raw == 0 {
        return 0
    }
    unsafe {
        return info_line_count(string(ptr[u8](raw)))
    }
}

fun info_version(cc: int) -> string {
    when build.os != "web" {
        cmd := kc_native_words(cc)
        if kc_native_word(cmd, -1) == 0 {
            kc_cli_release(cmd)
            return ""
        }
        cli_word(cmd, "--version")
        result := cli_capture(cmd)
        if result.code >= 0 {
            if result.output.len > 0 {
                return info_first(&result.output)
            }
            return info_first(&result.errors)
        }
    }
    return ""
}

fun info_first(text: &string) -> string {
    end := 0
    for end < text.len && text[end] != '\n' {
        end += 1
    }
    return sh_trim(text[..end])
}

fun info_on_path(name: &string) -> bool {
    when build.os != "web" {
        return kc_host_program(tc_native_text(name), false)
    }
    return false
}

fun info_runner(os, arch, host: &string) -> string {
    if os == "linux" && host == "linux" {
        return info_on_path(arch == "arm64" ? "qemu-aarch64" : "qemu-x86_64") ? (kc_english() ? "tests via qemu" : "тесты — qemu") : (kc_english() ? "tests need qemu-user" : "тестам нужен qemu-user")
    }
    if os == "windows" && host != "windows" {
        return info_on_path("wine") ? (kc_english() ? "tests via wine" : "тесты — wine") : (kc_english() ? "tests need wine" : "тестам нужен wine")
    }
    if os == "web" {
        return info_on_path("node") ? (kc_english() ? "tests via node" : "тесты — node") : (kc_english() ? "tests need node" : "тестам нужен node")
    }
    return ""
}

fun info_cross(os, arch, host, machine: &string) {
    if os == host && arch == machine {
        return
    }
    kc_info_target(tc_native_text(os), tc_native_text(arch))
    compiler := cc_cross()
    platform := "{info_pad(os, 8)} {info_pad(arch, 7)}"
    if compiler == 0 {
        cli_write((kc_english() ? "  {platform} unavailable — {cc_hint(cc_kind(tc_text(13, 0)))}\n" : "  {platform} нет — {cc_hint(cc_kind(tc_text(13, 0)))}\n"))
        return
    }
    runner := info_runner(os, arch, host)
    suffix := runner.len == 0 ? "" : " · {runner}"
    cli_write("  {platform} {tr_text(compiler)}{suffix}\n")
}

// Metadata is sufficient, even if the cache contains large binaries.
fun info_cache() {
    root := kc_sh_fs(7, 0, 0)
    entries := kc_directory(root)
    files, bytes: int
    if entries != 0 {
        for i in 0..kc_directory_length(entries) {
            if kc_directory_entry(entries, i, true) != 0 {
                continue
            }
            size := kc_info_size(kc_path_join(root, kc_directory_entry(entries, i, false)))
            if size >= 0 {
                files += 1
                bytes += size
            }
        }
        kc_directory_close(entries)
    }
    detail := files > 0 ? (kc_english() ? "{files} files, {bytes / 1024} KB" : "файлов {files}, {bytes / 1024} КБ") : (kc_english() ? "empty" : "пуст")
    cli_write((kc_english() ? "Cache: {tr_text(root)} — {detail}\n" : "Кэш: {tr_text(root)} — {detail}\n"))
}

fun info_environment() {
    names: list[string] = {
        "KONTUR_CC", "CC", "KONTUR_ROOT", "KONTUR_CACHE", "KONTUR_NO_CACHE",
        "KONTUR_CACHE_INFO", "KONTUR_NOGIVE", "ANDROID_NDK_HOME", "ANDROID_HOME", "EMSDK"
    }
    selected: string
    for name in &names {
        value := cli_env(name)
        if value.len > 0 {
            if selected.len != 0 {
                selected.push(" ")
            }
            selected.push("{name}={value}")
        }
    }
    if selected.len == 0 {
        selected.push((kc_english() ? "unset" : "не заданы"))
    }
    cli_write((kc_english() ? "Environment: {selected}\n" : "Переменные: {selected}\n"))
}

fun info_package(owner: int) {
    standard := kc_sp_package(owner, 0) != 0
    binding := kc_sp_package(owner, 1) != 0
    root := kc_sp_package(owner, 2) != 0
    kind := standard ? "std" : binding ? (kc_english() ? "from C header" : "из заголовка C") : root ? (kc_english() ? "user-defined" : "своя") : (kc_english() ? "package" : "пакет")
    label := root ? "(main)" : tc_text(10, owner)
    size: string
    if !standard && !binding {
        count := kc_sp_count(1, owner)
        lines := 0
        for i in 0..count {
            lines += info_lines(kc_source_info(kc_sp_item(1, owner, i), 1))
        }
        size.push((kc_english() ? ", {lines} lines" : ", строк {lines}"))
        if count > 1 {
            size.push((kc_english() ? " in {count} files" : " в {count} файлах"))
        }
    }
    cli_write("  {info_pad(&label, 14)} {kind}{size}\n")
    for i in 0..2 {
        group := i == 0 ? kc_cc_header_group(owner, false) : kc_cc_files(owner)
        for j in 0..kc_native_word(group, -1) {
            cli_write("    C: {driver_arg(group, j)}\n")
        }
    }
}

// Read only the feature prologue. Splitting the entire generated program
// into individual lines used to retain a second copy of the generated C.
fun info_runtime(code: &string) -> string {
    result: string
    first := 0
    for first < code.len && code[first] != '\n' {
        first += 1
    }
    first += 1
    for first < code.len && sh_starts(code[first..], "#define K_") {
        first += 10
        end := first
        for end < code.len && !sh_space(code[end]) {
            end += 1
        }
        if result.len != 0 {
            result.push(" ")
        }
        result.push(code[first..end])
        for end < code.len && code[end] != '\n' {
            end += 1
        }
        first = end + 1
    }
    if result.len == 0 {
        result.push((kc_english() ? "core only" : "только основа"))
    }
    return result
}

fun info_tinycc() -> bool {
    when build.os != "web" {
        return tinycc_active
    } else {
        return false
    }
}

fun info_program(file: int, code: &string) {
    cli_write((kc_english() ? "\nProgram {tr_text(file)}\n" : "\nПрограмма {tr_text(file)}\n"))
    for i in 0..cp_count(CpTable.Packages) {
        info_package(cp_item(CpTable.Packages, i))
    }
    cli_write((kc_english() ? "  runtime: {info_runtime(code)}\n" : "  из рантайма: {info_runtime(code)}\n"))
    cli_write((kc_english() ? "  functions: {cp_count(CpTable.Procedures)}, generated C: {info_line_count(code)} lines, {code.len / 1024} KB\n" : "  процедур: {cp_count(CpTable.Procedures)}; C: строк {info_line_count(code)}, {code.len / 1024} КБ\n"))
    driver := info_tinycc() ? "TinyCC" : tr_text(cc_driver())
    cli_write((kc_english() ? "  target {tc_text(13, 0)}/{tc_text(14, 0)}: {driver}\n" : "  соберётся под {tc_text(13, 0)}/{tc_text(14, 0)}: {driver}\n"))
}

fun cli_info(args, os, arch: int) -> int {
    file := 0
    for i in 2..kc_native_word(args, -1) {
        if !sh_starts(driver_arg(args, i), "-") {
            file = kc_native_word(args, i)
        }
    }
    text := kc_info_self()
    host := tr_text(kc_cli_host(true))
    machine := tr_text(kc_cli_host(false))
    cli_write("Kontur — {tr_text(kc_path_full(kc_sh_fs(6, 0, 0)))}\n")
    cli_write((kc_english() ? "  version: kontur.c #{tr_text(kc_info_stamp(text))} ({info_lines(text) + 1} lines)\n" : "  версия: kontur.c #{tr_text(kc_info_stamp(text))} (строк {info_lines(text) + 1})\n"))
    cli_write((kc_english() ? "  built by {tr_text(kc_info_built_by())}, runtime and std: {tr_text(kc_info_origin())}\n" : "  собран: {tr_text(kc_info_built_by())}; рантайм и std: {tr_text(kc_info_origin())}\n"))
    cli_write((kc_english() ? "  host: {host}/{machine}, {kc_info_cpus()} CPUs (task worker count)\n" : "  эта машина: {host}/{machine}, процессоров {kc_info_cpus()} (столько потоков у задач)\n"))
    kc_info_target(kc_cli_host(true), kc_cli_host(false))
    cc := info_tinycc() ? tc_native_text("TinyCC") : cc_driver()
    version := info_tinycc() ? (kc_english() ? "embedded" : "встроенный").clone() : info_version(cc)
    if version.len == 0 {
        version = (kc_english() ? "cannot start" : "не запускается").clone()
    }
    reason := cc_explicit() != 0 ? (kc_english() ? "selected (--cc, KONTUR_CC)" : "выбран (--cc, KONTUR_CC)") : cli_env("CC").len > 0 ? "CC" : (kc_english() ? "default" : "по умолчанию")
    debugger := info_on_path("gdb") ? (kc_english() ? "available" : "есть") : (kc_english() ? "unavailable" : "нет")
    cli_write((kc_english() ? "\nC compiler: {tr_text(cc)} — {version} ({reason})\n  gdb (kontur debug): {debugger}\n" : "\nКомпилятор C: {tr_text(cc)} — {version} ({reason})\n  gdb (kontur debug): {debugger}\n"))
    cli_write((kc_english() ? "\nCross compilation (kontur build --os OS --arch ARCH):\n" : "\nПод другие платформы (kontur build --os ОС --arch АРХ):\n"))
    systems: list[string] = {"linux", "windows", "android", "macos"}
    for system in &systems {
        first := system == "linux" || system == "windows" ? "amd64" : "arm64"
        info_cross(system, &first, &host, &machine)
        info_cross(system, first == "amd64" ? "arm64" : "amd64", &host, &machine)
    }
    info_cross("ios", "arm64", &host, &machine)
    info_cross("web", "wasm32", &host, &machine)
    kc_info_target(kc_cli_host(true), kc_cli_host(false))
    info_cache()
    info_environment()
    kc_ed_project(tc_native_text("."))
    cli_write("std: {tr_text(kc_standard_names())}\n")
    kc_info_target(os, arch)
    if file != 0 {
        unsafe {
            info_program(file, string(ptr[u8](kc_info_program(file))))
        }
    }
    return 0
}
