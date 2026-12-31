struct EdEntry {
    name: string
    main: bool
}

fun ed_next(scanner: *Scanner) -> LexKind {
    _ = blanks(*scanner)
    return read_token(*scanner).kind
}

// Probe editor buffers without adding diagnostics, interning string literals
// or treating comments and string contents as top-level declarations.
fun ed_probe(text: &string) -> EdEntry {
    entry: EdEntry
    scanner := Scanner{at: Location{line: 1, column: 1}, limit: text.len, probe: true}
    unsafe {
        scanner.bytes = ptr[u8](text)
    }
    token := ed_next(*scanner)
    if token == LexKind.KwPackage {
        token = ed_next(*scanner)
        if token == LexKind.Ident {
            entry.name = scanner.word.clone()
        }
    }
    if !kb_contains(text, "main") {
        return entry
    }
    depth := 0
    previous := LexKind.Invalid
    for token != LexKind.EOF && token != LexKind.Invalid {
        if depth == 0 && previous == LexKind.KwFun && token == LexKind.Ident && scanner.word == "main" {
            entry.main = true
            break
        }
        if token == LexKind.LBrace {
            depth += 1
        } else if token == LexKind.RBrace && depth != 0 {
            depth -= 1
        }
        previous = token
        token = ed_next(*scanner)
    }
    return entry
}

fun ed_entry(path: int) -> EdEntry {
    input := cli_text(path)
    if input.data == 0 || input.nul {
        return EdEntry{}
    }
    return ed_probe(tr_text(input.data))
}

fun ed_has_main(folder: int) -> bool = kc_path_kind(kc_path_join(folder, tc_native_text("main.k"))) == 1

export fun kc_editor_program(target: int) -> bool {
    if kc_path_kind(target) == 2 {
        return ed_has_main(target)
    }
    return ed_entry(target).main
}

fun ed_separate_example(folder: int, file, name: &string) -> bool {
    files := kc_directory(folder)
    if files == 0 {
        return false
    }
    for i in 0..kc_directory_length(files) {
        if kc_directory_entry(files, i, true) != 0 {
            continue
        }
        leaf := kc_directory_entry(files, i, false)
        other := tr_text(leaf)
        if !path_suffix(&other, ".k") || other == file || other == "build.k" {
            continue
        }
        probe := ed_entry(kc_path_join(folder, leaf))
        if probe.main && probe.name.len != 0 && probe.name != name {
            return true
        }
    }
    return false
}

export fun kc_editor_target(file: int) -> int {
    kind := kc_path_kind(file)
    path := tr_text(file)
    leaf := path_leaf(&path)
    if kind == 1 && leaf == "build.k" || kind == 2 && ed_has_main(file) {
        return file
    }
    folder := kc_path_parent(kc_path_full(file))
    entry: EdEntry
    if leaf != "main.k" && kind == 1 && !ed_has_main(folder) {
        entry = ed_entry(file)
        if entry.main && (entry.name.len == 0 || entry.name == "main") {
            return file
        }
    }
    // A parent project only compiles its own directory and its scripts/.
    // An unrelated ancestor main.k must never replace the requested input.
    if kind == 1 && ed_has_main(folder) {
        return folder
    }
    if kind == 1 && path_leaf(tr_text(folder)) == "scripts" {
        root := kc_path_parent(folder)
        main := package_child(root, "main.k")
        if path_file(main) && (manifest_project(root) || kc_scope_game_call(main)) {
            return root
        }
    }
    if kind == 2 || entry.name.len == 0 || entry.name == "main" ||
    (entry.main && ed_separate_example(folder, leaf, entry.name)) {
        return file
    }
    return folder
}
