fun cp_frame_params(output, procedure: int, group: bool) {
    count := kc_tc_proc(procedure, 6)
    if group {
        cp_put(output, "k_Chan *g, k_Group *gs")
    } else if count == 0 {
        cp_put(output, "void")
    }
    for i in 0..count {
        if i > 0 || group {
            cp_put(output, ", ")
        }
        cp_put(output, "{cp_type(kc_tc_parameter(procedure, i, 0))} a{i}")
    }
}

fun cp_release_reader(output, procedure, i: int, field: &string, stepped: bool) {
    t := kc_tc_parameter(procedure, i, 0)
    if kc_tc_parameter(procedure, i, 1) == int(ParameterMode.Read) && tc_shared_handle(t) {
        indent := stepped ? "\t\t" : "\t"
        cp_put(output, "{indent}{cp_drop(t)}(&f->{field});\n")
    }
}

// A suspended task resumes at a case in its step function. Only storage
// crossing a yield lives in the frame. Keep the original names for calls
// that use the ordinary procedure ABI.
fun cp_steps(output, later, procedure: int, name: &string) {
    cg_begin(kc_cp_buffer(), procedure, false, true)
    cg_frame_fields.clear()
    cg_frame_temps.clear()
    original: list[int]
    for i in 0..kc_task_procedure(procedure, 7) {
        symbol := kc_task_item(14, procedure, i)
        old := kc_ob_read(3, symbol, 6)
        original.push(old)
        id := tr_text(old)
        if id == "" {
            id = "x"
        }
        kc_ob_write(3, symbol, 6, tc_native_text("fr->v{i}_{id}"))
    }
    members := cg.fields
    fields: list[string]
    for i in 0..kc_tc_proc(procedure, 6) {
        symbol := kc_tc_item(4, procedure, i)
        member := tr_text(kc_ob_read(3, symbol, 6))
        field := member[4..].clone()
        cg_frame_fields[field] = true
        cp_put(members, "\t{cp_type(kc_tc_parameter(procedure, i, 0))} {field};\n")
        fields.push(field)
    }
    _ = cp_emit_scoped(procedure)
    waits := cg.waits != 0
    cp_put(output, "typedef struct {{\n")
    if waits {
        cp_put(output, "\tk_Wait _w;\n")
    } else if kc_cp_length(cg.fields) == 0 {
        cp_put(output, "\tu8 _empty;\n")
    }
    if kc_cp_length(cg.sends) != 0 {
        cp_put(output, "\tunion {{\n")
        kc_cp_copy(output, cg.sends)
        cp_put(output, "\t}} _send;\n")
    }
    kc_cp_copy(output, members)
    cp_put(output, "}} k__sframe_{name};\n")
    cp_put(later, "static int k__sbody_{name}(k__sframe_{name} *fr) {{\n")
    when build.os != "web" {
        measure_function(later, procedure, step: true)
    }
    if waits {
        cp_put(later, "\tswitch (fr->_w.w.st) {{\n\tcase 0:;\n")
    }
    kc_cp_copy(later, cg.output)
    if waits {
        cp_put(later, "\t}}\n")
    }
    cp_put(later, "\treturn 1;\n}}\n")
    for i in 0..original.len {
        kc_ob_write(3, kc_task_item(14, procedure, i), 6, original[i])
    }
    cg_end()
    cg_frame_fields.clear()
    cg_frame_temps.clear()

    cp_put(output, "static int k__stask_{name}(void *p);\n")
    cp_put(later, "static int k__stask_{name}(void *p) {{\n\tk__sframe_{name} *f = (k__sframe_{name} *)p;\n\tint done = k__sbody_{name}(f);\n\tif (done) {{\n")
    for i in 0..fields.len {
        cp_release_reader(later, procedure, i, fields[i], true)
    }
    cp_put(later, "\t}}\n\treturn done;\n}}\n")
    cp_put(output, "static void k__start_{name}(")
    cp_frame_params(output, procedure, false)
    cp_put(output, ") {{\n\tk__sframe_{name} *f = (k__sframe_{name} *)k_frame_new_step(sizeof *f);\n")
    for i in 0..fields.len {
        cp_put(output, "\tf->{fields[i]} = a{i};\n")
    }
    cp_put(output, "\tk_task_run_step(k__stask_{name}, f);\n}}\n")
}

