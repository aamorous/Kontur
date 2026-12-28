// Procedure emission shares only immutable input across worker processes.
// Helpers always precede bodies. Both streams follow declaration order.
@safe extern fun kc_cp_capture(output, first, name: int)

@safe extern fun kc_cp_budget(steps: int) -> int

@safe extern fun kc_cp_jobs() -> int

@safe extern fun kc_cp_worker_open(slot: int) -> int

@safe extern fun kc_cp_worker_child(worker: int) -> bool

@safe extern fun kc_cp_worker_progress(worker, index: int)

@safe extern fun kc_cp_worker_finish(worker, output: int)

@safe extern fun kc_cp_worker_wait(worker, slot: int) -> bool

@safe extern fun kc_cp_worker_read(worker, output: int, bodies: bool) -> bool

@safe extern fun kc_cp_worker_close(worker: int)

@safe extern fun kc_cp_worker_error()

cp_emitting_runtime: bool

fun cp_one(output, procedure: int) {
    when build.os != "web" {
        if kc_cp_proc(procedure, 10) != 0 {
            first := kc_cp_length(output)
            kc_cp_body(output, procedure)
            name := tr_text(kc_gi_c_name(procedure))
            if kc_cp_proc(procedure, 1) == 0 {
                if kc_cp_proc(procedure, 3) != 0 {
                    name = "k_compact_{name}"
                } else if kc_cp_scalar(procedure) {
                    name = "k_scalar_{name}"
                }
            }
            kc_cp_capture(output, first, tc_native_text(&name))
            return
        }
        fragment := kc_cp_proc(procedure, 11)
        if fragment != 0 {
            kc_cp_raw(kc_cp_helpers(), kc_cp_proc(procedure, 12))
            kc_cp_raw(output, fragment)
            return
        }
        if kc_cp_proc(procedure, 13) != 0 {
            // A private budget keeps constant evaluation independent of jobs.
            first := kc_cp_length(output)
            helpers := kc_cp_length(kc_cp_helpers())
            prior := kc_cp_budget(0)
            kc_cp_body(output, procedure)
            _ = kc_cp_budget(prior)
            ir_fragment_save(kc_cp_proc(procedure, 13), output, first, helpers)
            return
        }
    }
    kc_cp_body(output, procedure)
}

fun cp_emit_one(output, procedure: int) {
    prior := cp_emitting_runtime
    cp_emitting_runtime = kc_cp_proc(procedure, 4) != 0
    cp_one(output, procedure)
    cp_emitting_runtime = prior
}

fun cp_body_boundary(output: int) {
    if cp_flag(CpFlag.Hot) {
        cp_put(output, "\n#line 1 \"KONTUR_HOT_BODIES\"\ntypedef int KONTUR_HOT_BODIES_BOUNDARY;\n#undef K_STR\n")
        cp_put(output, "#define K_STR(s) ((k_str){{kh_auto_literal((const u8 *)(s), sizeof(s)-1), (k_int)(sizeof(s)-1)}})\n")
    }
}

fun cp_bodies_serial(output, program: int, work: &list[int]) {
    bodies := kc_cp_buffer()
    for index in &work {
        p := cp_item(CpTable.Procedures, index)
        pkg := kc_tc_proc(p, 4)
        user := cp_flag(CpFlag.Readable) && pkg != 0 && kc_sp_package(pkg, 0) == 0
        cp_emit_one(user ? program : bodies, p)
    }
    kc_cp_copy(output, kc_cp_helpers())
    cp_body_boundary(output)
    kc_cp_copy(output, bodies)
    kc_cp_release(bodies)
}

fun cp_bodies_parallel(output, jobs: int, work: &list[int]) {
    workers: list[int]
    valid := true
    for j in 0..jobs {
        worker := kc_cp_worker_open(j)
        if worker == 0 {
            valid = false
            break
        }
        if kc_cp_worker_child(worker) {
            bodies := kc_cp_buffer()
            first := work.len * j / jobs
            end := work.len * (j + 1) / jobs
            for i in first..end {
                index := work[i]
                kc_cp_worker_progress(worker, index)
                cp_emit_one(bodies, cp_item(CpTable.Procedures, index))
            }
            kc_cp_worker_finish(worker, bodies)
            return
        }
        workers.push(worker)
    }
    // Always join every started child, even after an earlier failure.
    for j, worker in &workers {
        if !kc_cp_worker_wait(worker, j) {
            valid = false
        }
    }
    if valid {
        kc_cp_copy(output, kc_cp_helpers())
        for phase in 0..2 {
            if phase == 1 {
                cp_body_boundary(output)
            }
            for worker in &workers {
                if !kc_cp_worker_read(worker, output, phase == 1) {
                    valid = false
                    break
                }
            }
            if !valid {
                break
            }
        }
    }
    for worker in &workers {
        kc_cp_worker_close(worker)
    }
    if !valid {
        kc_cp_worker_error()
    }
}

fun cp_bodies(output, program: int) {
    when build.os != "web" {
        fragment_prepare(output)
    }
    work: list[int]
    for i in 0..cp_count(CpTable.Procedures) {
        p := cp_item(CpTable.Procedures, i)
        if kc_tc_proc(p, 5) == 0 && !cp_omit(p) {
            work.push(i)
        }
    }
    // Keep diagnostics and the selected comparison body in the parent.
    jobs := 1
    if !cp_flag(CpFlag.CopyLog) && !cp_flag(CpFlag.Readable) && !cp_flag(CpFlag.Comparing) {
        limit := kc_cp_jobs()
        useful := work.len / 64
        jobs = limit < useful ? limit : useful
    }
    if jobs > 1 {
        cp_bodies_parallel(output, jobs, &work)
    } else {
        cp_bodies_serial(output, program, &work)
    }
}
