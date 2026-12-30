// File IO and the byte arrays live in the compiler arena. All paths, options,
// stage contracts and diagnostics are decided here before invoking a tool.
@safe extern fun kc_eb_program_id(expression, part, index: int)

@safe extern fun kc_eb_engine(path, origin: int) -> int

@safe extern fun kc_eb_job(expression, vertex, settings, push, input: int) -> int

@safe extern fun kc_eb_store(path, data, size: int) -> int

@safe extern fun kc_eb_equal(index, data, size: int) -> bool

@safe extern fun kc_eb_same_text(data, size: int, text: ptr[u8], count: int) -> bool

struct EbOptions {
    vertex, settings, fragment, push: int
    target, stage, name: int
}

fun eb_default_target(renderer_id: int) -> string {
    os := tc_text(13, 0)
    renderer := tr_text(renderer_id)
    switch renderer {
    case "gl":
        return "glsl330"
    case "gl2":
        return "glsl120"
    case "gles2", "webgl1":
        return "essl100"
    case "gles", "webgl2":
        return "essl300"
    case "vulkan":
        return "spirv"
    case "d3d12":
        return tr_text(conditional_flag("d3d12_dxbc")) == "true" ? "dxbc" : "dxil"
    case "webgpu":
        return "wgsl"
    case "noop":
        return "reflect"
    }
    if renderer == "d3d11" || (renderer == "native" && os == "windows") {
        when build.os != "web" {
            return st_resolve("fxc").path != 0 ? "dxbc" : "hlsl50"
        } else {
            return "hlsl50"
        }
    }
    if renderer == "metal" || (renderer == "native" && (os == "macos" || os == "ios")) {
        return tr_text(conditional_flag("metal_binary")) == "true" ? "metallib" : "msl"
    }
    return os == "web" || os == "android" || os == "ios" ? "essl300" : "glsl330"
}

fun eb_key(e, index: int) -> string {
    if index < kc_tc_expr(e, 35) {
        return tc_text(18, e, index)
    }
    return ""
}

fun eb_literal(arg: int, purpose: &string) -> bool {
    _ = kc_typecheck_expr(arg, builtins.text_view)
    if kc_tc_expr(arg, 9) != 0 || tc_expr_kind(arg) != ExprKind.String {
        tc_error(arg, "embed: {purpose} must be a literal without interpolation")
        return false
    }
    return true
}

fun eb_inline(arg, stage: int) -> int {
    formula := kc_shader_formula(arg, stage)
    if formula == 0 {
        return 0
    }
    text := tr_text(formula)
    directory := sh_filesystem(2, sh_filesystem(7), sh_store("shader-inline"))
    _ = sh_filesystem(8, directory)
    path := sh_filesystem(2, directory, sh_store("{sh_hash(&text):016x}.glsl"))
    sh_atomic_file(path, &text)
    saved := sh_filesystem(4, path)
    matches := false
    unsafe {
        matches = kc_eb_same_text(sh_read(saved, 6, 0), sh_read(saved, 6, 1), ptr[u8](text), text.len)
    }
    if !matches {
        tc_error(arg, "embed: invalid cached shader source {tr_text(path)}")
        return 0
    }
    return path
}

fun eb_directory(e: int) -> int {
    parent := sh_filesystem(1, kc_call_source(kc_tc_expr(e, 42), 3))
    return tr_text(parent).len > 0 ? parent : sh_store(".")
}

fun eb_path(e: int, relative: &string) -> int {
    path := sh_store(relative)
    if sh_starts(relative, "/") || (relative.len > 1 && relative[1] == ':') {
        return path
    }
    return sh_filesystem(2, eb_directory(e), path)
}

fun eb_report(e, project: int) -> bool {
    count := sh_read(project, 0, 5)
    for i in 0..count {
        file := tr_text(sh_read(project, 7, 0, i))
        line := sh_read(project, 7, 1, i)
        message := tr_text(sh_read(project, 7, 2, i))
        tc_error(e, "{file}:{line}: {message}")
    }
    return count > 0
}

