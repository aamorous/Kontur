// One source language. GLSL exists only as an internal, content-addressed
// interface to the SPIR-V tools, never as an application input.
kg_projects: map[string, int]

fun kg_suffix(path: &string) -> bool = path.len > 2 && path[path.len - 2..] == ".k"

fun kg_identity(path: int, source: &string) -> string {
    when build.os != "web" {
        return tr_text(sv_digest(path, sh_store(source)))
    } else {
        return "{sh_hash(source):016x}"
    }
}

fun kg_directory(project: int, key: &string) {
    directory := sh_filesystem(2, sh_filesystem(2, sh_filesystem(7), sh_store("shader-source")), sh_store(key))
    kc_sh_write(project, 0, 1, directory)
    _ = sh_filesystem(8, directory)
}

fun kg_publish(m: *KgModule, f: &KgFunction, source: &string) {
    if m.failed {
        return
    }
    stage := f.stage == "vertex" ? "vs" : f.stage == "fragment" ? "fs" : "cs"
    suffix := stage == "vs" ? "vert" : stage == "fs" ? "frag" : "comp"
    block := kc_sh_allocate(2)
    kc_sh_write(block, 2, 0, sh_store(f.name))
    kc_sh_write(block, 2, 1, sh_store(&stage))
    kc_sh_write(block, 2, 2, m.file)
    kc_sh_write(block, 2, 3, f.line)
    directory := sh_read(m.project, 0, 1)
    emitted := sh_filesystem(2, directory, sh_store("{f.name}.{suffix}"))
    sh_atomic_file(emitted, source)
    kc_sh_write(block, 2, 5, emitted)
    kc_sh_write(m.project, 0, 3, block)
}

fun kg_program(m: &KgModule, name, vs, fs, cs: &string, line: int) {
    program := kc_sh_allocate(3)
    kc_sh_write(program, 3, 0, sh_store(name))
    kc_sh_write(program, 3, 4, m.file)
    kc_sh_write(program, 3, 5, line)
    kc_sh_write(program, 3, 1, sh_store(vs))
    kc_sh_write(program, 3, 2, sh_store(fs))
    kc_sh_write(program, 3, 3, sh_store(cs))
    kc_sh_write(m.project, 0, 4, program)
}

fun kg_pair(m: *KgModule, vs, fs: int) -> bool {
    if vs < 0 || fs < 0 || m.functions[vs].stage != "vertex" || m.functions[fs].stage != "fragment" ||
    m.functions[fs].args.len == 0 || m.functions[vs].args.len == 0 {
        kg_error(*m, (kc_english() ? "A program needs @vertex and @fragment stages with input parameters" : "Программа требует @vertex и @fragment с входным параметром"))
        return false
    }
    ty := m.functions[vs].result_type.clone()
    input := m.functions[fs].args[0].ty.clone()
    if ty != input {
        kg_error(*m, (kc_english() ? "Mismatched @vertex and @fragment types: {ty} and {input}" : "Между @vertex и @fragment разные типы: {ty} и {input}"), m.functions[fs].line)
        return false
    }
    return true
}

fun kg_build_file(m: *KgModule) {
    bodies: list[KgBody]
    vertex, count := -1, 0
    for i in 0..m.functions.len {
        f := m.functions[i].stage.clone()
        if f == "vertex" {
            if vertex >= 0 {
                kg_error(*m, (kc_english() ? "A standalone .k module must contain exactly one @vertex. Use embed.program(project, paint) to select a pair explicitly" : "В отдельном .k модуле должна быть только одна @vertex. Для явного выбора используйте embed.program(project, paint)"), m.functions[i].line)
                return
            }
            vertex = i
        }
        if f.len != 0 {
            count += 1
        }
        bodies.push(kg_check_function(*m, i))
        if m.failed {
            return
        }
    }
    if count < 1 || count > 128 {
        kg_error(*m, (kc_english() ? "Expected 1 to 128 @vertex, @fragment or @compute functions" : "Нужно от 1 до 128 функций @vertex, @fragment или @compute"))
        return
    }
    payloads: list[string]
    total := 0
    for i in 0..m.functions.len {
        f := m.functions[i].clone()
        if f.stage.len == 0 {
            continue
        }
        stage: KgStage
        code := kg_stage_code(*m, &bodies, i, *stage, vertex)
        total += code.len
        if m.failed || total > 33554432 {
            kg_error(*m, (kc_english() ? "Shader graph exceeds 32 MiB" : "Граф шейдеров превышает 32 МиБ"), f.line)
            return
        }
        payloads.push(code)
        if f.stage == "compute" {
            kg_program(m, f.name, "", "", f.name, f.line)
        } else if f.stage == "fragment" && vertex >= 0 && kg_pair(*m, vertex, i) {
            kg_program(m, f.name, m.functions[vertex].name, f.name, "", f.line)
        }
    }
    key: string = "kontur-gpu-source-v2"
    for code in &payloads {
        key.push(kg_identity(m.file, code))
    }
    kg_directory(m.project, kg_identity(m.file, &key))
    next := 0
    for i in 0..m.functions.len {
        if m.functions[i].stage.len != 0 {
            f := m.functions[i].clone()
            kg_publish(*m, &f, payloads[next])
            next += 1
        }
    }
}

fun sh_project_load(given: int) -> int {
    path := sh_filesystem(0, given)
    name := tr_text(path)
    _ = sh_filesystem(5, path)
    if cached := kg_projects.get(&name) {
        return cached
    }
    project := kc_sh_allocate(0)
    kc_sh_write(project, 0, 0, path)
    if !kg_suffix(&name) {
        sh_issue(project, path, 1, (kc_english() ? "Write a Kontur shader in a .k file using @vertex, @fragment or @compute" : "Шейдер пишется на Контуре в файле .k с @vertex, @fragment или @compute"))
        return project
    }
    root := sh_file(project, path)
    if root == 0 {
        return project
    }
    module := KgModule{project: project, file: path}
    text := sh_text(root, 1, 1)
    unsafe {
        scanner := Scanner{bytes: ptr[u8](text), limit: text.len, at: Location{line: 1, column: 1}, probe: true, shader_project: project, shader_file: path}
        tokens := lex_all(*scanner)
        if sh_read(project, 0, 5) != 0 {
            return project
        }
        kg_scan(*module, &scanner, &tokens)
    }
    kg_module(*module)
    if !module.failed {
        kg_build_file(*module)
    }
    if !module.failed {
        kg_projects[name] = project
    }
    return project
}
