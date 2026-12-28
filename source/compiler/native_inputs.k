when build.os != "web" {
    fun cc_preprocessor_option(arg: &string) -> bool {
        switch arg {
        case "-I", "-D", "-U", "-include", "-imacros", "-isystem", "-iquote", "-idirafter",
            "-iprefix", "-iwithprefix", "-iwithprefixbefore", "-F", "-iframework":
            return true
        }
        return false
    }

    fun cc_paired(arg: &string) -> bool {
        switch arg {
        case "-B", "-resource-dir", "--sysroot", "-isysroot", "-target", "--target", "-arch",
            "-Xclang", "-Xpreprocessor", "-Xassembler":
            return true
        }
        return cc_preprocessor_option(arg)
    }

    fun cc_link_only(arg: &string, web, audit: bool) -> int {
        if web {
            switch arg {
            case "--preload-file", "--embed-file", "--js-library", "--pre-js", "--post-js", "--shell-file":
                return 2
            }
            if sh_starts(arg, "-sALLOW_MEMORY_GROWTH=") || arg == "-sASYNCIFY" || sh_starts(arg, "-sMAX_WEBGL_VERSION=") {
                return 1
            }
        }
        switch arg {
        case "-o", "-L", "-l", "-framework", "-Xlinker":
            return 2
        case "-shared", "-static", "-r", "-nostdlib", "-nodefaultlibs", "-nostartfiles", "-no-pie":
            return 1
        }
        if sh_starts(arg, "-fuse-ld=") || sh_starts(arg, "-Wl,") || sh_starts(arg, "-l") || sh_starts(arg, "-L") ||
        path_suffix(arg, ".bc") || path_suffix(arg, ".o") || path_suffix(arg, ".a") || path_suffix(arg, ".so") ||
        path_suffix(arg, ".dylib") || path_suffix(arg, ".lib") || path_suffix(arg, ".obj") || path_suffix(arg, ".dll") ||
        (audit && (sh_starts(arg, "-flto") || path_suffix(arg, ".i"))) {
            return 1
        }
        return 0
    }

    struct CcInputs {
        base, sources, link: int
        flags: int
        forced: bool
    }

    // The analyzer sees the same target, macros, includes and C++ driver
    // as compilation. Keep option operands paired even when they end in .c.
    fun cc_partition(plan: *CcInputs, command, generated: int, web, isolated: bool) {
        audit := plan.link == 0
        exclude := tr_text(generated)
        for i in 0..plan.flags {
            raw := kc_native_word(command, i)
            kc_cli_push(plan.base, raw)
            if !audit {
                kc_cli_push(plan.link, raw)
            }
        }
        i := plan.flags
        count := kc_native_word(command, -1)
        for i < count {
            raw := kc_native_word(command, i)
            arg := tr_text(raw)
            i += 1
            if !sh_starts(&arg, "-") && (path_suffix(&arg, ".c") || import_source(&arg) == ImportSource.Cpp ||
                (isolated && !audit && path_suffix(&arg, ".i"))) {
                if !audit || arg != exclude {
                    kc_cli_push(plan.sources, raw)
                }
                continue
            }
            if !audit {
                kc_cli_push(plan.link, raw)
            }
            skip := cc_link_only(&arg, web, audit)
            if skip != 0 {
                if skip == 2 && i < count {
                    if !audit {
                        kc_cli_push(plan.link, kc_native_word(command, i))
                    }
                    i += 1
                }
                continue
            }
            if audit && arg == "-std=c99" {
                plan.flags = kc_native_word(plan.base, -1)
            }
            if sh_starts(&arg, "-include") || sh_starts(&arg, "-imacros") {
                plan.forced = true
            }
            kc_cli_push(plan.base, raw)
            if cc_paired(&arg) && i < count {
                value := kc_native_word(command, i)
                kc_cli_push(plan.base, value)
                if !audit {
                    kc_cli_push(plan.link, value)
                }
                i += 1
            }
        }
    }
}
