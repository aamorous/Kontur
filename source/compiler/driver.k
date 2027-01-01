    @safe extern fun nk_build_word(text: int)

    @safe extern fun kc_driver_checks(verify, keep, audit: bool)

    // The normalized build argv no longer contains the release shorthand.
    build_release_requested: bool

    fun driver_backend(name: &string, inherited: bool) {
        if name == "llvm" || name == "liric" {
            cli_fatal("direct MIR to LLVM is disabled (llvm, liric, --jit). Use --backend c or omit --backend.")
        } else if name != "c" {
            cli_fatal(inherited ? "kontur: invalid KONTUR_BACKEND" : "kontur: unknown backend {name}")
        }
    }

    // Normalize the optional profile and target before dispatch. Keep a
    // positional source named "debug" or "release" when it really exists.
    fun build_word(text: &string) {
        nk_build_word(tc_native_text(text))
    }

    fun build_platform(word: &string) -> bool {
        return word == "wasm" || file_platform(word, true)
    }

    fun build_machine(word: &string) -> bool {
        return file_platform(word, false) || word == "aarch64" || word == "x64" || word == "x86_64" || word == "x86-64"
    }

    export fun nk_build_command(args: int) {
        count := kc_native_word(args, -1)
        build_word(driver_arg(args, 0))
        build_word("build")
        profile, target, arch: string
        i := 2
        if i < count {
            first := driver_arg(args, i)
            shorthand := first == "debug" || first == "release" || build_platform(&first) || build_machine(&first)
            if first.len > 0 && first[0] != '-' && (!shorthand || kc_path_kind(kc_native_word(args, i)) != 0) {
                build_word(&first)
                i += 1
            }
        }
        if i < count {
            mode := driver_arg(args, i)
            if mode == "release" || mode == "debug" || mode == "--release" || mode == "--debug" {
                profile = (mode == "debug" || mode == "--debug") ? "debug" : "release"
                i += 1
            }
        }
        if i < count && build_platform(driver_arg(args, i)) {
            target = driver_arg(args, i)
            if target == "wasm" {
                target = "web"
            }
            i += 1
        }
        if i < count && build_machine(driver_arg(args, i)) {
            arch = driver_arg(args, i)
            i += 1
        }
        if arch == "wasm32" && target.len == 0 {
            target = "web"
        }
        if profile == "debug" {
            build_word("--debug")
        }
        if target.len > 0 {
            build_word("--os")
            build_word(&target)
        }
        if arch.len > 0 {
            build_word("--arch")
            build_word(&arch)
        }
        development := profile == "debug"
        for i < count {
            value := driver_arg(args, i)
            if value == "--" {
                break
            }
            if value == "--release" {
                profile = "release"
            } else {
                if value == "--dev" || value == "--debug" || value == "--asan" || value == "--tsan" {
                    development = true
                }
                if (value == "--os" && target.len > 0) || (value == "--arch" && arch.len > 0) {
                    cli_fatal("build: duplicate target {value}")
                    return
                }
                build_word(&value)
                switch value {
                case "--arch", "--os", "--cc", "--backend", "-o", "--out", "--cpu", "--jobs", "-j", "-D",
                    "--manifest", "--compiler", "--renderer", "--android-arch", "--android-sdk", "--build-tools",
                    "--android-jar", "--sign", "--asset", "--asset-mode", "--c-include", "--c-flag", "--c-lib", "--c-libdir":
                    if i + 1 < count {
                        i += 1
                        if value == "--os" {
                            target = driver_arg(args, i)
                            if target == "wasm" {
                                target = "web"
                            }
                            build_word(&target)
                        } else {
                            if value == "--arch" {
                                arch = driver_arg(args, i)
                            }
                            build_word(driver_arg(args, i))
                        }
                    }
                }
            }
            i += 1
        }
        if profile == "release" && development {
            cli_fatal("build: release conflicts with --dev, --debug or sanitizers")
        }
        build_release_requested = profile == "release"
        if target.len == 0 && (arch == "wasm" || arch == "wasm32") {
            build_word("--os")
            build_word("web")
            target = "web"
        }
        if target.len > 0 && arch.len > 0 && ((target == "web") != (arch == "wasm32" || arch == "wasm")) {
            cli_fatal("build: incompatible platform and architecture (web requires wasm32, native platforms require x64 or arm64)")
        }
        for i < count {
            build_word(driver_arg(args, i))
            i += 1
        }
    }

    export fun nk_parse_options(args, kept: int) {
        inherited := cli_env("KONTUR_BACKEND")
        if inherited.len > 0 {
            driver_backend(&inherited, true)
        }
        verify := cli_env("KONTUR_VERIFY_IR") == "1"
        audit := cli_env("KONTUR_AUDIT_NATIVE") == "1"
        keep, jit := false, false
        count := kc_native_word(args, -1)
        kc_cli_push(kept, kc_native_word(args, 0))
        i := 1
        for i < count {
            word := driver_arg(args, i)
            if word == "--" {
                cli_append(kept, args, i)
                break
            }
            switch word {
            case "--backend":
                i += 1
                if i >= count {
                    cli_fatal("--backend c")
                }
                driver_backend(driver_arg(args, i), false)
            case "--verify-ir":
                verify = true
            case "--audit-native":
                audit = true
            case "--keep-ir":
                keep = true
            case "--no-lto":
                // Older build commands may still supply this option.
            case "--jit":
                jit = true
            default:
                kc_cli_push(kept, kc_native_word(args, i))
            }
            i += 1
        }
        command := kc_native_word(kept, -1) > 1 ? driver_arg(kept, 1) : ""
        if jit {
            if command != "build" && command != "run" {
                cli_fatal("kontur: --jit is supported by build/run for release applications")
            }
            cli_fatal("direct MIR to LLVM is disabled (llvm, liric, --jit). Use --backend c or omit --backend.")
        }
        tinycc_active = tinycc_select(&command, verify || audit || build_release_requested)
        kc_driver_checks(verify, keep, audit)
        if command == "test" {
            kc_cli_environment(tc_native_text("KONTUR_BACKEND"), tc_native_text("c"))
            kc_cli_environment(tc_native_text("KONTUR_VERIFY_IR"), tc_native_text(verify ? "1" : "0"))
            kc_cli_environment(tc_native_text("KONTUR_AUDIT_NATIVE"), tc_native_text(audit ? "1" : "0"))
        }
    }
