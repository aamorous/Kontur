// Match an actual engine import in the calling source. A local package
// with an unrelated procedure of the same name keeps its normal behavior.
fun kg_import(callee: int, alias, path: &string) -> bool {
    source := kc_tc_expr(callee, 42)
    symbol := tc_lookup_name(tc_native_text(alias), source, false)
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Package {
        return false
    }
    target := kc_tc_symbol(symbol, 16)
    if target != 0 && path == "engine:{tc_text(10, target)}" {
        folder := sh_line_path(tr_text(kc_sp_package(target, 6)))
        if path_suffix(&folder, "/src/graphics/{tc_text(10, target)}") || path_suffix(&folder, "/src/core/{tc_text(10, target)}") {
            return true
        }
    }
    owner := kc_call_source(source, 0)
    if owner != 0 {
        for i in 0..kc_sp_count(1, owner) {
            file := kc_sp_item(1, owner, i)
            if kc_sp_file(file) != source {
                continue
            }
            for j in 0..kc_sp_count(3, file) {
                decl := kc_sp_item(3, file, j)
                if DeclKind(kc_sp_decl(decl, 0)) == DeclKind.Import && tr_text(kc_sp_decl(decl, 1)) == alias &&
                tr_text(kc_sp_decl(decl, 2)) == path {
                    return true
                }
            }
        }
    }
    return false
}

// GPU declarations share the original token stream with the host. Leave
// ordinary declarations, including the actual uniform records, to the host
// compiler. Only bodies referenced by a GPU entry point join its call graph.
struct KgUnit {
    module: KgModule
    bodies: list[KgBody]
}

struct KgHostIndex {
    structures, helpers: map[string, int]
    hidden: map[int, int]
}

kg_units: list[KgUnit]
kg_paths: map[string, int]

fun kg_model_types(m: *KgModule) {
    kg_add_record(*m, KgRecord{name: "shader.Vertex", shader: true, fields: {
        {
            name: "pos", ty: "vec3"
        }, {name: "normal", ty: "vec3"}, {name: "uv", ty: "vec2"}, {name: "color", ty: "vec4"}
    }})
    kg_add_record(*m, KgRecord{name: "shader.Camera", fields: {{name: "mvp", ty: "mat4"}}})
    kg_add_record(*m, KgRecord{name: "shader.Pixel", shader: true, fields: {
        {
            name: "uv", ty: "vec2"
        }, {name: "normal", ty: "vec3"}, {name: "color", ty: "vec4"}
    }})
}

fun kg_host_index(m: *KgModule, index: *KgHostIndex) {
    for !m.failed && kg_kind(m) != LexKind.EOF {
        start := m.at
        if kg_eat(*m, LexKind.LBrace) {
            kg_skip_body(*m)
            continue
        }
        if kg_kind(m) == LexKind.At && kg_kind(m, 1) == LexKind.Ident {
            annotation := kg_word(m, 1)
            if annotation == "vertex" || annotation == "fragment" || annotation == "shader" {
                m.at += 2
                kg_breaks(*m)
                if annotation == "shader" {
                    kg_require(*m, LexKind.KwStruct, (kc_english() ? "struct after @shader" : "struct после @shader"))
                    kg_struct(*m, true)
                } else {
                    kg_require(*m, LexKind.KwFun, (kc_english() ? "fun after @{annotation}" : "fun после @{annotation}"))
                    kg_function(*m, &annotation)
                }
                if kg_kind(m) != LexKind.EOF && kg_kind(m) != LexKind.Semi {
                    kg_error(*m, (kc_english() ? "Expected end of GPU declaration" : "Ожидался конец объявления GPU"))
                }
                index.hidden[start] = m.at
                continue
            }
        }
        if kg_kind(m, 1) == LexKind.Ident {
            if kg_kind(m) == LexKind.KwStruct {
                index.structures[kg_word(m, 1)] = m.at + 1
            } else if kg_kind(m) == LexKind.KwFun {
                index.helpers[kg_word(m, 1)] = m.at + 1
            }
        }
        m.at += 1
    }
}

