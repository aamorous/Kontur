when build.os != "web" {
    // Keep options that affect declarations in the same order as the
    // compiler receives them. Consume both words of a paired option.
    fun header_abi_option(arg: &string) -> bool {
        switch arg {
        case "-target", "--target", "-arch", "--sysroot", "-isysroot", "-resource-dir",
            "-funsigned-char", "-fsigned-char", "-fno-signed-char", "-fno-unsigned-char",
            "-fno-rtti", "-fno-exceptions", "-nostdinc", "-nostdinc++":
            return true
        }
        return sh_starts(arg, "--target=") || sh_starts(arg, "--sysroot=") ||
        sh_starts(arg, "-stdlib=") || sh_starts(arg, "-resource-dir=") ||
        (sh_starts(arg, "-m") && arg != "-mllvm") ||
        sh_starts(arg, "-fshort-") || sh_starts(arg, "-fno-short-") ||
        sh_starts(arg, "-fpack-struct") || sh_starts(arg, "-fms-")
    }

    fun header_flags(cmd, flags: int, cpp: bool) {
        count := kc_native_word(flags, -1)
        i := 0
        for i < count {
            raw := kc_native_word(flags, i)
            flag := tr_text(raw)
            i += 1
            pair := cc_paired(&flag)
            take := cc_preprocessor_option(&flag) || sh_starts(&flag, "-I") ||
            sh_starts(&flag, "-D") || sh_starts(&flag, "-U") || sh_starts(&flag, "-F") ||
            sh_starts(&flag, "-isystem") || sh_starts(&flag, "-iquote") ||
            sh_starts(&flag, "-idirafter") || header_abi_option(&flag)
            if !cpp && sh_starts(&flag, "-std=") && !kb_contains(&flag, "++") {
                take = true
            }
            if take {
                kc_cli_push(cmd, raw)
            }
            if pair && i < count {
                if take {
                    kc_cli_push(cmd, kc_native_word(flags, i))
                }
                i += 1
            }
        }
    }

    fun header_paths(cmd: int, cpp: bool) {
        cc_inputs(cmd, CliInputs.Include, true, "-I")
        cc_inputs(cmd, CliInputs.Include, false, "-I")
        header_flags(cmd, kc_cc_inputs(int(CliInputs.Flag), true), cpp)
        header_flags(cmd, kc_cc_inputs(int(CliInputs.Flag), false), cpp)
    }

    // Match runtime/k.h before reading a system header. The declaration
    // pass, macro expansion and static analysis must see the same API.
    fun header_preamble() -> string {
        preamble: string
        preamble.push("#if !defined(_WIN32) && !defined(_XOPEN_SOURCE)\n#define _XOPEN_SOURCE 700\n#endif\n")
        preamble.push("#if !defined(_WIN32) && !defined(_DEFAULT_SOURCE)\n#define _DEFAULT_SOURCE 1\n#endif\n")
        preamble.push("#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)\n#define _DARWIN_C_SOURCE 1\n#endif\n")
        preamble.push("#if defined(_WIN32) && !defined(NOMINMAX)\n#define NOMINMAX\n#endif\n")
        return preamble
    }

    fun header_run(text: &string, definitions: bool) -> HeaderTranslation {
        dir := kc_cli_workdir(kc_cli_tmp())
        if dir == 0 {
            return HeaderTranslation{problem: tc_native_text((kc_english() ? "cannot create a temporary directory for C" : "не создать временный каталог C"))}
        }
        defer kc_cli_rmdir(dir)
        input := package_child(dir, "input.c")
        probe := header_preamble()
        probe.push(text)
        if !cli_save(input, &probe) {
            kc_sh_fs(11, input, 0)
            return HeaderTranslation{problem: tc_native_text((kc_english() ? "cannot write the temporary C file" : "не записывается временный файл C"))}
        }
        cmd := kc_native_words(cc_driver())
        defer kc_cli_release(cmd)
        cli_word(cmd, "-x")
        cli_word(cmd, "c")
        cli_word(cmd, "-std=c99")
        cli_word(cmd, "-E")
        if definitions {
            cli_word(cmd, "-dD")
        }
        header_paths(cmd, false)
        kc_cli_push(cmd, input)
        result := kc_cli_capture(cmd, 0)
        // Never record the short-lived probe as an editor dependency.
        kc_sh_fs(11, input, 0)
        output := kc_cli_result(result, 1)
        if kc_cli_result(result, 0) == 0 {
            return HeaderTranslation{source: output}
        }
        if definitions {
            pp_dependencies(output)
        }
        // The first line is often just "In file included from .../input.c".
        // Prefer the actual failing include, even after a warning or a trace.
        errors := tr_text(kc_cli_result(result, 2))
        problem := 0
        for line in library_split(&errors, u8('\n')) {
            if kb_contains(&line, "error:") || kb_contains(&line, "ошибка:") {
                return HeaderTranslation{problem: tc_native_text(sh_trim(&line))}
            }
            if problem == 0 {
                problem = tc_native_text(sh_trim(&line))
            }
        }
        if problem == 0 {
            problem = tc_native_text((kc_english() ? "C preprocessor exited with code {kc_cli_result(result, 0)}" : "препроцессор C завершился с кодом {kc_cli_result(result, 0)}"))
        }
        return HeaderTranslation{problem: problem}
    }
}

fun cb_preprocess(text: &string, definitions: bool) -> HeaderTranslation {
    when build.os == "web" {
        return HeaderTranslation{problem: tc_native_text((kc_english() ? "importing C headers requires a native compiler" : "импорт заголовков C требует нативного компилятора"))}
    } else {
        return header_run(text, definitions)
    }
}