fun eb_program(e: int) -> int {
    tc_set_call_kind(e, CallKind.EmbedProgram)
    for part in 0..3 {
        kc_eb_program_id(e, part, -1)
    }
    result := ti_shader_program()
    count := kc_tc_expr(e, 12)
    pair := count > 1 && tc_expr_kind(kc_tc_item(0, e, 0)) == ExprKind.Ident
    if count == 0 || (!pair && tc_expr_kind(kc_tc_item(0, e, 0)) != ExprKind.String) {
        tc_error(e, (kc_english() ? "embed.program expects a .k file or an @vertex and @fragment pair" : "embed.program: ожидается файл .k или пара функций @vertex и @fragment"))
        return result
    }
    name := 0
    target := 0
    layout: EbOptions
    seen: map[string, bool]
    first := pair ? 2 : 1
    for i in first..count {
        key := eb_key(e, i)
        arg := kc_tc_item(0, e, i)
        if key.len == 0 && i == 1 {
            key = "name"
        }
        if seen.has(key) {
            tc_error(arg, "embed.program: {key} specified twice")
            continue
        }
        seen[key] = true
        switch key {
        case "name", "target":
            if tc_expr_kind(arg) != ExprKind.String {
                tc_error(arg, "embed.program: {key} must be a string literal")
            } else if key == "name" {
                name = sh_store(tc_text(2, arg))
            } else {
                target = arg
            }
        case "vertex":
            layout.vertex = kc_typecheck_shader_layout(arg)
        case "uniform":
            layout.settings = kc_typecheck_shader_layout(arg)
        case "fragment_uniform":
            layout.fragment = kc_typecheck_shader_layout(arg)
        case "push":
            layout.push = kc_typecheck_shader_layout(arg)
        default:
            tc_error(arg, "embed.program: unknown parameter {key}")
        }
    }
    file := kc_tc_item(0, e, 0)
    if pair {
        if name != 0 || eb_key(e, 0).len != 0 || eb_key(e, 1).len != 0 {
            tc_error(e, (kc_english() ? "embed.program: provide two positional functions without name" : "embed.program: укажите две функции по порядку, без name"))
            return result
        }
        linked := kg_link_pair(e, file, kc_tc_item(0, e, 1), false)
        if linked.program == 0 {
            return result
        }
        return eb_link(e, linked.project, linked.program, target, &layout)
    }
    if eb_key(e, 0) == "source" {
        tc_error(e, (kc_english() ? "embed.program: raw GLSL was removed. Define @vertex and @fragment in Kontur" : "embed.program: исходный GLSL удалён, объявите @vertex и @fragment на Контуре"))
        return result
    }
    if !eb_literal(file, "path") {
        return result
    }
    text := tc_text(2, file)
    path := sh_starts(&text, "engine:") ? kc_eb_engine(sh_store(&text), file) : eb_path(e, &text)
    if path == 0 || kc_error_count() != 0 {
        return result
    }
    project := sh_project_load(path)
    if eb_report(e, project) {
        return result
    }
    if name == 0 && sh_read(project, 0, 4, -1) == 1 {
        name = sh_read(sh_read(project, 0, 4, 0), 3, 0)
    }
    program := name == 0 ? 0 : sh_program(project, tr_text(name))
    if program == 0 {
        suffix := name == 0 ? "" : ": {tr_text(name)}"
        tc_error(e, (kc_english() ? "embed.program: specify the name of the @fragment or @compute function{suffix}" : "embed.program: укажите имя @fragment или @compute{suffix}"))
        return result
    }
    return eb_link(e, project, program, target, &layout)
}

// A shared vertex stage can occur in dozens of checked pairs. Intern the
// emitted module once per compilation and backend, after checking layouts.
eb_program_stages: map[string, int]

fun eb_link(e, project, program, target: int, layout: &EbOptions) -> int {
    result := ti_shader_program()
    when build.os != "web" {
        if !sn_program(project, program) {
            if !eb_report(e, project) {
                tc_error(e, "embed.program: missing shader stage")
            }
            return result
        }
        sl_program(e, project, program, layout)
        if kc_error_count() != 0 {
            return result
        }
    } else {
        tc_error(e, (kc_english() ? "embed.program: shader compilation requires the desktop compiler" : "embed.program: компиляция шейдеров доступна в настольном компиляторе"))
        return result
    }
    for part in 0..3 {
        stage := sh_text(program, 3, part + 1)
        if stage.len == 0 {
            continue
        }
        block := sh_block(project, &stage)
        if block == 0 || sh_read(block, 2, 5) == 0 {
            tc_error(e, "embed.program: missing shader stage {stage}")
            return result
        }
        resolved := target != 0 ? tc_text(2, target) : eb_default_target(conditional_flag("renderer"))
        if part == 2 && target == 0 && conditional_flag("renderer") == 0 {
            resolved = "spirv"
        }
        identity := "{sh_text(block, 2, 5)}|{resolved}"
        if index := eb_program_stages.get(&identity) {
            kc_eb_program_id(e, part, index)
            continue
        }
        when build.os != "web" {
            if resolved == "reflect" && part != 2 {
                if json := sn_reflection.get(sh_text(block, 2, 5)) {
                    index := eb_intern(sh_store(&identity), json, kc_cv_text_size(json))
                    eb_program_stages[identity] = index
                    kc_eb_program_id(e, part, index)
                    continue
                }
            }
        }
        call := ast_like(ExprKind.Call, e)
        kc_ga_push_named(call, tc_reflect_text(e, sh_read(block, 2, 5)), sh_store(""))
        if target != 0 {
            kc_ga_push_named(call, target, sh_store("target"))
        }
        _ = eb_file(call, "shader", sh_store(sh_stage(block)))
        if kc_error_count() != 0 {
            return result
        }
        eb_program_stages[identity] = kc_tc_expr(call, 17)
        kc_eb_program_id(e, part, kc_tc_expr(call, 17))
    }
    return result
}

