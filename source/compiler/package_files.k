@safe extern fun kc_directory(path: int) -> int

@safe extern fun kc_directory_length(handle: int) -> int

@safe extern fun kc_directory_entry(handle, index: int, folder: bool) -> int

@safe extern fun kc_path_full(path: int) -> int

@safe extern fun kc_group_index(loader, root: int, create: bool) -> int

@safe extern fun kc_group_record(index, name, item: int)

@safe extern fun kc_request_info(request, field: int) -> int

@safe extern fun kc_request_path(request, path: int)

@safe extern fun kc_reserve_prefix(loader, prefix: int) -> bool

@safe extern fun kc_request_open(request, name, directory, prefix: int, standard, game: bool) -> int

// Keep all candidates for a short engine name. An empty group differs from
// a missing group, which may still name an ordinary file under the root.
fun engine_groups(loader, root: int) -> int {
    cached := kc_group_index(loader, root, false)
    if cached != 0 {
        return cached
    }
    index := kc_group_index(loader, root, true)
    kc_path_watch(root)
    groups := kc_directory(root)
    if groups == 0 {
        return index
    }
    for i in 0..kc_directory_length(groups) {
        if kc_directory_entry(groups, i, true) == 0 {
            continue
        }
        group := kc_directory_entry(groups, i, false)
        name := tr_text(group)
        if tc_instance_starts(&name, ".") || name == "backends" {
            continue
        }
        path := kc_path_join(root, group)
        kc_path_watch(path)
        entries := kc_directory(path)
        if entries == 0 {
            continue
        }
        kc_group_record(index, group, 0)
        for j in 0..kc_directory_length(entries) {
            child := kc_directory_entry(entries, j, false)
            leaf := tr_text(child)
            if kc_directory_entry(entries, j, true) != 0 {
                if !tc_instance_starts(&leaf, ".") {
                    kc_group_record(index, child, kc_path_join(group, child))
                }
            } else if path_suffix(&leaf, ".k") {
                kc_group_record(index, group, group)
            }
        }
    }
    return index
}

const TargetSystems: string = "linux, android, windows, macos, ios, web"
const TargetMachines: string = "amd64, arm64, wasm32"

fun target_contains(word, options: &string) -> bool {
    start := 0
    for i in 0..options.len {
        if options[i] == ',' {
            if options[start..i] == word {
                return true
            }
            start = i + 2
        }
    }
    return options[start..] == word
}

fun file_platform(word: &string, os: bool) -> bool = os ? target_contains(word, TargetSystems) : target_contains(word, TargetMachines)

// For a recognized suffix, check the architecture before the optional OS.
fun platform_file(name: &string) -> bool {
    end := path_suffix(name, ".k") ? name.len - 2 : name.len
    start := end
    for start > 0 && name[start - 1] != '_' {
        start -= 1
    }
    if start == 0 {
        return true
    }
    last := &name[start..end]
    if !file_platform(last, false) {
        return !file_platform(last, true) || last == tc_text(13, 0)
    }
    if last != tc_text(14, 0) {
        return false
    }
    end = start - 1
    start = end
    for start > 0 && name[start - 1] != '_' {
        start -= 1
    }
    if start == 0 {
        return true
    }
    os := &name[start..end]
    return !file_platform(os, true) || os == tc_text(13, 0)
}

fun package_prefix(loader: int, name: &string, main: bool) -> int {
    if main {
        return tc_native_text("k__")
    }
    base := ci_component(name)
    number := 1
    for {
        prefix := number == 1 ? "{base}__" : "{base}{number}__"
        if prefix != "k__" {
            key := tc_native_text(&prefix)
            if kc_reserve_prefix(loader, key) {
                return key
            }
        }
        number += 1
    }
}

fun package_sources(request, path, entries, generated: int, recipe, scripts: bool) -> int {
    skip := generated == 0 ? "" : path_leaf(tr_text(generated)).clone()
    count := 0
    for i in 0..kc_directory_length(entries) {
        if kc_directory_entry(entries, i, true) != 0 {
            continue
        }
        id := kc_directory_entry(entries, i, false)
        name := tr_text(id)
        if (recipe && name == "build.k") || (scripts && name == "main.k") || name == skip ||
        !path_suffix(&name, ".k") || !platform_file(&name) {continue}
        kc_request_path(request, kc_path_join(path, id))
        count += 1
    }
    return count
}

fun package_open(request: int) -> bool {
    loader := kc_request_info(request, 0)
    main := kc_request_info(request, 1) != 0
    full := kc_request_info(request, 2)
    path := kc_package_origin(request, false)
    label := tr_text(path)
    compiler := main && label == "kontur.c" && kc_request_info(request, 3) != 0
    standard := tc_instance_starts(&label, "std:")
    directory, package_dir, game := 0, false, false
    name: string
    if compiler {
        name = "compiler"
        directory = tc_native_text(".")
        kc_request_path(request, path)
    } else if standard {
        name = label[4..].clone()
        directory = tc_native_text("")
        kc_request_path(request, tc_native_text("{label}.k"))
    } else if kc_path_kind(path) == 2 {
        package_dir = true
        directory = path
        name = path_leaf(tr_text(full)).clone()
        at := kc_package_origin(request, true)
        entries := kc_directory(path)
        if entries == 0 {
            sp_error(at, (kc_english() ? "cannot read package directory {label}" : "не прочитать папку пакета {label}"))
            return false
        }
        generated := kc_path_environment(tc_native_text("KONTUR_GENERATED_SOURCE"))
        owner := kc_path_environment(tc_native_text("KONTUR_GENERATED_FOR"))
        if generated == 0 || tr_text(generated) == "" || owner == 0 || !path_same(full, kc_path_full(owner)) {
            generated = 0
        }
        game = path_file(package_child(full, "main.k")) && kc_project_at(loader, full)
        count := package_sources(request, path, entries, generated, main || game, false)
        if game {
            scripts := package_child(path, "scripts")
            if path_folder(scripts) {
                children := kc_directory(scripts)
                if children == 0 {
                    sp_error(at, (kc_english() ? "cannot read directory {tr_text(scripts)}" : "не прочитать папку {tr_text(scripts)}"))
                    return false
                }
                count += package_sources(request, scripts, children, generated, true, true)
            }
        }
        if generated != 0 {
            kc_request_path(request, generated)
            count += 1
        }
        if count == 0 {
            sp_error(at, (kc_english() ? "no .k files in {label}" : "в папке {label} нет файлов .k"))
            return false
        }
    } else {
        if kc_path_kind(path) != 1 {
            return false
        }
        directory = kc_path_parent(path)
        leaf := path_leaf(&label)
        name = path_suffix(leaf, ".k") ? leaf[..leaf.len - 2].clone() : leaf.clone()
        kc_request_path(request, path)
    }
    prefix := package_prefix(loader, &name, main)
    native_name := tc_native_text(&name)
    owner := kc_request_open(request, native_name, directory, prefix, standard, game)
    read_package_sources(request, owner, native_name, main, standard, compiler)
    if package_dir {
        package_modules(request, owner)
    }
    if !standard && !compiler && kc_error_count() == 0 && kc_request_info(request, 4) != 0 {
        package_game(loader, owner)
    }
    if main && tc_text(13, 0) == "android" && kc_path_environment(tc_native_text("KONTUR_GENERATED_FOR")) != 0 {
        package_android_entry(owner, path)
    }
    package_metadata(owner)
    return true
}
