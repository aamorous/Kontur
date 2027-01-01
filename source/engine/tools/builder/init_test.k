package builder

import "std:strings"

@test fun engine_starter_writes_a_single_editable_main_and_never_replaces_it() -> void or string {
    discover_root()?
    base := "{root}/.build/builder-init-{pid()}"
    defer {
        _ = remove_tree(&base)
    }
    folder := "{base}/Новая игра"
    create_starter(&folder)?
    names := list_dir(&folder)?
    assert(names.len == 1 && names[0] == "main.k")
    path := "{folder}/main.k"
    original := read(&path)?
    assert(original == engine_starter())
    assert(strings.contains(&original, "config.game(") && strings.contains(&original, "settings: game_window()"))
    write(&path, "fun main() {{}}\n")?
    switch create_starter(&folder) {
    case ok:
        return fail "overwrote an existing game"
    case fail:
    }
    assert(read(&path)? == "fun main() {{}}\n")
    return ok
}

@test fun engine_starter_rejects_conflicting_entries_and_invalid_arguments() -> void or string {
    discover_root()?
    base := "{root}/.build/builder-init-existing-{pid()}"
    defer {
        _ = remove_tree(&base)
    }
    for name in &list[string] {
        "scripts/main.k", "project.manifest"
    } {
        mkdir("{base}/scripts")?
        path := "{base}/{name}"
        write(&path, "existing")?
        switch create_starter(&base) {
        case ok:
            return fail "would hide {name}"
        case fail:
        }
        assert(kind("{base}/main.k") == 0 && read(&path)? == "existing")
        remove(&path)?
    }
    for extra in &list[string] {
        "--engine", "--wrong", "--print", "second", ""
    } {
        args: list[string] = {"kontur", "init", "--engine", base.clone(), extra.clone()}
        switch init_command(&args) {
        case ok:
            return fail "accepted unexpected argument {extra}"
        case fail:
        }
        assert(kind("{base}/main.k") == 0)
    }
    return ok
}
