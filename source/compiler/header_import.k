// A header can be imported under different names. Each name has its own
// prefix stripping and its own set of types. Share the package only when
// the language, header and alias all agree.
@safe extern fun kc_virtual_package(name, prefix: int, binding: bool) -> int

@safe extern fun kc_bh_register(binding: int)

@safe extern fun kc_bh_link(owner, declaration, binding: int)

struct HeaderTranslation {
    source, problem: int
}

header_packages: map[string, int]

fun header_source(binding, header: int, local, cpp: bool) -> HeaderTranslation {
    if cpp {
        return cxx_source(binding, header, local)
    }
    return cb_source(binding, header, local)
}

// The calling convention and original C spelling belong to the exact
// declaration, even if several callbacks have the same Kontur signature.
fun header_callback(binding, node: int, key: &string) {
    abi := kc_call_package(binding, 4, tc_native_text("#callback:{key}"))
    kc_tr_node_set(node, 3, abi)
}

fun header_callbacks(binding, file: int) {
    for i in 0..kc_sp_count(3, file) {
        declaration := kc_sp_item(3, file, i)
        switch DeclKind(kc_sp_decl(declaration, 0)) {
        case DeclKind.Alias:
            node := kc_gd_meta(declaration, 4, 0)
            if kc_gd_meta(declaration, 3, 0) != 0 && kc_tr_node(node, 6, 0) != 0 {
                header_callback(binding, node, tr_text(gd_header(declaration, binding).name))
            }
        case DeclKind.Structure:
            for j in 0..kc_gd_meta(declaration, 11, 0) {
                node := kc_gd_meta(declaration, 12, j)
                if kc_tr_node(node, 6, 0) != 0 {
                    record := tr_text(gd_header(declaration, binding).name)
                    field := tr_text(kc_gd_meta(declaration, 13, j))
                    header_callback(binding, node, "{record}.{field}")
                }
            }
        case DeclKind.Function:
            procedure := kc_sp_decl(declaration, 5)
            for j in 0..kc_tc_proc(procedure, 6) {
                node := kc_ts_proc(procedure, 2, j)
                if kc_tr_node(node, 6, 0) != 0 {
                    header_callback(binding, node, "{tc_text(6, procedure)}.{j}")
                }
            }
        default:
            continue
        }
    }
}

fun header_import(loader, owner, declaration, header: int, local, cpp: bool) {
    alias := kc_sp_decl(declaration, 1)
    name := tr_text(alias)
    path := tr_text(header)
    key := "{cpp}:{name}:{path}"
    if existing := header_packages.get(&key) {
        kc_bh_link(owner, declaration, existing)
        return
    }
    binding := kc_virtual_package(alias, package_prefix(loader, &name, false), true)
    result := header_source(binding, header, local, cpp)
    if result.source == 0 {
        sp_error(kc_sp_position(0, declaration), (kc_english() ? "cannot read header {path}: {tr_text(result.problem)}. Use @c(\"include\", \"dir\") or --c-include dir" : "заголовок {path} не прочитать: {tr_text(result.problem)} (где он — @c(\"include\", \"папка\") или --c-include папка)"))
        return
    }
    native_input(binding, cpp ? NativeInput.CppHeader : NativeInput.Header, header)
    display := path.clone()
    if local {
        display = path_leaf(&path).clone()
    }
    label := tc_native_text((kc_english() ? "{display} (as package {name})" : "{display} (как пакет {name})"))
    file := kc_source_append(binding, label, result.source, 0)
    if !cpp {
        header_callbacks(binding, file)
    }
    header_packages[key] = binding
    kc_bh_register(binding)
    kc_bh_link(owner, declaration, binding)
}

// 'kontur bind' and an import use the same translation.
export fun kc_bind_header(input, alias: int) -> int {
    raw := tr_text(input)
    cpp := import_source(&raw) == ImportSource.CppHeader
    begin := tc_instance_starts(&raw, "cpp:") ? 4 : 0
    path := &raw[begin..]
    header := tc_native_text(path)
    local := path_file(header)
    if local {
        header = kc_path_full(header)
    }
    prefix := tc_native_text("{ci_component(tr_text(alias))}__")
    result := header_source(kc_virtual_package(alias, prefix, true), header, local, cpp)
    if result.source == 0 {
        kc_cli_fatal(tc_native_text((kc_english() ? "cannot read {path}: {tr_text(result.problem)}" : "не прочитать {path}: {tr_text(result.problem)}")))
    }
    return result.source
}

fun header_reserved(name: &string) -> bool {
    if keyword(name) != LexKind.Ident {
        return true
    }
    switch name {
    case "proc", "list", "map", "set", "pool", "handle", "chan", "thread", "shared", "ptr", "cstr", "string":
        return true
    case "ok", "fail", "int", "uint", "void", "bool", "rune", "f16", "f32", "f64", "i8", "i16", "i32", "i64":
        return true
    case "u8", "u16", "u32", "u64", "box", "arena", "atomic", "task", "mutex", "vec2":
        return true
    case "vec3", "vec4", "ivec2", "ivec3", "ivec4", "mat2", "mat3", "mat4", "quat", "main":
        return true
    }
    return false
}