// A group always records completion. A returned future owns its result
// and any error, so the group's notification never duplicates the payload.
fun cp_frame(output, procedure: int, name: &string, as_task, group, future: bool) {
    kind := group ? "gtask" : future ? "rtask" : as_task ? "task" : "thread"
    frame := "k__{kind}frame_{name}"
    count := kc_tc_proc(procedure, 6)
    result := kc_tc_proc(procedure, 1)
    returns := (!as_task || future) && result != builtins.void_id
    tagged := group && !future && tc_kind(result) == TcTypeKind.Result
    payload := returns ? "{cp_type(result)} result" : "char _none"
    cp_put(output, "typedef struct {{ {payload};")
    for i in 0..count {
        cp_put(output, " {cp_type(kc_tc_parameter(procedure, i, 0))} a{i};")
    }
    if group {
        cp_put(output, " k_Chan *g; k_Group *gs;")
    }
    if future {
        cp_put(output, " k_Chan *res;")
    }
    cp_put(output, " }} {frame};\n")
    if as_task {
        cp_put(output, "static void k__{kind}_{name}(void *p) {{\n")
    } else {
        cp_put(output, "static void *k__thread_{name}(void *p) {{\n\tk_crash_stack();\n")
    }
    cp_put(output, "\t{frame} *f = ({frame} *)p;\n")
    if group {
        cp_put(output, "\tk_Error e = {{0}};\n\tk_group_enter(f->gs);\n")
    }
    cp_put(output, "\t")
    if returns {
        cp_put(output, "f->result = ")
    } else if group && !future && result == builtins.error_id {
        cp_put(output, "e = ")
    } else if tagged {
        cp_put(output, "{cp_type(result)} group_result = ")
    }
    cp_put(output, "{name}(")
    for i in 0..count {
        if i > 0 {
            cp_put(output, ", ")
        }
        cp_put(output, "f->a{i}")
    }
    cp_put(output, ");\n")
    if tagged {
        cp_put(output, "\tif (!group_result.ok) {{ e.set = true; e.msg = group_result.data.error; }}\n")
    }
    for i in 0..count {
        cp_release_reader(output, procedure, i, "a{i}", false)
    }
    handle: string = "void"
    if future {
        ft := ti_type(TcTypeKind.Future, result)
        handle = cp_type(ft)
        cp_put(output, "\tk_chan_send(f->res, &f->result, \"task\");\n\t{handle} h = {{f->res}};\n\t{cp_drop(ft)}(&h);\n")
    } else if !as_task {
        handle = cp_type(ti_type(TcTypeKind.Thread, result))
    }
    if group {
        cp_put(output, "\tk_group_leave();\n\tk_group_unref(f->gs);\n\tk_chan_send(f->g, &e, \"group\");\n\tif (k_chan_unref(f->g)) k_chan_free(f->g);\n")
    }
    if as_task {
        cp_put(output, "\tk_frame_free(f, sizeof *f);\n}}\n")
    } else {
        cp_put(output, "\tk_temp_release();\n")
        if cp_flag(CpFlag.Tasks) {
            cp_put(output, "\tk_threads_end();\n")
        }
        cp_put(output, "\tk_small_release();\n\treturn 0;\n}}\n")
    }
    start := group ? "gstart" : future ? "rstart" : as_task ? "start" : "run"
    cp_put(output, "static {handle} k__{start}_{name}(")
    cp_frame_params(output, procedure, group)
    if as_task {
        cp_put(output, ") {{\n\t{frame} *f = ({frame} *)k_frame_new(sizeof *f);\n")
    } else {
        cp_put(output, ") {{\n\t{frame} *f = ({frame} *)k_alloc(sizeof *f);\n\tmemset(f, 0, sizeof *f);\n")
    }
    for i in 0..count {
        cp_put(output, "\tf->a{i} = a{i};\n")
    }
    if group {
        cp_put(output, "\tf->g = k_chan_ref(g);\n\tf->gs = k_group_ref(gs);\n")
    }
    if future {
        cp_put(output, "\tf->res = k_chan_new(sizeof({cp_type(result)}), 1, \"task\");\n\t{handle} h = {{k_chan_ref(f->res)}};\n")
    }
    if as_task {
        cp_put(output, "\tk_task_run(k__{kind}_{name}, f);\n")
        if future {
            cp_put(output, "\treturn h;\n")
        }
    } else {
        cp_put(output, "\t{handle} j = {{0}};\n\tj.frame = f;\n")
        if cp_flag(CpFlag.Tasks) {
            cp_put(output, "\tk_threads_begin();\n")
        }
        cp_put(output, "\tk_thread_start(&j.th, k__thread_{name}, f);\n\tj.live = true;\n\treturn j;\n")
    }
    cp_put(output, "}}\n")
}

fun cp_frames(output, steps: int) {
    count := kc_sp_count(14, 0)
    if count > 0 || kc_task_give_on() {
        kc_task_mark_waits()
    }
    done: map[int, int]
    for i in 0..count {
        record_handle := kc_sp_item(12, 0, i)
        procedure := kc_sf_thread(record_handle, 0)
        as_task := kc_sf_thread(record_handle, 1) != 0
        group := kc_sf_thread(record_handle, 2) != 0
        future := kc_sf_thread(record_handle, 3) != 0
        bit := group ? 4 : future ? 8 : as_task ? 2 : 1
        previous := done.get(procedure) or 0
        if (previous & bit) != 0 {
            continue
        }
        done[procedure] = previous | bit
        name := cp_name(CpName.Procedure, procedure)
        if as_task && !group && !future && kc_task_procedure(procedure, 9) != 0 {
            cp_steps(output, steps, procedure, &name)
        } else {
            cp_frame(output, procedure, &name, as_task, group, future)
        }
    }
}

