// Both embed.program and shader.attach link real entry points, never
// arbitrary host function pointers or strings containing driver source.
struct KgLinked {
    project, program, settings: int
    textured, camera: bool
}

kg_linked: map[string, KgLinked]
kg_approved: map[int, bool]

// These functions consume compiler-generated bindings. A direct call or
// procedure value could otherwise join independently supplied resource slots.
fun kg_internal_call(expression, package_id: int) -> bool {
    name := tc_text(0, expression)
    if name != "bind" && name != "bind_params" && name != "attach_surface" && name != "attach_parameters" {
        return false
    }
    folder := sh_line_path(tr_text(kc_sp_package(package_id, 6)))
    if path_suffix(&folder, "/src/graphics/shader") && (name == "bind" || name == "bind_params") {
        return !kg_approved.has(expression)
    }
    if path_suffix(&folder, "/src/graphics/model") && (name == "attach_surface" || name == "attach_parameters") {
        caller := kc_call_source(kc_tc_expr(expression, 42), 0)
        return caller == 0 || sh_line_path(tr_text(kc_sp_package(caller, 6))) != "{sh_line_path(tr_text(kc_path_parent(kc_sp_package(package_id, 6))))}/shader"
    }
    return false
}

fun kg_argument(e: int, stage: &string) -> string {
    if e == 0 || tc_expr_kind(e) != ExprKind.Ident || tc_text(1, e).len != 0 {
        if e != 0 {
            tc_error(e, (kc_english() ? "Specify a function marked @{stage} from this module" : "Укажите имя функции @{stage} из этого модуля"))
        }
        return ""
    }
    return tc_text(0, e)
}

fun kg_find_unit(origin: int, name: &string) -> int {
    caller := kc_tc_expr(origin, 42)
    path := tr_text(kc_call_source(caller, 3))
    if current := kg_paths.get(&path) {
        if kg_units[current].module.names.has(name) {
            return current
        }
    }
    match := -1
    owner := kc_call_source(caller, 0)
    if owner != 0 {
        for i in 0..kc_sp_count(1, owner) {
            file := kc_sp_file(kc_sp_item(1, owner, i))
            if index := kg_paths.get(tr_text(kc_call_source(file, 3))) {
                if kg_units[index].module.names.has(name) {
                    if match >= 0 {
                        tc_error(origin, (kc_english() ? "GPU function {name} is declared in multiple files" : "Функция GPU {name} объявлена в нескольких файлах"))
                        return -1
                    }
                    match = index
                }
            }
        }
    }
    if match < 0 {
        tc_error(origin, (kc_english() ? "No GPU function named {name} with the required attribute" : "Не найдена функция GPU {name} с нужным атрибутом"))
    }
    return match
}

fun kg_lower_pair(m: *KgModule, bodies: &list[KgBody], vs, fs: int, attached: bool) -> KgLinked {
    frag := m.functions[fs].clone()
    if frag.stage != "fragment" || frag.args.len == 0 {
        kg_error(*m, (kc_english() ? "Specify an @fragment function with an input parameter" : "Укажите функцию @fragment с входным параметром"), frag.line)
        return {}
    }
    if vs >= 0 && !kg_pair(*m, vs, fs) {
        return {}
    }
    vert := KgFunction{stage: "vertex", name: "kontur_default_vertex", line: frag.line}
    vertex: string
    if vs >= 0 {
        vert = m.functions[vs].clone()
        stage := KgStage{attached: attached}
        vertex = kg_stage_code(*m, bodies, vs, *stage)
    } else {
        if !attached {
            kg_error(*m, (kc_english() ? "embed.program requires @vertex" : "embed.program требует @vertex"))
            return {}
        }
        if frag.name == vert.name {
            vert.name = "kontur_mesh_vertex"
        }
        vertex = kg_default_vertex(*m, &frag)
    }
    if m.failed {
        return {}
    }
    stage := KgStage{attached: attached}
    fragment := kg_stage_code(*m, bodies, fs, *stage, vs)
    if m.failed {
        return {}
    }
    key := "kontur-pair-v1:{kg_identity(m.file, &vertex)}:{kg_identity(m.file, &fragment)}"
    kg_directory(m.project, kg_identity(m.file, &key))
    kg_publish(*m, &vert, &vertex)
    kg_publish(*m, &frag, &fragment)
    kg_program(m, frag.name, vert.name, frag.name, "", frag.line)
    return KgLinked{project: m.project, program: sh_program(m.project, frag.name), textured: stage.textured}
}

