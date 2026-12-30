// Keep canonical identities separate from the labels used in diagnostics.
struct ImportChoices {
    first: int
    paths: map[string, bool]
    labels: string
}

@safe extern fun kc_path_join(base, leaf: int) -> int

@safe extern fun kc_path_canonical(path: int) -> int

@safe extern fun kc_path_absolute(path: int) -> bool

@safe extern fun kc_path_watch(path: int)

@safe extern fun kc_path_kind(path: int) -> int

@safe extern fun kc_scope_roots(scope, index, field: int) -> int

@safe extern fun kc_scope_known(scope, name: int) -> int

@safe extern fun kc_engine_entries(group, name, index: int) -> int

fun package_path_found(path: int) -> bool {
    kind := kc_path_kind(path)
    return kind == 2 || (kind == 1 && path_suffix(tr_text(path), ".k"))
}

fun import_candidate(options: *ImportChoices, root, child: int, label: &string) {
    path := kc_path_join(root, child)
    kc_path_watch(path)
    if !package_path_found(path) {
        return
    }
    canonical := kc_path_canonical(path)
    key := tr_text(canonical)
    if options.paths.has(key) {
        return
    }
    options.paths[key] = true
    if options.first == 0 {
        options.first = canonical
    } else {
        options.labels.push(", ")
    }
    options.labels.push(label)
}

fun import_from(options: *ImportChoices, loader, root: int, space, name: &string) {
    child := tc_native_text(name)
    if space == "engine" && path_leaf(tr_text(root)) == "src" && !kb_contains(name, "/") {
        index := engine_groups(loader, root)
        count := kc_engine_entries(index, child, -1)
        if count >= 0 {
            for i in 0..count {
                entry := kc_engine_entries(index, child, i)
                if count > 1 {
                    import_candidate(*options, root, entry, "engine:{tr_text(entry)}")
                } else {
                    import_candidate(*options, root, entry, "engine:{name}")
                }
            }
            return
        }
    }
    import_candidate(*options, root, child, "{space}:{name}")
}

fun qualified_root(loader, scope: int, space: &string) -> int {
    name := tc_native_text(space)
    known := kc_scope_known(scope, name)
    if known != 0 || space.len == 0 || space == "app" || space == "engine" || space == "backends" || space == "vendor" {
        return known
    }
    for i in 0..space.len {
        ch := space[i]
        if ch >= 128 || (!letter(ch) && !digit(ch) && ch != '-') {
            return 0
        }
    }
    return sibling_packages(loader, scope, name)
}

fun import_child_valid(path: &string) -> bool {
    if path.len == 0 || kc_path_absolute(tc_native_text(path)) {
        return false
    }
    first := 0
    for i in 0..path.len {
        if path[i] == ':' || path[i] == '\\' {
            return false
        }
        if path[i] == '/' {
            if path[first..i] == ".." {
                return false
            }
            first = i + 1
        }
    }
    return path[first..] != ".."
}

export fun kc_resolve_package(loader, directory, raw, at: int) -> int {
    name := tr_text(raw)
    if kc_path_absolute(raw) {
        return kc_path_canonical(raw)
    }
    if tc_instance_starts(&name, "./") || tc_instance_starts(&name, "../") ||
    tc_instance_starts(&name, ".\\") || tc_instance_starts(&name, "..\\") {
        return kc_path_canonical(kc_path_join(directory, raw))
    }
    engine := tc_instance_starts(&name, "engine:") || tc_instance_starts(&name, "backends:")
    scope := import_scope(loader, directory, at, engine)
    if scope == 0 {
        return 0
    }
    colon := 0
    for colon < name.len && name[colon] != ':' {
        colon += 1
    }
    options: ImportChoices
    if colon < name.len {
        space := &name[..colon]
        child := &name[colon + 1..]
        root := qualified_root(loader, scope, space)
        if root == 0 {
            sp_error(at, (kc_english() ? "unknown import namespace {space}" : "неизвестное пространство импортов {space}"))
            return 0
        }
        if !import_child_valid(child) {
            sp_error(at, (kc_english() ? "expected a path within the dependency after {space}:" : "после {space}: нужен путь внутри зависимости"))
            return 0
        }
        import_from(*options, loader, root, space, child)
        if options.first == 0 {
            return kc_path_canonical(kc_path_join(root, tc_native_text(child)))
        }
    } else {
        import_candidate(*options, directory, raw, "./{name}")
        for index in 0..kc_scope_roots(scope, 0, 0) {
            root := kc_scope_roots(scope, index, 1)
            space := tr_text(kc_scope_roots(scope, index, 2))
            import_from(*options, loader, root, &space, &name)
        }
        if options.first == 0 {
            return kc_path_canonical(kc_path_join(directory, raw))
        }
    }
    if options.paths.len > 1 {
        sp_error(at, (kc_english() ? "ambiguous import {name}: {options.labels}. Specify the source explicitly" : "неоднозначный импорт {name}: {options.labels}; укажите источник явно"))
        return 0
    }
    return options.first
}
