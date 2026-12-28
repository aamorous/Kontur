@safe extern fun kc_path_parent(path: int) -> int

@safe extern fun kc_path_environment(name: int) -> int

@safe extern fun kc_scope_entry(loader: int) -> int

@safe extern fun kc_scope_project(scope: int) -> int

@safe extern fun kc_scope_at(loader, path: int) -> int

@safe extern fun kc_scope_store(loader, path, project, inherited: int) -> int

@safe extern fun kc_scope_bind(scope, space, root: int)

@safe extern fun kc_scope_game(loader, folder: int) -> int

@safe extern fun kc_scope_game_save(loader, folder, scripts: int)

@safe extern fun kc_scope_game_call(path: int) -> bool

@safe extern fun kc_scope_sdk(loader: int) -> int

fun package_child(root: int, path: &string) -> int = kc_path_join(root, tc_native_text(path))

fun path_same(first, other: int) -> bool {
    return first == other || (first != 0 && other != 0 && tr_text(first) == tr_text(other))
}

fun path_folder(path: int) -> bool {
    kc_path_watch(path)
    return kc_path_kind(path) == 2
}

fun path_file(path: int) -> bool {
    kc_path_watch(path)
    return kc_path_kind(path) == 1
}

fun manifest_project(folder: int) -> bool {
    configured := kc_path_environment(tc_native_text("KONTUR_GAME_ROOT"))
    return path_same(configured, folder) || path_file(package_child(folder, "project.manifest")) ||
    path_file(package_child(folder, "build.k"))
}

// Inspect an entry once, even for projects whose subpackages are opened first.
// A main file under scripts/ inherits the vendor directory of its parent.
fun game_project(loader, folder: int) -> bool {
    known := kc_scope_game(loader, folder)
    if known != 0 {
        return known != -1
    }
    kc_scope_game_save(loader, folder, 0)
    entry := package_child(folder, "main.k")
    if !path_file(entry) {
        entry = package_child(folder, "scripts/main.k")
        if !path_file(entry) {
            return false
        }
    }
    if !kc_scope_game_call(entry) {
        return false
    }
    dir := kc_path_parent(entry)
    if path_leaf(tr_text(folder)) == "scripts" && path_same(dir, folder) {
        return false
    }
    kc_scope_game_save(loader, folder, dir)
    return true
}

export fun kc_project_at(loader, folder: int) -> bool = manifest_project(folder) || game_project(loader, folder)

fun application_packages(folder: int, project: bool) -> int {
    library := package_child(folder, "lib")
    if path_folder(library) {
        return library
    }
    internal := package_child(folder, "kapp/lib")
    if path_folder(internal) {
        return internal
    }
    scripts := package_child(folder, "scripts")
    return project && path_folder(scripts) ? scripts : 0
}

fun sibling_packages(loader, scope, name: int) -> int {
    project := kc_scope_project(scope)
    if project == 0 {
        return 0
    }
    sibling := kc_path_join(kc_path_parent(project), name)
    if manifest_project(sibling) {
        return application_packages(sibling, true)
    }
    if !game_project(loader, sibling) {
        return 0
    }
    library := application_packages(sibling, true)
    return library != 0 ? library : kc_scope_game(loader, sibling)
}

fun engine_packages(folder: int) -> int {
    source := package_child(folder, "src")
    if path_folder(source) {
        return kc_path_canonical(source)
    }
    internal := package_child(folder, ".internal/kengine")
    return path_folder(internal) ? kc_path_canonical(internal) : 0
}

