when build.os != "web" {
    @safe extern fun kc_cc_generate(file, path: int, terminal, lower: bool) -> int

    @safe extern fun kc_cc_hot(file, output, options, driver: int) -> bool

    @safe extern fun kc_cc_profile_args(options: int) -> int

    // The terminal Clang invocation can release every frontend pointer.
    // Keep the report dependent only on owned text and numeric counters.
    fun cc_report(data: &BuildMetrics, incremental: bool, elapsed: f64) {
        name := incremental ? "kontur incremental" : "kontur IR"
        message := "{name}: semantic hits={data.semantic_hits} functions reused={data.reused} rebuilt={data.rebuilt}"
        message.push(" structured={data.regions} units={data.units}; pack hits={data.pack_hits} mir built={data.mir_built}")
        message.push(" load={data.load_ms:.2}ms check={data.check_ms:.2}ms ir={data.ir_ms:.2}ms")
        message.push(" hir={data.hir_ms:.2}ms mir={data.mir_ms:.2}ms optimize={data.optimize_ms:.2}ms c={data.emit_ms:.2}ms")
        message.push(" regions reused={data.region_hits} built={data.region_built} C reused={data.fragment_hits} generated={data.fragment_built}")
        if ir_settings.isolated {
            native_ms := data.native_ms > 0.0 ? data.native_ms : elapsed
            message.push(" native={native_ms:.2}ms link={data.link_ms:.2}ms\n")
        } else {
            message.push(" native+link={elapsed:.2}ms (single generated C unit)\n")
        }
        cli_write(&message, true)
    }

    fun cc_check_cpp(driver: int) {
        if kc_cc_uses(true) {
            cpp := kc_cli_args()
            kc_cpp_command(cpp, driver, -1)
            kc_check_driver(cpp)
            kc_cli_release(cpp)
        }
    }

    // The terminal invocation releases the frontend arena. Only owned
    // Kontur strings and scalar flags may be used after that call.
    fun cc_link(plan: &CcBuildPlan, config: &CliBuild, options, binary, source, code: int, terminal: bool) -> bool {
        driver := kc_native_words(cc_driver())
        cc_check_cpp(driver)
        kc_prepare_native_headers(plan.audit)
        input := source
        // A proved release uses a private output path. Give Clang the same
        // content-addressed input as a split build so its line markers stay
        // stable. Only the object is reused. The proofs and the check of
        // the freshly linked image run on every build.
        cached_proof := plan.active && plan.cache && ir_settings.cache != 0 && kc_required_contracts() != 0
        if plan.isolated || cached_proof {
            input = cc_stage_units(code, binary)
        } else if plan.info && !plan.active {
            cli_write("kontur frontend: load={build_metrics.load_ms:.2}ms check={build_metrics.check_ms:.2}ms c={build_metrics.emit_ms:.2}ms\n", true)
        }
        if (input == source || plan.keep) && kc_sh_fs(9, source, code) == 0 {
            problem := tr_text(kc_cli_problem())
            cli_write((kc_english() ? "kontur: cannot write {tr_text(source)}: {problem}\n" : "kontur: не записывается {tr_text(source)}: {problem}\n"), true)
            kc_cli_release(driver)
            return false
        }
        if config.report {
            cli_write("kontur: --opt-report: Clang vectorization diagnostics; native object cache bypassed; .k line mappings retain generated C columns\n", true)
        }
        if config.hot && !kc_cc_hot(input, binary, options, driver) {
            kc_cli_release(driver)
            return false
        }
        timed := plan.info && plan.active
        start := timed ? kc_ir_tick() : 0.0
        success: bool
        if config.pgo {
            success = kc_profile_build(options, driver, binary, input, kc_cc_profile_args(options))
            kc_cli_release(driver)
        } else {
            success = kc_cc_invoke(options, driver, binary, input, 0, terminal)
            if !terminal {
                kc_cli_release(driver)
            }
        }
        if timed {
            cc_report(&build_metrics, config.incremental, (kc_ir_tick() - start) * 1000.0)
        }
        return success
    }

    // Incremental builds and required proofs share a private directory on
    // the destination filesystem. The verifier reads the actual linked image.
    export fun kc_program_build(file, output, options: int, terminal, verifying, keep: bool) -> bool {
        if tinycc_active && !verifying {
            return tinycc_build(file, output, options, keep)
        }
        plan := cc_build_mode(options, terminal, verifying, keep)
        config := cc_configuration(options)
        web := tc_text(13, 0) == "web"
        if web {
            kc_sh_fs(8, kc_path_parent(output), 0)
        }
        dest := tr_text(output)
        sidecar := "{dest}.c"
        if plan.active && plan.cache {
            cache_ir_open(file)
        }
        code := kc_cc_generate(file, tc_native_text(&sidecar), terminal && !config.pgo, plan.active)
        page := web && !config.shared && !config.module ? web_page_path(output) : ""
        marked := kc_required_contracts()
        if marked != 0 && kc_proof_count() != marked {
            cli_fatal("kontur verify: not proven: missing #verify job ({kc_proof_count()} of {marked})")
        }
        staged := marked != 0 || plan.isolated
        arm := tc_text(14, 0) == "arm64"
        binary := output
        if staged {
            work := kc_cli_workdir(kc_path_full(kc_path_parent(output)))
            if work == 0 {
                mode := marked == 0 ? "incremental" : "verify"
                cli_fatal("kontur {mode}: cannot stage output {dest}")
            }
            binary = kc_path_join(work, kc_cli_base(output))
            kc_cli_temporary(work, true)
            kc_cli_temporary(binary, false)
        }
        path := tr_text(binary)
        source := tc_native_text("{path}.c")
        if staged && (plan.keep || !plan.isolated) {
            kc_cli_temporary(source, false)
        }
        if !cc_link(&plan, &config, options, binary, source, code, terminal) {
            return false
        }
        image := tc_native_text(&path)
        if marked != 0 && kc_verify_image(image, arm, false) != 0 {
            return false
        }
        if staged && !cc_publish(image, tc_native_text(&dest), plan.keep) {
            return false
        }
        if page.len != 0 && !web_publish_page(&page, &dest) {
            cli_write((kc_english() ? "kontur: web: cannot write {page}\n" : "kontur: web: не записывается {page}\n"), true)
            return false
        }
        if marked != 0 {
            target := arm ? "arm64" : "amd64"
            cli_write("kontur: #verify: {marked} verified ({target} ELF)\n", true)
        } else if !plan.keep {
            old := tc_native_text(&sidecar)
            if kc_path_kind(old) == 1 {
                kc_sh_fs(11, old, 0)
            }
        }
        return true
    }
}
