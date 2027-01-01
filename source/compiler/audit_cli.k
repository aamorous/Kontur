when build.os != "web" {
    @safe extern fun kc_cli_remove_tree(directory: int)

    fun cc_host_clang() -> int {
        clang := tc_native_text("clang")
        if kc_host_program(clang, false) {
            return clang
        }
        for index in 0..8 {
            name := tc_native_text("clang-{23 - index}")
            if kc_host_program(name, false) {
                return name
            }
        }
        return 0
    }

    fun kc_path_clang() -> int {
        clang := cc_host_clang()
        if clang != 0 {
            return clang
        }
        cli_fatal("install host Clang 16+ on PATH for native application builds")
        return 0
    }

    // Pure frontend commands may run with only the hosted compiler.
    // Bind a native driver only for commands which actually generate code
    // for the target. A C binding may still need its own external tools.
    export fun kc_cli_default_driver(args: int) -> int {
        if tinycc_active || cc_explicit() != 0 || cli_env("CC").len > 0 {
            return 0
        }
        if kc_native_word(args, -1) < 2 {
            return 0
        }
        switch driver_arg(args, 1) {
        case "build", "build-source", "run", "debug", "profile", "test", "verify", "compare", "db", "audit":
            return kc_default_clang()
        }
        return 0
    }

    fun kc_default_clang() -> int {
        given := kc_path_environment(tc_native_text("KONTUR_CLANG"))
        if given != 0 && tr_text(given).len != 0 {
            return given
        }
        if cc_explicit() != 0 {
            return cc_resolve(cc_explicit())
        }
        if tc_text(13, 0) != tr_text(kc_cli_host(true)) || tc_text(14, 0) != tr_text(kc_cli_host(false)) {
            cross := cc_cross()
            if cross != 0 {
                return cross
            }
        }
        return kc_path_clang()
    }

    fun audit_step(driver, source, output: int, analyze, ir, web: bool) -> bool {
        command := kc_cli_args()
        defer kc_cli_release(command)
        kc_analysis_command(command, driver, source, output, analyze, ir, web)
        return kc_cli_here(command) == 0 && (analyze || kc_path_kind(output) == 1)
    }

    export fun kc_audit_cli(args: int) -> int {
        if kc_native_word(args, -1) != 3 {
            cli_fatal("kontur audit file.ll|file.bc|file.c|file.cpp")
        }
        input := driver_arg(args, 2)
        ir := path_suffix(&input, ".ll") || path_suffix(&input, ".bc")
        cpp := import_source(&input) == ImportSource.Cpp
        if !ir && !cpp && !path_suffix(&input, ".c") {
            cli_fatal("kontur: audit expects .ll, .bc, .c or a C++ source")
        }
        source := tc_native_text(sh_starts(&input, "-") ? "./{input}" : input)
        cc := kc_native_words(kc_default_clang())
        defer kc_cli_release(cc)
        kc_check_driver(cc)
        driver := cc
        cxx := kc_cli_args()
        defer kc_cli_release(cxx)
        if cpp {
            kc_cpp_command(cxx, cc, -1)
            kc_check_driver(cxx)
            cli_word(cxx, "-std=c++20")
            driver = cxx
        }
        work := kc_cli_workdir(kc_sh_fs(7, 0, 0))
        if work == 0 {
            cli_fatal("kontur: cannot create verification directory")
        }
        defer kc_cli_remove_tree(work)
        web := tc_text(13, 0) == "web"
        if !audit_step(driver, source, package_child(work, "verified.ll"), false, ir, web) {
            return 1
        }
        if !ir && !audit_step(driver, source, package_child(work, "analysis.plist"), true, false, web) {
            return 1
        }
        checks := ir ? "" : "; Clang source analysis passed"
        cli_write("kontur: LLVM verifier passed{checks}; this is not a proof of memory safety\n", true)
        return 0
    }
}
