when build.os != "web" {
    @safe extern fun kc_tool_executable(path: int) -> bool

    // Follow the driver's search order, including empty PATH components.
    // A bare name is not a request to use an unrelated file in the cwd.
    fun cc_executable(name: &string) -> int {
        if kb_contains(name, "/") || (kc_sp_host_windows() && (kb_contains(name, "\\") || kb_contains(name, ":"))) {
            path := tc_native_text(name)
            if kc_tool_executable(path) {
                return kc_path_full(path)
            }
            if kc_sp_host_windows() && !path_suffix(name, ".exe") {
                path = tc_native_text("{name}.exe")
                if kc_tool_executable(path) {
                    return kc_path_full(path)
                }
            }
            return 0
        }
        if kc_sp_host_windows() {
            return st_lookup(name)
        }
        for dir in &st_paths("PATH") {
            path := package_child(tc_native_text(dir), name)
            if kc_tool_executable(path) {
                return kc_path_full(path)
            }
        }
        return 0
    }

    // Options with external inputs, extra outputs or machine-local semantics
    // stay on the ordinary compiler path. Leave the mandatory verifier intact.
    fun cc_cache_allowed(base: int, verify: bool) -> bool {
        count := kc_native_word(base, -1)
        if count == 0 || kc_path_environment(tc_native_text("CCC_OVERRIDE_OPTIONS")) != 0 {
            return false
        }
        name := tr_text(kc_cli_base(kc_native_word(base, 0)))
        gcc := name == "cc" || name == "cc.exe" || name == "c++" || name == "c++.exe" ||
        kb_contains(&name, "gcc") || kb_contains(&name, "g++")
        if (!gcc && !kb_contains(&name, "clang")) || kb_contains(&name, "clang-cl") || kb_contains(&name, "emcc") {
            return false
        }
        i := 1
        checked := false
        for i < count {
            arg := driver_arg(base, i)
            i += 1
            if verify && arg == "-Xclang" && i < count && driver_arg(base, i) == "-llvm-verify-each" {
                checked = true
                i += 1
                continue
            }
            if cc_has_side_outputs(&arg) || kb_contains(&arg, "=native") {
                return false
            }
            switch arg {
            case "--config", "-mllvm", "-x", "-Xassembler", "-Xclang", "-Xpreprocessor", "-wrapper":
                return false
            }
            for prefix in & {"@", "--config=", "-fpass-plugin", "-fprofile", "-fmodule", "-fplugin", "-specs",
                "--specs", "-ftime", "-fsanitize-ignorelist", "-fsanitize-blacklist", "-Wa,", "-Wp,",
                "-include-pch", "-fdebug-compilation-dir=", "-fembed-bitcode", "-fcoverage-mapping",
                "-fno-integrated-as", "-no-integrated-as", "-MJ", "-Xclang="} {
                if sh_starts(&arg, prefix) {
                    return false
                }
            }
        }
        return !verify || checked
    }

    fun cc_tool_query(base: int, flag: &string) -> CliProcess {
        command := kc_cli_args()
        cli_append(command, base, 0)
        cli_word(command, flag)
        return cli_capture(command)
    }

    fun cc_fingerprint(digest: int, tool: &string) -> bool {
        path := cc_executable(tool)
        if path == 0 {
            return false
        }
        hash := kc_cache_file(path)
        if hash == 0 {
            return false
        }
        kc_ir_hash_text(digest, path)
        kc_ir_hash_text(digest, hash)
        return true
    }

    // A separately length-prefixed field for every argument and environment
    // entry keeps embedded newlines, absent variables and empty values distinct.
    fun cc_tool_inputs(digest, base: int) -> bool {
        kc_ir_hash_text(digest, tc_native_text("kontur-native-toolchain-v2"))
        if !cc_fingerprint(digest, driver_arg(base, 0)) {
            return false
        }
        count := kc_native_word(base, -1)
        kc_ir_hash_number(digest, count)
        cpp := false
        for i in 0..count {
            raw := kc_native_word(base, i)
            kc_ir_hash_text(digest, raw)
            arg := tr_text(raw)
            if sh_starts(&arg, "-std=") {
                cpp = sh_starts(&arg, "-std=c++") || sh_starts(&arg, "-std=gnu++")
            }
        }
        for key in & {"PATH", "CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "OBJC_INCLUDE_PATH",
            "GCC_EXEC_PREFIX", "COMPILER_PATH", "SDKROOT", "MACOSX_DEPLOYMENT_TARGET", "IPHONEOS_DEPLOYMENT_TARGET",
            "SOURCE_DATE_EPOCH", "LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH", "LANG", "LC_ALL", "LC_CTYPE"} {
            name := tc_native_text(key)
            value := kc_path_environment(name)
            kc_ir_hash_text(digest, name)
            kc_ir_hash_number(digest, value == 0 ? 0 : 1)
            kc_ir_hash_text(digest, value)
        }
        version := cc_tool_query(base, "--version")
        if version.code != 0 || kb_contains(&version.output, "Configuration file:") || kb_contains(&version.errors, "Configuration file:") {
            return false
        }
        kc_ir_hash_text(digest, tc_native_text(&version.output))
        kc_ir_hash_text(digest, tc_native_text(&version.errors))
        integrated := kb_contains(&version.output, "clang")
        if !integrated {
            specs := cc_tool_query(base, "-dumpspecs")
            if specs.code != 0 {
                return false
            }
            kc_ir_hash_text(digest, tc_native_text(&specs.output))
            kc_ir_hash_text(digest, tc_native_text(&specs.errors))
            cc1 := cc_tool_query(base, cpp ? "-print-prog-name=cc1plus" : "-print-prog-name=cc1")
            if cc1.code != 0 || !cc_fingerprint(digest, sh_trim(&cc1.output)) {
                return false
            }
        }
        assembler := cc_tool_query(base, "-print-prog-name=as")
        return assembler.code == 0 && cc_fingerprint(digest, sh_trim(&assembler.output))
    }

    fun cc_tool_id(base: int, verify: bool) -> int {
        if !cc_cache_allowed(base, verify) {
            return 0
        }
        digest := kc_ir_digest()
        ready := cc_tool_inputs(digest, base)
        key := kc_ir_finish(digest)
        return ready ? key : 0
    }
}
