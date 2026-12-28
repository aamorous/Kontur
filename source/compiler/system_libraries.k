// Search the target compiler's folders first. Keep the parsed list only for
// this package graph, so a second target or toolchain cannot inherit it.
@safe extern fun kc_native_words(text: int) -> int

library_folders: list[string]

fun library_split(paths: &string, separator: u8) -> list[string] {
    result: list[string]
    start := 0
    for i in 0..paths.len + 1 {
        if i == paths.len || paths[i] == separator {
            if i != start {
                result.push(paths[start..i].clone())
            }
            start = i + 1
        }
    }
    return result
}

fun library_add_paths(paths: &string) {
    separator := kc_sp_host_windows() ? u8(';') : u8(':')
    for path in library_split(paths, separator) {
        library_folders.push(path)
    }
}

fun library_directories() {
    if library_folders.len != 0 {
        return
    }
    report := cc_native_query(0, tc_native_text("-print-search-dirs"), 0)
    if report != 0 {
        for line in sh_lines(tr_text(report)) {
            if !sh_starts(&line, "libraries:") {
                continue
            }
            first := 10
            for first < line.len && (line[first] == ' ' || line[first] == '=') {
                first += 1
            }
            library_add_paths(&line[first..])
        }
    }
    library_add_paths(tr_text(kc_path_environment(tc_native_text("LIBRARY_PATH"))))
    prefix := tr_text(kc_path_environment(tc_native_text("PREFIX")))
    if prefix.len != 0 {
        library_folders.push("{prefix}/lib")
    }
    for dir in & {"/usr/local/lib", "/usr/lib", "/usr/lib64", "/lib", "/usr/lib/x86_64-linux-gnu", "/lib/x86_64-linux-gnu", "/usr/lib/aarch64-linux-gnu", "/lib/aarch64-linux-gnu", "/opt/homebrew/lib"} {
        library_folders.push(dir.clone())
    }
}

fun library_link(owner: int, header: &string) {
    library_directories()
    end := path_suffix(header, ".h") ? header.len - 2 : header.len
    parts := library_split(header[..end], u8('/'))
    for index in 0..parts.len {
        name := &parts[parts.len - index - 1]
        for folder in &library_folders {
            for extension in & {".so", ".a", ".dylib"} {
                if path_file(tc_native_text("{folder}/lib{name}{extension}")) {
                    native_input(owner, NativeInput.Link, tc_native_text("-l{name}"))
                    return
                }
            }
        }
    }
    for index in 0..parts.len {
        name := &parts[parts.len - index - 1]
        if name[0] == '-' {
            continue
        }
        text := cc_native_query(tc_native_text("pkg-config"), tc_native_text("--libs"), tc_native_text(name))
        if text == 0 {
            continue
        }
        words := kc_native_words(text)
        count := kc_native_word(words, -1)
        if count > 0 {
            for i in 0..count {
                native_input(owner, NativeInput.Link, kc_native_word(words, i))
            }
            return
        }
    }
}