fun kg_pair_in_unit(unit: *KgUnit, vs, fs: int, attached: bool) -> KgLinked {
    project := kc_sh_allocate(0)
    path := unit.module.file
    kc_sh_write(project, 0, 0, path)
    file := kc_sh_allocate(1)
    kc_sh_write(file, 1, 0, path)
    kc_sh_write(project, 0, 2, file)
    unit.module.project = project
    unit.module.failed = false
    pair := kg_lower_pair(*unit.module, &unit.bodies, vs, fs, attached)
    if unit.module.failed {
        return KgLinked{project: project}
    }
    return pair
}

fun kg_link_pair(e, vertex, fragment: int, attached: bool) -> KgLinked {
    if fragment == 0 || (!attached && vertex == 0) {
        tc_error(e, (kc_english() ? "Specify a pair of @vertex and @fragment stages" : "Укажите пару @vertex и @fragment"))
        return {}
    }
    name := kg_argument(fragment, "fragment")
    vname := vertex == 0 ? "" : kg_argument(vertex, "vertex")
    if name.len == 0 || (vertex != 0 && vname.len == 0) {
        return {}
    }
    id := kg_find_unit(fragment, &name)
    if id < 0 {
        return {}
    }
    fs := kg_units[id].module.names.get(&name) or -1
    vs := kg_units[id].module.names.get(&vname) or -1
    if vertex != 0 && vs < 0 {
        tc_error(vertex, (kc_english() ? "@vertex {vname} and @fragment {name} must be in the same file" : "Функции @vertex {vname} и @fragment {name} должны быть в одном файле"))
        return {}
    }
    key := "{id}:{vs}:{fs}:{attached}"
    if cached := kg_linked.get(&key) {
        return cached
    }
    linked := kg_pair_in_unit(*kg_units[id], vs, fs, attached)
    if eb_report(e, linked.project) || linked.program == 0 {
        return {}
    }
    if attached {
        for field in &kg_units[id].module.functions[fs].args {
            if field.role == "uniform" {
                reference := ast_named(ExprKind.Ident, ast_expression_at(e), field.ty)
                linked.settings = kc_typecheck_shader_layout(reference)
                if linked.settings != 0 {
                    _ = sh_uniform_layout(linked.settings, e)
                }
            }
        }
        when build.os != "web" {
            if !sn_program(linked.project, linked.program) {
                if !eb_report(e, linked.project) {
                    tc_error(e, (kc_english() ? "Could not link the mesh shader program" : "Не удалось связать программу для меша"))
                }
                return {}
            }
            vs_block := sh_block(linked.project, sh_text(linked.program, 3, 1))
            fs_block := sh_block(linked.project, &name)
            vs_root := sh_read(vs_block, 2, 6)
            fs_root := sh_read(fs_block, 2, 6)
            linked.camera = kc_jv_count(jv_get(vs_root, "ubos")) != 0
            linked.textured = kc_jv_count(jv_get(fs_root, "separate_images")) != 0
            if linked.settings != 0 && kc_jv_count(jv_get(fs_root, "ubos")) == 0 {
                tc_error(e, (kc_english() ? "The fragment does not read the uniform parameter. Use it or remove it" : "Параметры uniform не используются во фрагменте. Уберите параметр или используйте его"))
                return {}
            }
        }
    }
    kg_linked[key] = linked
    return linked
}

fun kg_program_call(e: int, pair: &KgLinked, target: &string) -> int {
    position := ast_expression_at(e)
    module := ast_call(position, ast_named(ExprKind.Ident, position, "#embedded_shader"))
    tc_set_call_kind(module, CallKind.EmbedProgram)
    for i in 0..3 {
        kc_eb_program_id(module, i, -1)
    }
    options := EbOptions{fragment: pair.settings}
    t := tc_reflect_text(e, tc_native_text(target))
    kc_tc_expr_set(module, 2, eb_link(module, pair.project, pair.program, t, &options))
    return module
}