fun eb_options(e: int) -> EbOptions {
    options: EbOptions
    seen: map[string, bool]
    for i in 1..kc_tc_expr(e, 12) {
        key := eb_key(e, i)
        arg := kc_tc_item(0, e, i)
        duplicate := seen.has(key)
        seen[key] = true
        switch key {
        case "target", "stage", "name":
            if duplicate || tc_expr_kind(arg) != ExprKind.String {
                tc_error(arg, (kc_english() ? "embed.shader: {key} expects one quoted string" : "embed.shader: {key} — одна строка в кавычках"))
                continue
            }
            value := sh_store(tc_text(2, arg))
            if key == "target" {
                options.target = value
            } else if key == "stage" {
                options.stage = value
            } else {
                options.name = value
            }
        case "vertex", "uniform", "push":
            if duplicate {
                tc_error(arg, (kc_english() ? "embed.shader: duplicate argument {key}" : "embed.shader: {key} указан дважды"))
            }
            record := kc_typecheck_shader_layout(arg)
            if key == "vertex" {
                options.vertex = record
            } else if key == "uniform" {
                options.settings = record
            } else {
                options.push = record
            }
        default:
            tc_error(arg, (kc_english() ? "embed.shader: expected target, stage, name, vertex, uniform or push. Unknown argument {key}" : "embed.shader: параметры target, stage, name, vertex, uniform, push; неизвестный {key}"))
        }
    }
    return options
}

// Keep one array per byte-identical payload. A length bucket is just a filter.
// Every hit is checked over the whole span, including embedded zero bytes.
eb_lengths: map[int, int]
eb_previous: list[int]

fun eb_intern(path, data, size: int) -> int {
    head := eb_lengths.get(size) or -1
    index := head
    for index >= 0 {
        if kc_eb_equal(index, data, size) {
            return index
        }
        index = eb_previous[index]
    }
    id := kc_eb_store(path, data, size)
    assert(id == eb_previous.len)
    eb_previous.push(head)
    eb_lengths[size] = id
    return id
}

fun eb_shader(e, file, path, data, input: int, formula: bool, options: *EbOptions) {
    when build.os != "web" {
        assert(options.stage != 0)
        length := sh_read(input, 6, 1)
        if length > 8 * 1024 * 1024 {
            tc_error(file, "Shader source graph exceeds 8 MiB")
            return
        }
        if !sh_utf8(data, length) {
            tc_error(file, "Shader source must be UTF-8 without NUL bytes")
            return
        }
        job := kc_eb_job(e, options.vertex, options.settings, options.push, input)
        layout := options.vertex != 0 || options.settings != 0 || options.push != 0
        compute := tr_text(options.stage) == "compute"
        settings := options.settings != 0 || (compute && kb_contains(tr_text(data), "uniform KonturSettings {{"))
        bytes := kc_shader_variant(job, e, path, data, options.target, options.stage, formula || compute, layout, settings)
        if bytes == 0 {
            return
        }
        key := "{tr_text(path)}#shader:{tr_text(options.target)}:{tr_text(options.stage)}"
        kc_tc_expr_set(e, 17, eb_intern(sh_store(&key), bytes, kc_shader_job_size(job)))
    } else {
        tc_error(e, (kc_english() ? "embed.shader: shader compilation requires the desktop compiler" : "embed.shader: компиляция шейдеров доступна в настольном компиляторе"))
    }
}

