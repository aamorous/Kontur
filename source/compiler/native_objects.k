when build.os != "web" {
    fun cc_has_side_outputs(arg: &string) -> bool {
        switch arg {
        case "--coverage", "-coverage", "-ftest-coverage", "-MD", "-MMD", "-MF", "-MT", "-MQ", "-fstack-usage":
            return true
        }
        return sh_starts(arg, "-fsave-optimization-record") || sh_starts(arg, "-foptimization-record") ||
        sh_starts(arg, "-save-temps") || sh_starts(arg, "-gsplit") || sh_starts(arg, "-fdump")
    }

    // A positive result marks the end of the driver prefix. Whole-command
    // modes retain the input and side-output conventions of the toolchain.
    fun kc_object_plan(command, base, sources, link, cxx, jobs: int, tiny, cache, isolated, web: bool) -> int {
        count := kc_native_word(command, -1)
        cpp := false
        for i in 0..count {
            if import_source(tr_text(kc_native_word(command, i))) == ImportSource.Cpp {
                cpp = true
                break
            }
        }
        if tiny {
            return cpp ? -3 : -2
        }
        if !cpp && !cache && jobs < 2 {
            return -2
        }
        flags := 0
        for i in 0..count {
            arg := tr_text(kc_native_word(command, i))
            if (!cpp && i == 0 && kb_contains(&arg, "emcc")) || kb_contains(&arg, "fprofile") || arg == "-x" ||
            path_suffix(&arg, ".m") || path_suffix(&arg, ".mm") {
                return cpp ? -4 : -2
            }
            if cc_has_side_outputs(&arg) {
                return -2
            }
            if arg == "-std=c99" || arg == "-std=c11" {
                flags = i
            }
        }
        if flags == 0 {
            return -2
        }
        plan := CcInputs{base: base, sources: sources, link: link, flags: flags}
        cc_partition(*plan, command, 0, web, isolated)
        if cpp {
            kc_cpp_command(cxx, base, flags)
        }
        return flags
    }

    fun kc_link_objects(out, link, objects, flags: int, cpp: bool) {
        if cpp {
            cc_cpp_driver(out, link, flags)
        } else {
            for i in 0..flags {
                kc_cli_push(out, kc_native_word(link, i))
            }
        }
        // Archive resolution is ordered. Keep libraries after all the objects.
        cli_append(out, objects, 0)
        for i in flags..kc_native_word(link, -1) {
            arg := kc_native_word(link, i)
            if !cpp || !sh_starts(tr_text(arg), "-std=") {
                kc_cli_push(out, arg)
            }
        }
    }
}
