when build.os != "web" {
    // --version and -dumpmachine are separate checks. A working Clang may
    // be targeting the host or an unexpected SDK, including on cache hits.
    fun kc_check_driver(driver: int) {
        query := kc_cli_args()
        cli_append(query, driver, 0)
        cli_word(query, "--version")
        result := cli_capture(query)
        command := kc_native_word(driver, -1) > 0 ? kc_native_word(driver, 0) : 0
        if result.code != 0 || !kb_contains(result.output, "clang") || kb_contains(result.output, "clang-cl") ||
        (command != 0 && kb_contains(tr_text(kc_cli_base(command)), "clang-cl")) {
            tool := command == 0 ? "empty" : tr_text(command)
            cli_fatal("native compilation requires the Clang GNU driver ({tool})")
        }
    }

    // Query the selected driver with all target arguments. An available host
    // clang does not imply the requested cross toolchain is installed.
    fun cc_target_matches(platform, machine, triple, defines: &string) -> bool {
        if machine == "arm64" {
            if !tc_instance_starts(triple, "aarch64-") && !tc_instance_starts(triple, "arm64-") {
                return false
            }
        } else if machine == "amd64" {
            if !tc_instance_starts(triple, "x86_64-") && !tc_instance_starts(triple, "amd64-") {
                return false
            }
        } else if machine != "wasm32" || !tc_instance_starts(triple, "wasm32-") {
            return false
        }
        switch platform {
        case "linux":
            return kb_contains(triple, "-linux") && !kb_contains(triple, "-android")
        case "android":
            return kb_contains(triple, "-android")
        case "windows":
            return kb_contains(triple, "-windows") || kb_contains(triple, "-mingw")
        case "macos":
            return kb_contains(triple, "-apple-macos") || (kb_contains(triple, "-apple-darwin") &&
                kb_contains(defines, "__ENVIRONMENT_MAC_OS_X_VERSION_MIN_REQUIRED__"))
        case "ios":
            return kb_contains(triple, "-apple-ios") || (kb_contains(triple, "-apple-darwin") &&
                kb_contains(defines, "__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__"))
        case "web":
            return kb_contains(triple, "-emscripten")
        }
        return false
    }

    // A target override supplied as a C flag must be included in the probe.
    // Other flags can be linker inputs or require a separate file argument.
    fun cc_target_flags(command: int) {
        flags := kc_cli_target_list(int(CliInputs.Flag))
        paired := false
        for i in 0..kc_native_word(flags, -1) {
            word := tr_text(kc_native_word(flags, i))
            if paired {
                cli_word(command, &word)
                paired = false
                continue
            }
            switch word {
            case "--target", "-target", "-arch":
                cli_word(command, &word)
                paired = true
            case "-m32", "-m64", "-mx32", "-marm", "-mthumb":
                cli_word(command, &word)
            default:
                if tc_instance_starts(&word, "--target=") || tc_instance_starts(&word, "-target=") ||
                tc_instance_starts(&word, "-miphoneos-version-min=") || tc_instance_starts(&word, "-mios-simulator-version-min=") ||
                tc_instance_starts(&word, "-mmacosx-version-min=") {
                    cli_word(command, &word)
                }
            }
        }
    }

    fun cc_target_command(driver: int) -> int {
        command := kc_cli_args()
        cli_append(command, driver, 0)
        cc_target_flags(command)
        return command
    }

    fun cc_probe(driver: int, os, arch: &string) {
        if kc_native_word(driver, -1) == 0 {
            cli_fatal("no target driver")
        }
        kc_check_driver(driver)
        name := tr_text(kc_native_word(driver, 0))
        query := cc_target_command(driver)
        cli_word(query, "-dumpmachine")
        target := cli_capture(query)
        if target.code != 0 || target.output.len == 0 {
            cli_fatal("cannot determine target for {name} ({os} {arch}): {target.errors}")
        }
        triple := sh_trim(target.output)
        sdk: CliProcess
        if kb_contains(&triple, "-apple-darwin") {
            apple := cc_target_command(driver)
            for flag in & {"-dM", "-E", "-x", "c"} {
                cli_word(apple, flag)
            }
            cli_word(apple, kc_sp_host_windows() ? "NUL" : "/dev/null")
            sdk = cli_capture(apple)
            if sdk.code != 0 {
                cli_fatal("cannot determine Apple SDK platform: {sdk.errors}")
            }
        }
        if !cc_target_matches(os, arch, &triple, sdk.output) {
            cli_fatal("target mismatch: requested {os} {arch}, {name} selects {triple}. Set --cc or KONTUR_CC for this target.")
        }
    }
}