fun kg_host_record(m: *KgModule, index: &KgHostIndex, ty: &string) {
    if !m.failed && !m.types.has(ty) {
        if start := index.structures.get(ty) {
            m.at = start
            kg_struct(*m, false)
        }
    }
}

fun kg_host_closure(m: *KgModule, index: *KgHostIndex) {
    i := 0
    for !m.failed && i < m.functions.len {
        f := m.functions[i].clone()
        kg_host_record(*m, index, f.result_type)
        for arg in &f.args {
            kg_host_record(*m, index, arg.ty)
        }
        for j in f.body..f.end {
            if m.failed || j + 1 >= m.tokens.len || m.tokens[j].kind != LexKind.Ident {
                continue
            }
            name := m.tokens[j].word.clone()
            next := m.tokens[j + 1].kind
            if next == LexKind.LParen && !m.names.has(&name) {
                if start := index.helpers.get(&name) {
                    m.at = start
                    kg_function(*m, "")
                    index.hidden[start - 1] = m.at
                }
            } else if next == LexKind.LBrace || (j > 0 && m.tokens[j - 1].kind == LexKind.Colon) {
                kg_host_record(*m, index, &name)
            }
        }
        i += 1
    }
}

// Scalar formula entry points remain callable on the CPU. A typed interface,
// model attachment or an explicit pair selects the graphics stage checker.
fun kg_host_needed(s: &Scanner, tokens: &list[Lexeme]) -> bool {
    graphics := false
    for i in 0..tokens.len {
        if tokens[i].kind == LexKind.At && i + 1 < tokens.len && tokens[i + 1].kind == LexKind.Ident {
            word := token_text(s, tokens[i + 1])
            if word == "shader" {
                return true
            }
            if word == "vertex" || word == "fragment" {
                graphics = true
            }
        }
    }
    if !graphics {
        return false
    }
    for i in 0..tokens.len {
        if tokens[i].kind == LexKind.Ident && kg_resource(token_text(s, tokens[i])) {
            return true
        }
        if tokens[i].kind == LexKind.Dot && i + 1 < tokens.len && tokens[i + 1].kind == LexKind.Ident {
            name := token_text(s, tokens[i + 1])
            if name == "attach" || name == "Pixel" || name == "Vertex" ||
            (name == "program" && i + 3 < tokens.len && tokens[i + 3].kind == LexKind.Ident) {
                return true
            }
        }
    }
    return false
}

fun kg_host(s: &Scanner, tokens: &list[Lexeme], path: &string) -> bool {
    if !kg_host_needed(s, tokens) {
        return false
    }
    project := kc_sh_allocate(0)
    file := sh_store(path)
    kc_sh_write(project, 0, 0, file)
    m := KgModule{project: project, file: file, mixed: true}
    kg_scan(*m, s, tokens)
    kg_model_types(*m)
    index: KgHostIndex
    kg_host_index(*m, *index)
    kg_host_closure(*m, *index)
    bodies: list[KgBody]
    for i in 0..m.functions.len {
        if m.failed {
            break
        }
        bodies.push(kg_check_function(*m, i))
    }
    if m.failed {
        if sh_read(project, 0, 5) > 0 {
            kc_lex_error(sh_read(project, 7, 1, 0), 1, sh_read(project, 7, 2, 0))
        }
        if tokens.len > 0 {
            emit_token(tokens[tokens.len - 1])
        }
        return true
    }
    kept: list[Lexeme]
    kept.reserve(tokens.len)
    i := 0
    for i < tokens.len {
        if end := index.hidden.get(i) {
            i = end
        } else {
            kept.push(tokens[i])
            i += 1
        }
    }
    scalar := m.records.len == 3
    for f in &m.functions {
        if f.stage != "" && (f.args.len == 0 || f.args[0].ty != "vec4" || f.result_type != "vec4" || f.args.len > 2 || (f.args.len == 2 && f.args[1].role != "uniform")) {
            scalar = false
        }
    }
    kg_paths[path.clone()] = kg_units.len
    kg_units.push(KgUnit{module: m, bodies: bodies})
    if !scalar {
        declarations(s, &kept, false)
    }
    return !scalar
}