fun kg_backend(e: int, alias: &string, pair: &KgLinked) -> int {
    position := ast_expression_at(e)
    choose := ast_named(ExprKind.Ident, position, "choose")
    kc_tc_expr_set(choose, 62, tc_native_text(alias))
    call := ast_call(position, choose)
    seen: map[string, bool]
    for backend in & {"vulkan", "gl", "gl2", "gles", "gles2", "webgl2", "webgl1", "d3d11", "d3d12", "metal", "webgpu"} {
        if tr_text(build_flag("renderer_{backend}")) != "true" {
            continue
        }
        target := eb_default_target(sh_store(backend))
        slot := backend == "d3d11" ? "hlsl50" : backend == "d3d12" ? "dxil" :
        backend == "metal" || backend == "webgpu" ? "fallback" : target.clone()
        if !seen.has(&slot) {
            seen[slot.clone()] = true
            arg := kg_program_call(e, pair, &target)
            kc_ga_push_named(call, arg, tc_native_text(&slot))
        }
    }
    if kc_tc_expr(call, 12) == 0 {
        return kg_program_call(e, pair, eb_default_target(conditional_flag("renderer")))
    }
    if kc_tc_expr(call, 12) == 1 {
        return kc_tc_item(0, call, 0)
    }
    return call
}

fun kg_bool(origin: int, value: bool) -> int {
    literal := ast_like(ExprKind.Boolean, origin)
    kc_tc_expr_set(literal, 31, value ? 1 : 0)
    return literal
}

fun kg_attach(e, callee, wanted: int, alias: &string) -> int {
    mesh, renderer, vertex, fragment, params := 0, 0, 0, 0, 0
    seen: map[string, bool]
    for i in 0..kc_tc_expr(e, 12) {
        arg := kc_tc_item(0, e, i)
        key := eb_key(e, i)
        if key == "" && i < 2 {
            if i == 1 {
                renderer = mesh
            }
            mesh = arg
        } else if seen.has(&key) {
            tc_error(arg, (kc_english() ? "shader.attach: duplicate argument {key}" : "shader.attach: аргумент {key} указан дважды"))
        } else {
            seen[key.clone()] = true
            switch key {
            case "vertex":
                vertex = arg
            case "fragment":
                fragment = arg
            case "params":
                params = arg
            default:
                tc_error(arg, "shader.attach(mesh, vertex: project, fragment: paint, params: settings)")
            }
        }
    }
    if mesh == 0 || fragment == 0 {
        tc_error(e, (kc_english() ? "shader.attach: supply a mesh and fragment: function_name" : "shader.attach: укажите меш и fragment: имя_функции"))
        return builtins.int_id
    }
    pair := kg_link_pair(e, vertex, fragment, true)
    if pair.program == 0 {
        return builtins.int_id
    }
    if (params == 0) != (pair.settings == 0) {
        tc_error(e, pair.settings == 0 ? (kc_english() ? "shader.attach: this fragment takes no uniform" : "shader.attach: фрагмент не принимает uniform") : (kc_english() ? "shader.attach: supply params of type {tc_name(pair.settings)}" : "shader.attach: укажите params типа {tc_name(pair.settings)}"))
        return builtins.int_id
    }
    if params != 0 {
        actual := ti_unview(kc_typecheck_expr(params, pair.settings))
        if actual != pair.settings {
            tc_error(params, (kc_english() ? "shader.attach: params type {tc_name(actual)} differs from uniform type {tc_name(pair.settings)}" : "shader.attach: тип params {tc_name(actual)} не совпадает с uniform {tc_name(pair.settings)}"))
            return builtins.int_id
        }
    }
    code := kg_backend(e, alias, &pair)
    kg_approved[callee] = true
    kc_tc_expr_set(callee, 60, tc_native_text(params != 0 ? "bind_params" : "bind"))
    kc_ga_truncate(e, 0)
    if renderer != 0 {
        kc_ga_push_named(e, renderer, tc_native_text(""))
    }
    kc_ga_push_named(e, mesh, tc_native_text(""))
    kc_ga_push_named(e, code, tc_native_text(""))
    kc_ga_push_named(e, kg_bool(e, pair.textured), tc_native_text(""))
    if params != 0 {
        kc_ga_push_named(e, params, tc_native_text(""))
    }
    kc_ga_push_named(e, kg_bool(e, vertex != 0), tc_native_text("custom_vertex"))
    kc_ga_push_named(e, kg_bool(e, pair.camera), tc_native_text("camera"))
    return kc_typecheck_call(e, wanted)
}