fun eb_file(e: int, name: &string, internal_stage: int = 0) -> int {
    if name == "program" {
        return eb_program(e)
    }
    shader := name == "shader"
    if name != "file" && !shader {
        tc_error(e, (kc_english() ? "embed provides file, shader and program. Use embed.file(\"data.bin\") to include bytes or embed.shader(paint) for the target platform" : "в embed есть file, shader и program: embed.file(\"data.bin\") — байты файла в программе, embed.shader(paint) — шейдер под эту платформу"))
        return builtins.text_view
    }
    tc_set_call_kind(e, CallKind.EmbedFile)
    count := kc_tc_expr(e, 12)
    file := count > 0 ? kc_tc_item(0, e, 0) : 0
    formula := shader && file != 0 && tc_expr_kind(file) == ExprKind.Ident
    if shader && eb_key(e, 0) == "source" {
        tc_error(e, (kc_english() ? "embed.shader: raw GLSL was removed. Use a Kontur function" : "embed.shader: исходный GLSL удалён, используйте функцию на Контуре"))
        return builtins.text_view
    }
    if file == 0 || (!shader && count != 1) || (!formula && tc_expr_kind(file) != ExprKind.String) {
        tc_error(e, (kc_english() ? "embed.{name}(\"path\") expects a quoted path. The file is read at compile time" : "embed.{name}(\"путь\"): путь — строкой в кавычках (файл читается при сборке)"))
        return builtins.text_view
    }
    errors := kc_error_count()
    options: EbOptions
    if shader {
        options = eb_options(e)
        if internal_stage != 0 {
            options.stage = internal_stage
        }
    }
    if formula {
        options.stage = kc_shader_stage_arg(file, options.stage)
        procedure := kc_tc_expr(file, 7)
        if procedure != 0 && sh_with_uniform(procedure) {
            declared := kc_tc_parameter(procedure, 1, 0)
            if options.settings != 0 && options.settings != declared {
                tc_error(e, (kc_english() ? "embed.shader: uniform does not match the function parameter" : "embed.shader: uniform не совпадает с параметром функции"))
            }
            options.settings = declared
        }
    }
    if kc_error_count() != errors {
        return builtins.text_view
    }
    relative := 0
    path := 0
    if formula {
        if !sh_stage_name(tr_text(options.stage)) {
            tc_error(e, "embed.shader: specify stage vertex, fragment or compute")
            return builtins.text_view
        }
        path = eb_inline(file, options.stage)
        relative = kc_call_source(kc_tc_expr(e, 42), 3)
    } else {
        if !eb_literal(file, "path") {
            return builtins.text_view
        }
        text := tc_text(2, file)
        relative = sh_store(&text)
        path = sh_starts(&text, "engine:") ? kc_eb_engine(relative, file) : eb_path(e, &text)
    }
    if path == 0 {
        return builtins.text_view
    }
    if shader && !formula && internal_stage == 0 {
        project := sh_project_load(path)
        if eb_report(e, project) {
            return builtins.text_view
        }
        block := 0
        for i in 0..sh_read(project, 0, 3, -1) {
            candidate := sh_read(project, 0, 3, i)
            if (options.name == 0 || sh_text(candidate, 2, 0) == tr_text(options.name)) &&
            (options.stage == 0 || sh_stage(candidate) == tr_text(options.stage)) {
                if block != 0 {
                    tc_error(file, (kc_english() ? "embed.shader: supply the function name via name" : "embed.shader: укажите имя функции через name"))
                    return builtins.text_view
                }
                block = candidate
            }
        }
        if block == 0 {
            tc_error(file, (kc_english() ? "embed.shader: no matching stage in this module" : "embed.shader: в модуле нет подходящей стадии"))
            return builtins.text_view
        }
        path = sh_read(block, 2, 5)
        options.stage = sh_store(sh_stage(block))
    }
    full := sh_filesystem(0, path)
    _ = sh_filesystem(5, full)
    input := sh_filesystem(3, path) != 0 ? sh_filesystem(4, path) : 0
    data := input != 0 ? sh_read(input, 6, 0) : 0
    if data == 0 {
        tc_error(file, (kc_english() ? "file {tr_text(relative)} not found. Paths are relative to {tr_text(sh_filesystem(0, eb_directory(e)))}" : "нет файла {tr_text(relative)} (путь — от папки этого файла: {tr_text(sh_filesystem(0, eb_directory(e)))})"))
        return builtins.text_view
    }
    if shader {
        if options.target == 0 {
            renderer := conditional_flag("renderer")
            options.target = sh_store(renderer == 0 && tr_text(options.stage) == "compute" ? "spirv" : eb_default_target(renderer))
        }
        eb_shader(e, file, full, data, input, formula, *options)
    } else {
        kc_tc_expr_set(e, 17, eb_intern(full, data, sh_read(input, 6, 1)))
    }
    return builtins.text_view
}
