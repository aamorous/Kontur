@safe extern fun kc_native_resolve(owner, declaration, path: int, builtin: bool) -> int

// Resolve paths relative to the declaring file. The command line is
// relative to the invocation directory, even for a nested package.
@safe extern fun kc_source_requirements(file, kind: int) -> int

@safe extern fun kc_source_resource(file, name: int) -> int

fun native_path(base, raw: int) -> int {
    return kc_path_full(kc_path_absolute(raw) ? raw : kc_path_join(base, raw))
}

fun source_inputs(file: int, kind: CliInputs) {
    items := kc_source_requirements(file, int(kind))
    count := kc_native_word(items, -1)
    if count == 0 {
        return
    }
    paths := kind == CliInputs.Include || kind == CliInputs.LibDir
    base := paths ? kc_path_parent(package_input_path(file)) : 0
    target := kc_cc_inputs(int(kind), false)
    for i in 0..count {
        raw := kc_native_word(items, i)
        if kind == CliInputs.Flag {
            // In particular, preserve both words of each -framework pair.
            kc_cli_push(target, raw)
            continue
        }
        if kind == CliInputs.Include && tc_instance_starts(tr_text(raw), "engine:") {
            raw = kc_source_resource(file, raw)
            if raw == 0 {
                continue
            }
        } else if paths {
            raw = native_path(base, raw)
        }
        if kind == CliInputs.Include && path_suffix(tr_text(raw), ".inc.kxz") {
            kc_cli_unique(kc_cc_packed(), raw)
        } else {
            kc_cli_unique(target, raw)
        }
    }
}

fun source_options(owner, file: int) {
    source_inputs(file, CliInputs.Include)
    source_inputs(file, CliInputs.LibDir)
    source_inputs(file, CliInputs.Lib)
    source_inputs(file, CliInputs.Flag)
    kc_source_features(owner, file)
}

@safe extern fun kc_native_input(owner, kind, path: int)

enum NativeInput {
    Header
    CppHeader
    Link
}

fun native_input(owner: int, kind: NativeInput, path: int) {
    kc_native_input(owner, int(kind), path)
}

fun native_sibling(owner, header: int, cpp: bool) {
    full := tr_text(header)
    end := full.len
    for end > 0 && full[end - 1] != '.' {
        end -= 1
    }
    if end == 0 {
        return
    }
    stem := &full[..end]
    os := tc_text(13, 0)
    if os == "macos" || os == "ios" {
        objc := tc_native_text("{stem}m")
        if path_file(objc) {
            native_input(owner, NativeInput.Link, objc)
            return
        }
    }
    if !cpp {
        code := tc_native_text("{stem}c")
        if path_file(code) {
            native_input(owner, NativeInput.Link, code)
            return
        }
    }
    extensions: list[string] = {"cpp", "cc", "cxx"}
    for extension in &extensions {
        candidate := tc_native_text("{stem}{extension}")
        if path_file(candidate) {
            native_input(owner, NativeInput.Link, candidate)
            return
        }
    }
}

fun package_native(request, index: int) {
    owner := kc_request_info(request, 5)
    file := package_file(owner, index)
    standard := kc_sp_package(owner, 0) != 0
    for i in 0..kc_sp_count(3, file) {
        declaration := kc_sp_item(3, file, i)
        if DeclKind(kc_sp_decl(declaration, 0)) != DeclKind.Import {
            continue
        }
        raw := tr_text(kc_sp_decl(declaration, 2))
        source := import_source(&raw)
        if source == ImportSource.Package {
            continue
        }
        cpp := source == ImportSource.CppHeader
        first := tc_instance_starts(&raw, "cpp:") ? 4 : 0
        name := &raw[first..]
        text := tc_native_text(name)
        local := 0
        if tc_instance_starts(name, "engine:") {
            builtin := tc_instance_starts(name, "engine:vendor/") || tc_instance_starts(name, "engine:platform/")
            local = kc_native_resolve(owner, declaration, text, builtin)
            if local == 0 {
                continue
            }
            if !path_file(local) {
                sp_error(kc_package_import(request, index, i, 2), (kc_english() ? "file {name} not found ({tr_text(local)})" : "нет файла {name} ({tr_text(local)})"))
                continue
            }
        } else {
            base := tr_text(kc_sp_package(owner, 6)) == "" ? tc_native_text(".") : kc_path_parent(package_input_path(file))
            local = kc_path_join(base, text)
        }
        found := !standard && path_file(local)
        if source == ImportSource.Native || source == ImportSource.Cpp {
            if found {
                native_input(owner, NativeInput.Link, kc_path_full(local))
            } else {
                sp_error(kc_package_import(request, index, i, 2), (kc_english() ? "file not found: {tr_text(local)}" : "нет файла {tr_text(local)}"))
            }
            continue
        }
        header := found ? kc_path_full(local) : text
        native_input(owner, cpp ? NativeInput.CppHeader : NativeInput.Header, header)
        if found {
            native_sibling(owner, header, cpp)
        } else {
            library_link(owner, name)
        }
        if tr_text(kc_sp_decl(declaration, 1)) != "" {
            header_import(kc_request_info(request, 0), owner, declaration, header, found, cpp)
        }
    }
}
