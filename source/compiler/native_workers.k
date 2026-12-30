when build.os != "web" {
    @safe extern fun kc_native_fork() -> int

    @safe extern fun kc_native_exit(good: bool)

    struct NativePlan {
        base, cpp, sources, link, objects, work: int
        flags, jobs, count, early, common, changed: int
        identity, cpp_identity: int
        cache, info, verify, isolated, mixed: bool
    }

    fun cc_worker_done(child: int) -> bool {
        if child <= 0 {
            return false
        }
        peak: int
        unsafe {
            return kc_process_wait(child, false, addr(peak)) == 0
        }
    }

    // A new split unit is only a hint for speculative compilation. Look up
    // the exact snapshot again before choosing the resulting object.
    fun cc_prepare_all(plan: *NativePlan) {
        if !plan.cache {
            return
        }
        preprocessing, compiling: int
        if plan.jobs > 1 && plan.isolated && plan.early >= 0 && !plan.mixed && path_suffix(driver_arg(plan.sources, 0), ".c") {
            plan.common = package_child(plan.work, "common.i")
            preprocessing = kc_native_fork()
            if preprocessing == 0 {
                kc_native_exit(cc_preprocess(plan.base, kc_native_word(plan.sources, 0), plan.common, false))
            }
            first := plan.early
            if plan.jobs > 2 && first > 0 && first < plan.count && path_suffix(driver_arg(plan.sources, first), ".i") {
                plan.changed = package_child(plan.work, "source.i")
                compiling = kc_native_fork()
                if compiling == 0 {
                    if !cc_snapshot(kc_native_word(plan.sources, first), plan.changed) {
                        kc_native_exit(false)
                    }
                    object := tc_native_text("{tr_text(plan.changed)}.o")
                    run := cc_precompiled(plan.base, plan.changed, object, false)
                    kc_native_exit(run.code == 0 && run.output.len == 0 && run.errors.len == 0)
                }
            }
        }
        // The parent computes each toolchain identity once before forking
        // the object workers. The next build always rechecks its tools.
        plan.identity = cc_tool_id(plan.base, plan.verify)
        if plan.mixed {
            plan.cpp_identity = cc_tool_id(plan.cpp, plan.verify)
        }
        if !cc_worker_done(preprocessing) {
            plan.common = 0
        }
        if !cc_worker_done(compiling) {
            plan.changed = 0
        }
    }

    fun cc_worker(plan: &NativePlan, slot: int) -> CliProcess {
        result: CliProcess
        i := slot
        for i < plan.count {
            source := kc_native_word(plan.sources, i)
            name := tr_text(source)
            cpp := import_source(&name) == ImportSource.Cpp
            unit := NativeUnit{
                source: source,
                object: kc_native_word(plan.objects, i),
                prepared: i == 0 ? plan.common : i == plan.early ? plan.changed : 0,
                base: cpp ? plan.cpp : plan.base,
                identity: cpp ? plan.cpp_identity : plan.identity,
                cpp: cpp,
                preprocessed: plan.isolated && path_suffix(&name, ".i"),
                verify: plan.verify,
                info: plan.info
            }
            run := cc_native_object(&unit)
            result.errors.push(&run.output)
            result.errors.push(&run.errors)
            if run.code != 0 {
                result.code = run.code
                break
            }
            i += plan.jobs
        }
        return result
    }

    fun cc_build_units(plan: &NativePlan) -> CliProcess {
        if plan.jobs == 1 {
            return cc_worker(plan, 0)
        }
        children: list[int]
        result: CliProcess
        for slot in 0..plan.jobs {
            child := kc_native_fork()
            if child < 0 {
                result.code = 1
                result.errors.push("kontur: cannot start native compilation worker\n")
                break
            }
            if child == 0 {
                run := cc_worker(plan, slot)
                saved := cli_save(package_child(plan.work, "worker-{slot}.log"), &run.errors)
                kc_native_exit(saved && run.code == 0)
            }
            children.push(child)
        }
        // Reap every child even after a failed fork or a failed compilation.
        for slot, child in &children {
            good := cc_worker_done(child)
            log := cli_text(package_child(plan.work, "worker-{slot}.log"))
            if !good || log.error != 0 || log.nul {
                result.code = 1
                if log.error != 0 || log.nul {
                    result.errors.push("kontur: missing diagnostics from native compilation worker {slot}\n")
                    continue
                }
            }
            result.errors.push(tr_text(log.data))
        }
        return result
    }

    fun cc_objects(command, early: int, tiny, web, cache, info, verify: bool) -> CliProcess? {
        timed := ir_settings.info
        started := timed ? kc_ir_tick() : 0.0
        plan := NativePlan{
            base: kc_cli_args(), cpp: kc_cli_args(), sources: kc_cli_args(), link: kc_cli_args(), objects: kc_cli_args(),
            jobs: kc_cp_jobs(), early: early, cache: cache, info: info, verify: verify, isolated: ir_settings.isolated
        }
        defer kc_cli_release(plan.base)
        defer kc_cli_release(plan.cpp)
        defer kc_cli_release(plan.sources)
        defer kc_cli_release(plan.link)
        defer kc_cli_release(plan.objects)
        plan.flags = kc_object_plan(command, plan.base, plan.sources, plan.link, plan.cpp, plan.jobs, tiny, cache, plan.isolated, web)
        if plan.flags == -2 {
            return none
        }
        if plan.flags <= 0 {
            reason := plan.flags == -3 ? "C++ sources require GCC/Clang: select --cc gcc or --cc clang (KONTUR_CXX selects the C++ driver)" :
            "mixed C/C++ currently requires the native GCC/Clang object pipeline (without PGO, Objective-C or explicit -x flags)"
            return CliProcess{code: 1, errors: reason.clone()}
        }
        plan.count = kc_native_word(plan.sources, -1)
        plan.mixed = kc_native_word(plan.cpp, -1) != 0
        if plan.count == 0 {
            return none
        }
        plan.work = kc_cli_workdir(kc_cli_tmp())
        if plan.work == 0 {
            return none
        }
        defer kc_cli_remove_tree(plan.work)
        cc_prepare_all(*plan)
        if !plan.mixed && plan.count == 1 && plan.identity == 0 {
            if info {
                cli_write("kontur: cache bypass: native compiler/options not supported\n", true)
            }
            return none
        }
        if plan.jobs > plan.count {
            plan.jobs = plan.count
        }
        for i in 0..plan.count {
            kc_cli_push(plan.objects, package_child(plan.work, "{i}.o"))
        }
        result := cc_build_units(&plan)
        linked := timed ? kc_ir_tick() : 0.0
        if result.code == 0 {
            link := kc_cli_args()
            kc_link_objects(link, plan.link, plan.objects, plan.flags, plan.mixed)
            run := cli_capture(link)
            result.code = run.code
            result.errors.push(&run.output)
            result.errors.push(&run.errors)
        }
        if timed {
            build_metrics.native_ms = (linked - started) * 1000.0
            build_metrics.link_ms = (kc_ir_tick() - linked) * 1000.0
        }
        return result
    }

    // The caller may already have released all frontend tables. Only use
    // the captured argument vector and flags provided by the driver.
    export fun kc_run_compiler(command, source, early: int, uses_c, inline_asm, tiny, web, audit, verify, cache, info, report: bool) -> bool {
        if audit && !kc_audit_native_command(command, source, web) {
            return false
        }
        result: CliProcess
        if run := cc_objects(command, early, tiny, web, cache, info, verify) {
            result = run
        } else {
            // The command still belongs to the caller.
            direct := kc_cli_args()
            cli_append(direct, command, 0)
            result = cli_capture(direct)
        }
        if result.code < 0 {
            cli_write((kc_english() ? "kontur: cannot start the C compiler ({driver_arg(command, 0)})\n" : "kontur: компилятор C ({driver_arg(command, 0)}) не запустился\n"), true)
            return false
        }
        if result.code != 0 {
            file := tr_text(source)
            if inline_asm {
                cli_write((kc_english() ? "kontur: native build failed for a program with asm ({file}):\n" : "kontur: ошибка нативной сборки программы с asm ({file}):\n"), true)
            } else if uses_c {
                cli_write((kc_english() ? "kontur: C compiler failed on {file}. Check the C source, headers and extern fun signatures against the C declarations:\n" : "kontur: компилятор C не собрал {file} — проверьте C-код, заголовки и extern fun (их типы — как в C):\n"), true)
            } else {
                cli_write((kc_english() ? "kontur: C compilation failed for {file}. This indicates a Kontur compiler bug:\n" : "kontur: компилятор C не собрал {file} (это ошибка компилятора Kontur, а не программы):\n"), true)
            }
            cli_write("{result.output}{result.errors}\n", true)
            if inline_asm && tiny {
                cli_write((kc_english() ? "Use --cc clang or --cc gcc for the full set of asm registers.\n" : "Для полного набора регистров asm используйте --cc clang или --cc gcc.\n"), true)
            }
            return false
        }
        if report {
            cli_write(&result.output, true)
            cli_write(&result.errors, true)
            if result.output.len == 0 && result.errors.len == 0 {
                cli_write("kontur: --opt-report: no vectorization remarks emitted\n", true)
            }
        }
        return true
    }
}
