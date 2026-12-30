when build.os != "web" {
    @safe extern fun kc_clang_library(name: int) -> int

    @safe extern fun kc_clang_open(input, command: int) -> int

    @safe extern fun kc_clang_status(unit: int) -> int

    @safe extern fun kc_clang_count(unit: int) -> int

    @safe extern fun kc_clang_diagnostic(unit, index: int, severity: ptr[int]) -> int

    @safe extern fun kc_clang_close(unit: int)

    @safe extern fun kc_clang_includes(unit: int)

    @safe extern fun kc_clang_visit(unit: int)

    cxx_library_state: int

    fun cxx_library() -> int {
        explicit := cli_env("KONTUR_LIBCLANG")
        if explicit.len != 0 {
            return kc_clang_library(tc_native_text(&explicit))
        }
        for name in & {"libclang.so", "libclang.dylib", "libclang.dll"} {
            if found := kc_clang_library(tc_native_text(name)); found != 0 {
                return found
            }
        }
        version := 22
        for version >= 14 {
            for name in & {"libclang-{version}.so.1", "libclang-{version}.so.{version}", "libclang.so.{version}", "/usr/lib/llvm-{version}/lib/libclang.so"} {
                if found := kc_clang_library(tc_native_text(name)); found != 0 {
                    return found
                }
            }
            version -= 1
        }
        return -1
    }

    fun cxx_driver() -> int {
        command := kc_cli_args()
        driver := kc_native_words(cc_driver())
        kc_cpp_command(command, driver, -1)
        kc_cli_release(driver)
        return command
    }

    fun cxx_sdk(command: int) -> int {
        if tc_text(13, 0) != "web" || kc_native_word(command, -1) == 0 {
            return 0
        }
        name := tr_text(kc_cli_base(kc_native_word(command, 0)))
        if name != "emcc" && name != "emcc.bat" && name != "em++" && name != "em++.bat" {
            return 0
        }
        // libclang does not execute Emscripten's driver. Pass its target
        // and SDK options explicitly so size_t and overloads use wasm32.
        query := kc_cli_args()
        cli_append(query, command, 0)
        cli_word(query, "--cflags")
        result := cli_capture(query)
        if result.code != 0 || !kb_contains(result.output, "wasm32") {
            return tc_native_text("em++ --cflags: cannot get wasm32 C++ SDK flags: {result.errors}")
        }
        flags := kc_native_words(tc_native_text(&result.output))
        header_flags(command, flags, true)
        kc_cli_release(flags)
        return 0
    }

    fun cxx_flags(command: int) -> int {
        if problem := cxx_sdk(command); problem != 0 {
            return problem
        }
        standard := false
        for i in 0..kc_native_word(command, -1) {
            if sh_starts(tr_text(kc_native_word(command, i)), "-std=") {
                standard = true
            }
        }
        if !standard {
            cli_word(command, "-std=c++20")
        }
        cli_word(command, "-x")
        cli_word(command, "c++")
        header_paths(command, true)
        // A libclang distribution can be missing its builtin headers.
        // Search the selected compiler's include directory last.
        probe := cxx_driver()
        cli_word(probe, "-print-file-name=include")
        run := cli_capture(probe)
        if run.code == 0 {
            folder := sh_trim(run.output)
            if folder.len != 0 && kc_path_kind(tc_native_text(&folder)) == 2 {
                cli_word(command, "-idirafter")
                cli_word(command, &folder)
            }
        }
        return 0
    }

    fun cxx_errors(unit: int) -> int {
        errors: string
        for i in 0..kc_clang_count(unit) {
            severity, message: int
            unsafe {
                message = kc_clang_diagnostic(unit, i, addr(severity))
            }
            if severity >= 3 {
                errors.push(tr_text(message))
                errors.push("\n")
            }
        }
        if errors.len != 0 {
            return tc_native_text(&errors)
        }
        status := kc_clang_status(unit)
        return status == 0 ? 0 : tc_native_text((kc_english() ? "libclang could not parse C++ (code {status})" : "libclang не разобрал C++ (код {status})"))
    }

    fun cxx_import(header: int, local: bool) -> int {
        if cxx_library_state == 0 {
            found := cxx_library()
            cxx_library_state = found == 1 ? 1 : -1
        }
        if cxx_library_state < 0 {
            return tc_native_text((kc_english() ? "C++ imports require libclang 14 or later. Install it or set KONTUR_LIBCLANG=/path/to/libclang" : "импорт C++ требует libclang 14+; установите libclang или задайте KONTUR_LIBCLANG=/путь/к/libclang"))
        }
        cmd := cxx_driver()
        defer kc_cli_release(cmd)
        if problem := cxx_flags(cmd); problem != 0 {
            return problem
        }
        work := 0
        input := header
        if !local {
            work = kc_cli_workdir(kc_cli_tmp())
            if work == 0 {
                return tc_native_text((kc_english() ? "cannot create a temporary directory for C++" : "не создать временный каталог C++"))
            }
            input = package_child(work, "probe.hpp")
            if !cli_save(input, header_include(tr_text(header), false)) {
                kc_sh_fs(11, input, 0)
                kc_cli_rmdir(work)
                return tc_native_text((kc_english() ? "cannot write the temporary C++ file" : "не записывается временный файл C++"))
            }
        }
        unit := kc_clang_open(input, cmd)
        if !local {
            kc_sh_fs(11, input, 0)
            kc_cli_rmdir(work)
        }
        defer kc_clang_close(unit)
        cxx_depth = local ? 0 : 1
        cxx_top.clear()
        defer cxx_top.clear()
        if local && kc_path_tracking() {
            kc_path_watch(header)
        }
        kc_clang_includes(unit)
        if problem := cxx_errors(unit); problem != 0 {
            return problem
        }
        kc_clang_visit(unit)
        return 0
    }
}

// File handles belong to one translation unit. A direct import can be a
// system header, but its transitive system includes are not part of the API.
cxx_depth: int
cxx_top: map[int, bool]

export fun kc_cxx_inclusion(file, name, depth: int) {
    if depth == cxx_depth {
        cxx_top[file] = true
    }
    if kc_path_tracking() && kc_path_kind(name) == 1 {
        kc_path_watch(name)
    }
}

fun cxx_scan(header: int, local: bool) -> int {
    when build.os == "web" {
        return tc_native_text((kc_english() ? "importing C++ headers requires a native compiler" : "импорт заголовков C++ требует нативного компилятора"))
    } else {
        return cxx_import(header, local)
    }
}

