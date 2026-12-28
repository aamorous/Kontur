    // The IR driver owns pass order, cache policy and the lifetime of the graph.
    // The same four native output buffers are reused across all procedures.
    enum IrChange {
        Key,
        Body,
        Relative,
        Region,
        Binding,
        ValueCode,
        PlanHit,
        Proof,
        ClearCalls,
        ClearLayouts
    }
    enum IrTime {
        Hir,
        Mir,
        Optimize,
        Emit
    }

    struct IrRun {
        stage: IrStage
        active, listing, pretty, positions, split, scheduled, checked, info, contracts: bool
        context, comparison, requested: int
        hir, raw, optimized, scratch: int
    }

    @safe extern fun kc_ir_store(p, field, data: int)

    @safe extern fun kc_ir_empty(out: int)

    @safe extern fun kc_ir_stdout(out: int, newline: bool)

    @safe extern fun kc_ir_snapshot(after, region: bool, branches, checks: int) -> int

    @safe extern fun kc_ir_select(p: int)

    fun ir_store(p: int, field: IrChange, data: int = 0) = kc_ir_store(p, int(field), data)

    fun ir_timer(run: IrRun) -> f64 = run.info ? kc_ir_tick() : 0.0

    fun ir_charge(run: IrRun, stage: IrTime, start: f64) {
        if run.info {
            elapsed := (kc_ir_tick() - start) * 1000.0
            switch stage {
            case IrTime.Hir:
                build_metrics.hir_ms += elapsed
            case IrTime.Mir:
                build_metrics.mir_ms += elapsed
            case IrTime.Optimize:
                build_metrics.optimize_ms += elapsed
            case IrTime.Emit:
                build_metrics.body_ms += elapsed
            }
        }
    }

    fun ir_fatal(message: &string) = kc_cli_fatal(tc_native_text(message))

    fun ir_written(out: int) -> int = kc_cp_length(out) != 0 ? kc_ir_buffer_text(out) : hg_word("")

    fun ir_reset(run: IrRun) {
        kc_ir_empty(run.hir)
        kc_ir_empty(run.raw)
        kc_ir_empty(run.optimized)
        kc_ir_empty(run.scratch)
    }

    fun ir_buffer(run: IrRun) -> int {
        if run.stage == IrStage.Hir {
            return run.hir
        }
        return run.stage == IrStage.Mir ? run.raw : run.optimized
    }

    fun ir_artifact_stage(run: IrRun, artifact: IrArtifact) -> int {
        if run.stage == IrStage.Hir {
            return artifact.hir
        }
        return run.stage == IrStage.Mir ? artifact.mir : artifact.optimized
    }

    listing_names: map[string, int]
    listing_targets: map[string, int]
    listing_count: int

    fun listing_base(p: int) -> string {
        generic := kc_sp_proc(p, 4)
        name := tc_text(6, generic != 0 ? generic : p)
        if name.len == 0 {
            return "anonymous"
        }
        return name
    }

    fun listing_symbols() {
        for i in 0..cp_count(CpTable.Procedures) {
            p := cp_item(CpTable.Procedures, i)
            base := listing_base(p)
            selected := listing_names.has(&base) ? 0 : p
            listing_names[base] = selected
            listing_targets[tr_text(kc_hg_identity(p))] = p
        }
    }

    fun listing_name(p: int) -> string {
        base := listing_base(p)
        if (listing_names.get(&base) or 0) == p {
            return base
        }
        identity := tr_text(kc_hg_identity(p))
        return "{base}#{identity[..12]}"
    }

    fun listing_match(p: int, name: &string) -> bool = listing_base(p) == name || listing_name(p) == name

    fun ir_library(p: int) -> bool {
        owner := kc_tc_proc(p, 4)
        return owner != 0 && (kc_sp_package(owner, 0) != 0 || kc_sp_package(owner, 1) != 0)
    }

    fun ir_select(name: &string) {
        selected := 0
        for i in 0..cp_count(CpTable.Procedures) {
            p := cp_item(CpTable.Procedures, i)
            if !listing_match(p, name) {
                continue
            }
            if selected != 0 {
                ir_fatal("kontur compare: ambiguous function {name}, use {listing_name(selected)} or {listing_name(p)} from ir --asm")
            }
            selected = p
        }
        if selected == 0 {
            ir_fatal("kontur compare: function not found: {name}")
        }
        if kc_tc_proc(selected, 5) != 0 || ir_library(selected) {
            ir_fatal("kontur compare: {name} has no local MIR in a release build")
        }
        kc_ir_select(selected)
    }

    fun ir_snapshot(p: int, region, after: bool) {
        branches := region ? kc_region_branches() : kc_scalar_metric(true)
        checks := region ? 0 : kc_scalar_metric(false)
        out := kc_ir_snapshot(after, region, branches, checks)
        kc_listing(out, p, int(region ? ListingKind.Region : ListingKind.Scalar))
    }

    fun listing_write(out: int) {
        kc_ir_stdout(out, listing_count != 0)
        listing_count += 1
    }

    fun ir_pretty(run: IrRun, p: int, region: bool) {
        kc_cp_raw(run.scratch, kc_pretty_hir(p, region, run.positions))
        listing_write(run.scratch)
        kc_ir_empty(run.scratch)
    }

    fun ir_heading(run: IrRun, p: int, lowering: &string) {
        out := run.scratch
        kc_ir_empty(out)
        cp_put(out, "fun @{tr_text(kc_hg_identity(p))} \"{cp_escape(tc_text(6, p))}\" {lowering}\n")
        seen: map[string, bool]
        for i in 0..kc_task_procedure(p, 4) {
            target := kc_task_item(10, p, i)
            identity := tr_text(kc_hg_identity(target))
            if seen.has(&identity) {
                continue
            }
            cp_put(out, "  depends @{identity} \"{cp_escape(tc_text(6, target))}\"\n")
            seen[identity] = true
        }
        kc_ir_stdout(out, false)
        kc_ir_empty(out)
    }

    fun ir_checked_key(run: IrRun, p: int) -> int {
        if run.context == 0 {
            return 0
        }
        digest := kc_ir_digest()
        kc_ir_checked_key(digest, run.context, p, ir_written(run.hir))
        return kc_ir_finish(digest)
    }

    fun ir_scalar_base(run: IrRun, p: int) -> int {
        relative := !run.checked && ir_proc(p, IrProcField.Runtime) == 0 && run.stage == IrStage.None
        for i in 0..kc_tc_proc(p, 6) {
            if hg_scalar(kc_tc_parameter(p, i, 0)) == Ssa_No_Type {
                relative = false
            }
        }
        ir_store(p, IrChange.Relative, relative ? 1 : 0)
        return relative ? kc_ts_proc(p, 4, 0) : 0
    }

    // A cached body can supply code and diagnostics. A required proof always
    // goes through the current source and the verified optimized graph.
    fun ir_scalar(run: IrRun, p: int, proof, compare: bool) -> bool {
        dump := run.stage != IrStage.None
        if run.pretty && run.stage == IrStage.Hir {
            ir_pretty(run, p, false)
            return true
        }
        base := ir_scalar_base(run, p)
        if !run.listing && (run.context != 0 || dump) {
            kc_scalar_hir_text(run.hir, base)
        }
        replay := ir_proc(p, IrProcField.Key)
        key := run.listing ? 0 : replay != 0 ? replay : ir_checked_key(run, p)
        if !proof && !run.listing && replay == 0 && key != 0 {
            artifact := ir_load(key)
            if artifact.code != 0 {
                ir_store(p, IrChange.Body, artifact.code)
                ir_store(p, IrChange.Key, key)
                build_metrics.reused += 1
                if dump {
                    ir_heading(run, p, "ssa")
                    kc_cp_raw(run.scratch, ir_artifact_stage(run, artifact))
                    kc_ir_stdout(run.scratch, false)
                }
                return true
            }
        }
        start := ir_timer(run)
        build_metrics.mir_built += 1
        valid := kc_ssa_lower(p)
        ir_charge(run, IrTime.Mir, start)
        if !valid {
            return false
        }
        if compare {
            ir_snapshot(p, false, false)
        }
        if run.listing {
            if run.stage == IrStage.Mir {
                kc_listing(run.raw, p, int(ListingKind.Scalar))
            }
        } else if run.context != 0 || dump {
            kc_scalar_mir_text(run.raw, base, false)
        }
        start = ir_timer(run)
        valid = kc_optimize_ssa(p)
        if valid && analysis_matches(p) {
            analysis.scalar += 1
            analysis.specialized += scalar_meta.specialized
            analysis.removed += scalar_meta.changes.bounds
            analysis.reused += scalar_meta.changes.reused
            if !proof {
                for loop in &mir_verified.induction {
                    if mir_lanes_plan(&mir_verified, loop).ready {
                        analysis.lanes += 1
                    }
                }
            }
        }
        if valid && compare {
            ir_snapshot(p, false, true)
        }
        if valid && proof {
            ir_store(p, IrChange.Proof, kc_prove_mir(p))
        }
        ir_charge(run, IrTime.Optimize, start)
        if !valid {
            return false
        }
        if run.listing {
            if run.stage == IrStage.Optimized {
                kc_listing(run.optimized, p, int(ListingKind.Scalar))
            }
            listing_write(ir_buffer(run))
            return true
        }
        if run.context != 0 || dump {
            kc_scalar_mir_text(run.optimized, base, true)
        }
        // A specialized operation also depends on the callee's body.
        // Replaying a caller-only signature would miss edits to that helper.
        if replay != 0 && (scalar_meta.specialized != 0 || !kc_replay_record(run.scratch, p)) {
            // A checker rewrite changed the replay shape. Publish this version
            // under the complete typed key and discard any partial certificate.
            kc_ir_empty(run.scratch)
            key = ir_checked_key(run, p)
        }
        start = ir_timer(run)
        code := kc_emit_ssa(p, kc_ts_proc(p, 4, 0), base != 0)
        ir_charge(run, IrTime.Emit, start)
        if key != 0 {
            ir_save(key, ir_written(run.scratch), ir_written(run.hir), ir_written(run.raw),
                ir_written(run.optimized), code)
        }
        ir_store(p, IrChange.Body, code)
        ir_store(p, IrChange.Key, key)
        build_metrics.rebuilt += 1
        if dump {
            ir_heading(run, p, "ssa")
            kc_ir_stdout(ir_buffer(run), false)
        }
        return code != 0
    }

    fun ir_region_keys(run: IrRun, p: int, values: bool) -> int {
        digest := kc_ir_digest()
        kc_region_key(digest, run.context, p, ir_written(run.hir))
        key := kc_ir_finish(digest)
        digest = kc_ir_digest()
        kc_region_binding_key(digest, p, key)
        binding := kc_ir_finish(digest)
        ir_store(p, IrChange.Binding, binding)
        if values {
            digest = kc_ir_digest()
            ir_key_text(digest, "kontur-value-unit-v1")
            kc_ir_hash_text(digest, binding)
            for i in 0..ir_proc(p, IrProcField.Layouts) {
                kc_unit_layout(run.scratch, ir_proc(p, IrProcField.Layout, i))
            }
            kc_ir_hash_text(digest, ir_written(run.scratch))
            kc_ir_empty(run.scratch)
            key = kc_ir_finish(digest)
        }
        ir_store(p, IrChange.Region, key)
        return key
    }

    fun ir_restore_region(p, key: int, values: bool) -> bool {
        artifact := ir_load(key, true)
        if artifact.code == 0 || !kc_region_read(artifact.code) {
            return false
        }
        if values {
            certificate := tr_text(artifact.certificate)
            if kf_prefix(&certificate, 0, "KPV1\n") {
                ir_store(p, IrChange.ValueCode, tc_native_text(certificate[5..]))
            }
        }
        kc_region_apply()
        ir_store(p, IrChange.PlanHit, 1)
        build_metrics.region_hits += 1
        return true
    }

    fun ir_save_region(run: IrRun, p, key: int) {
        kc_region_write(run.scratch)
        code := ir_proc(p, IrProcField.ValueCode)
        certificate := kc_hg_identity(p)
        if code != 0 {
            temp := kc_cp_buffer()
            cp_put(temp, "KPV1\n")
            kc_cp_raw(temp, code)
            ir_save_plan(key, ir_written(temp), ir_written(run.scratch))
            kc_cp_release(temp)
            return
        }
        ir_save_plan(key, certificate, ir_written(run.scratch))
    }

    fun ir_region(run: IrRun, p: int, compare: bool) {
        defer kc_region_clear()
        start := ir_timer(run)
        cache := run.context != 0 && run.stage == IrStage.None
        kc_structured_hir(p, cache || (run.stage == IrStage.Hir && !run.pretty) ? run.hir : 0)
        if run.pretty && run.stage == IrStage.Hir {
            ir_pretty(run, p, true)
            return
        }
        values := !run.listing && kc_unit_signature(p, ir_proc(p, IrProcField.LayoutBuffer), run.split)
        if !values {
            ir_store(p, IrChange.ClearLayouts)
        }
        ir_charge(run, IrTime.Hir, start)
        key := 0
        if cache {
            key = ir_region_keys(run, p, values)
            if ir_restore_region(p, key, values) {
                return
            }
        }
        start = ir_timer(run)
        after := cache || run.stage == IrStage.Optimized || compare
        if !kc_verify_mir() {
            ir_fatal("kontur IR: invalid graph for {tc_text(6, p)} at {ci_location(kc_sp_position(2, p))}")
        }
        if compare {
            ir_snapshot(p, true, false)
        }
        build_metrics.region_built += 1
        ir_charge(run, IrTime.Mir, start)
        if run.stage == IrStage.Mir {
            if run.listing {
                kc_listing(run.raw, p, int(ListingKind.Region))
            }
            else {
                kc_region_dump(run.raw)
            }
        }
        start = ir_timer(run)
        if !kc_optimize_region(after || values) {
            ir_fatal("kontur IR: invalid optimized graph for {tc_text(6, p)} at {ci_location(kc_sp_position(2, p))}")
        }
        if compare {
            ir_snapshot(p, true, true)
        }
        ir_charge(run, IrTime.Optimize, start)
        if run.stage == IrStage.Optimized {
            if run.listing {
                kc_listing(run.optimized, p, int(ListingKind.Region))
            }
            else {
                kc_region_dump(run.optimized)
            }
        }
        if values {
            start = ir_timer(run)
            ir_store(p, IrChange.ValueCode, kc_emit_region())
            ir_charge(run, IrTime.Emit, start)
        }
        if cache {
            ir_save_region(run, p, key)
        }
        if run.stage == IrStage.None {
            kc_region_apply()
        }
        else if run.listing {
            listing_write(ir_buffer(run))
        }
        else {
            kc_ir_stdout(ir_buffer(run), false)
        }
    }

    fun ir_external(run: IrRun, p: int) {
        if run.stage == IrStage.None {
            return
        }
        if run.listing {
            kc_listing(run.scratch, p, int(ListingKind.External))
            listing_write(run.scratch)
            return
        }
        ir_heading(run, p, "external")
        if run.stage == IrStage.Hir {
            kc_structured_hir(p, run.hir)
            kc_ir_stdout(run.hir, false)
            kc_region_clear()
        }
    }

    fun ir_procedure(run: IrRun, p: int) {
        proof := cp_prove(p)
        dump := run.stage != IrStage.None
        if !run.active && !dump && run.contracts && !proof {
            return
        }
        if run.requested != 0 && !listing_match(p, tr_text(run.requested)) {
            return
        }
        if kc_tc_proc(p, 5) != 0 {
            ir_reset(run)
            ir_external(run, p)
            return
        }
        if !proof && !dump && ir_library(p) {
            return
        }
        // The storage plan is attached by lowering. Inspect it only after
        // scalar or structured MIR has consumed the same typed body.
        defer {
            if analysis_matches(p) {
                analysis.procedures += 1
                analyze_statement(kc_tc_proc(p, 17), 0)
            }
        }
        if run.scheduled && ir_proc(p, IrProcField.Loops) != 0 {
            // A task can turn an ordinary loop into a yield point.
            ir_store(p, IrChange.Body)
            ir_store(p, IrChange.Key)
            ir_store(p, IrChange.ClearCalls)
        }
        if !proof && !dump && kc_cp_proc(p, 1) != 0 {
            build_metrics.reused += 1
            return
        }
        ir_reset(run)
        compare := kc_cp_proc(p, 10) != 0
        start := ir_timer(run)
        lowered := kc_lower_hir(p, run.checked, run.scheduled, proof)
        ir_charge(run, IrTime.Hir, start)
        emitted := lowered && ir_scalar(run, p, proof, compare)
        if proof && (!emitted || ir_proc(p, IrProcField.Proof) == 0 || kc_cp_proc(p, 1) == 0 || kc_gi_c_name(p) == 0) {
            position := kc_sp_position(2, p)
            location := "{tr_text(kc_ci_file(position))}:{kc_vs_read(4, position, 1)}:{kc_vs_read(4, position, 2)}"
            ir_fatal("{location}: kontur verify: not proven: expected a local scalar SSA function for {tc_text(6, p)}")
        }
        if emitted {
            return
        }
        // A rejected scalar graph cannot leak into a structured report.
        if lowered {
            ir_reset(run)
        }
        if dump && !run.listing {
            ir_heading(run, p, "region")
        }
        ir_region(run, p, compare)
        build_metrics.regions += 1
    }

    fun ir_prepare() {
        run := IrRun{active: ir_settings.active, context: ir_settings.context,
            stage: ir_settings.stage, listing: ir_settings.listing,
            positions: ir_settings.positions, pretty: ir_settings.pretty,
            split: ir_settings.split, scheduled: kc_task_give_on(), checked: kc_gg_checked_math(),
            info: ir_settings.info, comparison: ir_settings.comparison,
            requested: ir_settings.requested, contracts: required_contracts != 0,
            hir: kc_cp_buffer(), raw: kc_cp_buffer(), optimized: kc_cp_buffer(), scratch: kc_cp_buffer()}
        cache_pack_begin()
        if run.scheduled || kc_sp_count(14, 0) != 0 {
            kc_task_mark_waits()
        }
        listing_count = 0
        if run.listing || run.comparison != 0 {
            listing_symbols()
            if run.comparison != 0 {
                ir_select(tr_text(run.comparison))
            }
        } else if run.stage != IrStage.None {
            stage := run.stage == IrStage.Hir ? "hir" : run.stage == IrStage.Mir ? "mir" : "optimized"
            cp_put(run.scratch, "kontur.ir 1 {stage}\n")
            if run.stage == IrStage.Hir {
                kc_hg_module(run.scratch)
            }
            kc_ir_stdout(run.scratch, false)
        }
        for i in 0..cp_count(CpTable.Procedures) {
            ir_procedure(run, cp_item(CpTable.Procedures, i))
        }
        kc_scalar_clear()
        cache_pack_close()
        listing_names.clear()
        listing_targets.clear()
        kc_cp_release(run.hir)
        kc_cp_release(run.raw)
        kc_cp_release(run.optimized)
        kc_cp_release(run.scratch)
        if run.requested != 0 && listing_count == 0 {
            ir_fatal("kontur ir: function not found: {tr_text(run.requested)}")
        }
    }
