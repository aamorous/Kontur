@safe extern fun kc_fmt_save(path, before, after: int) -> bool

@safe extern fun kc_fmt_overlay(path: int) -> bool

@safe extern fun kc_directory_close(entries: int)

fun kf_excluded(name: &string) -> bool {
    switch name {
    case ".git", ".hg", ".svn", ".build", ".cache", "node_modules", "vendor", "prebuilt", "archive":
        return true
    case "__pycache__", ".venv", "target", "dist", "build", "out", "bin", "obj", "generated":
        return true
    }
    return false
}

fun kf_path(path: int) -> string {
    name := tr_text(path)
    if ed_separator(&name, '\\') < 0 {
        return name
    }
    normalized: string
    normalized.reserve(name.len)
    for i in 0..name.len {
        normalized.push(name[i] == '\\' ? u8('/') : name[i])
    }
    return normalized
}

// A direct file argument deliberately overrides fixture exclusions.
fun kf_fixture(path: &string) -> bool {
    for root in & {"/lang/dev/tests/", "/lang/tests/", "/tests/lang/"} {
        for i in 0..path.len {
            if path[i] != '/' || !tc_instance_starts(path[i..], root) {
                continue
            }
            relative := &path[i + root.len..]
            return (relative.len >= 2 && relative[0] == 'e' && (digit(relative[1]) || relative[1] == '_')) ||
            tc_instance_starts(relative, "pub_errors/") || relative == "48_copies.k"
        }
    }
    return false
}

fun kf_build(path, data: int) -> int {
    if !path_suffix(tr_text(path), ".k") {
        return data
    }
    full := kc_path_full(path)
    generated := kc_path_environment(tc_native_text("KONTUR_GENERATED_SOURCE"))
    if kc_fmt_overlay(full) || (generated != 0 && path_same(full, kc_path_full(generated))) {
        return data
    }
    name := kf_path(full)
    if kf_fixture(&name) {
        return data
    }
    first := 0
    for i in 0..name.len {
        if name[i] == '/' {
            if kf_excluded(name[first..i]) {
                return data
            }
            first = i + 1
        }
    }
    source := tr_text(data)
    formatted := kf_format(&source)
    if formatted == source || !kf_same_tokens(&source, &formatted) {
        return data
    }
    result := tc_native_text(&formatted)
    if !kc_fmt_save(path, data, result) {
        cli_write((kc_english() ? "kontur fmt: {tr_text(path)} — cannot save formatting during build\n" : "kontur fmt: {tr_text(path)} — форматирование при сборке не записано\n"), true)
        return data
    }
    return result
}

struct KfSelection {
    files, errors: int
    visited: map[string, bool]
}

fun kf_collect(selection: *KfSelection, path: int) {
    if kc_path_kind(path) != 2 {
        file := tr_text(path)
        if file == "-" || path_suffix(&file, ".k") {
            kc_cli_push(selection.files, path)
        } else {
            cli_write((kc_english() ? "kontur fmt: expected a .k file, got {file}\n" : "kontur fmt: форматируются только файлы .k: {file}\n"), true)
            selection.errors += 1
        }
        return
    }
    pending: list[int]
    pending.push(path)
    for pending.len != 0 {
        current := pending.pop() or break
        full := tr_text(kc_path_full(current))
        if selection.visited.has(&full) {
            continue
        }
        selection.visited[full] = true
        entries := kc_directory(current)
        if entries == 0 {
            cli_write((kc_english() ? "kontur fmt: cannot read directory {tr_text(current)}\n" : "kontur fmt: не читается каталог {tr_text(current)}\n"), true)
            selection.errors += 1
            continue
        }
        count := kc_directory_length(entries)
        for offset in 0..count {
            index := count - 1 - offset
            item := kc_directory_entry(entries, index, false)
            name := tr_text(item)
            folder := kc_directory_entry(entries, index, true) != 0
            if (folder ? kf_excluded(&name) : !path_suffix(&name, ".k")) {
                continue
            }
            child := kc_path_join(current, item)
            if kf_fixture(kf_path(kc_path_full(child))) {
                continue
            }
            if folder {
                pending.push(child)
            } else {
                kc_cli_push(selection.files, child)
            }
        }
        kc_directory_close(entries)
    }
}

fun kf_process(path: int, check: bool) -> int {
    file := tr_text(path)
    stream := file == "-"
    read := cli_text(stream ? 0 : path)
    if read.nul {
        pos := cli_end(tr_text(read.data))
        cli_write((kc_english() ? "kontur fmt: {file}:{pos.line}:{pos.column}: null byte in source\n" : "kontur fmt: {file}:{pos.line}:{pos.column}: нулевой байт в исходнике\n"), true)
        return 2
    }
    input := read.data
    if input == 0 {
        cli_write((kc_english() ? "kontur fmt: cannot read {file}\n" : "kontur fmt: не читается {file}\n"), true)
        return 2
    }
    original := tr_text(input)
    needs_newline := original.len > 0 && original[original.len - 1] != '\n'
    if needs_newline {
        original.push(u8('\n'))
    }
    formatted := kf_format(&original)
    if !kf_same_tokens(&original, &formatted) {
        cli_write((kc_english() ? "kontur fmt: {file} unchanged. Formatting would change the program (formatter bug)\n" : "kontur fmt: {file} — не тронут: после выравнивания текст читался бы иначе (это ошибка fmt)\n"), true)
        return 2
    }
    if stream {
        cli_write(&formatted)
        return 0
    }
    if !needs_newline && formatted == original {
        return 0
    }
    if !check && !kc_fmt_save(path, input, tc_native_text(&formatted)) {
        cli_write((kc_english() ? "kontur fmt: cannot write {file}\n" : "kontur fmt: не записывается {file}\n"), true)
        return 2
    }
    cli_write("{file}\n")
    return check ? 1 : 0
}

export fun kc_fmt_cli(args, first: int) -> int {
    selection := KfSelection{files: kc_cli_args()}
    check, selected := false, false
    for i in first..kc_native_word(args, -1) {
        word := kc_native_word(args, i)
        if tr_text(word) == "--check" {
            check = true
        } else {
            selected = true
            kf_collect(*selection, word)
        }
    }
    if !selected {
        kf_collect(*selection, tc_native_text("."))
    }
    kc_cli_sort(selection.files)
    status := selection.errors > 0 ? 2 : 0
    previous := 0
    for i in 0..kc_native_word(selection.files, -1) {
        path := kc_native_word(selection.files, i)
        if !path_same(previous, path) {
            code := kf_process(path, check)
            if code > status {
                status = code
            }
            previous = path
        }
    }
    return status
}

