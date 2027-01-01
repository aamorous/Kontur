when build.os != "web" {
    @safe extern fun kc_tcc_embedded() -> bool

    @safe extern fun kc_tcc_emit(work, binary, code: int, debug: bool) -> bool

    tinycc_active: bool

    // The embedded driver is only a host development compiler. A request
    // for a release, LLVM verification or import analysis always needs Clang.
    fun tinycc_select(command: &string, clang_checks: bool) -> bool {
        if !kc_tcc_embedded() || (command != "run" && command != "build" && command != "info") {
            return false
        }
        driver := cc_explicit()
        selected := driver != 0 ? tr_text(driver) : cli_env("CC")
        if selected.len > 0 && selected != "tcc" {
            return false
        }
        if clang_checks || self_foreign() {
            if selected == "tcc" {
                cli_fatal("TinyCC cannot cross-compile or perform release and Clang checks. Use --cc clang")
            }
            return false
        }
        return true
    }

    fun tinycc_native_inputs() -> bool {
        if kc_cc_uses(false) || kc_unit_native_flags() || kc_native_word(kc_cc_packed(), -1) > 0 {
            return true
        }
        for kind in 0..4 {
            if kc_native_word(kc_cli_target_list(kind), -1) > 0 || kc_native_word(kc_cc_inputs(kind, true), -1) > 0 ||
            kc_native_word(kc_cc_inputs(kind, false), -1) > 0 {
                return true
            }
        }
        return false
    }

    fun tinycc_build(file, output, options: int, keep: bool) -> bool {
        config := cc_configuration(options)
        if kc_cc_mode(options) != int(CcMode.Release) || config.shared || config.hot || config.incremental ||
        config.pgo || config.native || config.report || config.size || config.strict {
            cli_fatal("this build option requires Clang. Use --cc clang")
        }
        if path_same(kc_path_full(file), kc_path_full(output)) || path_suffix(tr_text(output), ".k") {
            cli_fatal("expected an executable output path")
        }
        // Reuse the checked development pipeline, including ownership and
        // MIR lowering. Count contracts so an unverified build cannot pass.
        kc_cc_settings(options, int(CcMode.Debug), true, false, false, true, false)
        code := kc_cc_generate(file, tc_native_text("{tr_text(output)}.c"), false, true)
        if kc_required_contracts() != 0 {
            cli_fatal("#verify requires a verified release build. Use build --release --cc clang")
        }
        if tinycc_native_inputs() {
            cli_fatal("native inputs and inline assembly require --cc clang")
        }
        work := kc_cli_workdir(kc_path_full(kc_path_parent(output)))
        if work == 0 {
            cli_write("kontur: cannot stage output {tr_text(output)}\n", true)
            return false
        }
        defer kc_cli_remove_tree(work)
        binary := package_child(work, "program")
        if !kc_tcc_emit(work, binary, code, config.debug) {
            return false
        }
        if keep && kc_sh_fs(9, package_child(work, "program.c"), code) == 0 {
            cli_write("kontur: cannot stage generated C\n", true)
            return false
        }
        return cc_publish(binary, output, keep)
    }
}
