    // Keep compiler and analyzer argument vectors intact across the native
    // process boundary. The driver may itself be a quoted command with flags.
    fun cc_analysis_flags(command, source, output: int, header, web: bool) {
        if web {
            cli_word(command, "-c")
        }
        for flag in & {"--analyze", "-Werror", "-Xanalyzer", "-analyzer-werror", "-Xanalyzer"} {
            cli_word(command, flag)
        }
        cli_word(command, web ? "-analyzer-output=plist" : "-analyzer-output=text")
        if header {
            cli_word(command, "-Xanalyzer")
            cli_word(command, "-analyzer-opt-analyze-headers")
        }
        cli_word(command, "-o")
        kc_cli_push(command, output)
        kc_cli_push(command, source)
    }

    export fun kc_analysis_command(command, driver, input, output: int, analyze, ir, web: bool) {
        cli_append(command, driver, 0)
        if analyze {
            cc_analysis_flags(command, input, output, false, web)
            return
        }
        if ir {
            cli_word(command, "-x")
            cli_word(command, "ir")
        }
        for flag in & {"-S", "-emit-llvm", "-O0", "-Wno-override-module", "-Xclang", "-llvm-verify-each"} {
            cli_word(command, flag)
        }
        kc_cli_push(command, input)
        cli_word(command, "-o")
        kc_cli_push(command, output)
    }