fun scope_engine(owner: int) -> int {
    builtin := engine_packages(package_child(owner, "lang/engine"))
    if builtin != 0 {
        return builtin
    }
    nearby := engine_packages(package_child(owner, "engine"))
    if nearby != 0 {
        return nearby
    }
    internal := package_child(owner, ".internal/kengine")
    if path_folder(internal) {
        return kc_path_canonical(internal)
    }
    configured := kc_path_environment(tc_native_text("KONTUR_ENGINE"))
    if configured != 0 && tr_text(configured) != "" {
        return engine_packages(configured)
    }
    parent := kc_path_parent(owner)
    if path_leaf(tr_text(parent)) != "projects" {
        return 0
    }
    workspace := kc_path_parent(parent)
    active := engine_packages(package_child(workspace, "lang/engine"))
    return active != 0 ? active : engine_packages(package_child(workspace, "engine"))
}

fun bind_scope_engine(scope, engine: int, bundled: bool) {
    kc_scope_bind(scope, tc_native_text("engine"), engine)
    backends := package_child(engine, "backends")
    if bundled || path_folder(backends) {
        kc_scope_bind(scope, tc_native_text("backends"), backends)
    }
}

fun bind_scope_project(loader, scope, owner, entry: int, project: bool) {
    library := application_packages(owner, project)
    if library == 0 {
        game := kc_scope_game(loader, owner)
        if game != -1 {
            library = game
        }
    }
    if library == 0 && path_same(kc_path_environment(tc_native_text("KONTUR_GAME_ROOT")), owner) {
        library = entry
    }
    if library != 0 {
        kc_scope_bind(scope, tc_native_text("app"), library)
    }
    vendor := package_child(entry, "vendor")
    if !path_folder(vendor) {
        vendor = package_child(owner, "vendor")
        if !project && !path_folder(vendor) {
            vendor = package_child(kc_path_parent(owner), "vendor")
        }
    }
    if path_folder(vendor) {
        kc_scope_bind(scope, tc_native_text("vendor"), vendor)
    }
}

fun package_scope(loader, start: int, inherit: bool = true) -> int {
    cached := kc_scope_at(loader, start)
    if cached != 0 {
        return cached
    }
    entry := kc_scope_entry(loader)
    owner := entry
    engine := 0
    project := false
    folder := start
    for {
        parent := kc_path_parent(folder)
        leaf := path_leaf(tr_text(folder)).clone()
        if leaf == "engine" {
            engine = engine_packages(folder)
        } else if leaf == "kengine" {
            if path_leaf(tr_text(parent)) == ".internal" {
                engine = folder
            } else {
                native := package_child(parent, ".internal/kengine")
                if path_folder(native) {
                    engine = native
                }
            }
        }
        if engine != 0 {
            owner = folder
            break
        }
        if kc_project_at(loader, folder) {
            owner = folder
            project = true
            break
        }
        if path_same(folder, parent) {
            break
        }
        folder = parent
    }
    if inherit && engine == 0 && !project && !path_same(start, entry) {
        return kc_scope_store(loader, start, 0, package_scope(loader, entry, false))
    }
    scope := kc_scope_store(loader, start, project ? owner : 0, 0)
    if engine == 0 {
        bind_scope_project(loader, scope, owner, entry, project)
        engine = scope_engine(owner)
    }
    if engine != 0 {
        bind_scope_engine(scope, engine, false)
    }
    return scope
}

fun import_scope(loader, directory, at: int, needs_engine: bool) -> int {
    scope := package_scope(loader, kc_path_canonical(directory))
    if kc_scope_known(scope, tc_native_text("engine")) != 0 ||
    kc_path_environment(tc_native_text("KONTUR_ENGINE")) != 0 {return scope}
    project := kc_scope_project(scope)
    if !needs_engine {
        if project == 0 {
            return scope
        }
        game := kc_scope_game(loader, project)
        if game == 0 || game == -1 {
            return scope
        }
    }
    sdk := kc_scope_sdk(loader)
    if sdk == 0 {
        return scope
    }
    path := tr_text(sdk)
    if path.len == 0 {
        return scope
    }
    if path[0] == '!' {
        sp_error(at, path[1..])
        return 0
    }
    engine := engine_packages(sdk)
    if engine != 0 {
        bind_scope_engine(scope, engine, true)
    }
    return scope
}
