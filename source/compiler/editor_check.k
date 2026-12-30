// One worker keeps a single checked program. Its AST, source buffers and
// diagnostics stay in the compiler arena until a change replaces the worker.
@safe extern fun kc_ed_flags(debug, warn, worker: bool)

@safe extern fun kc_ed_overlay(path, copy: int)

@safe extern fun kc_ed_project(folder: int)

@safe extern fun kc_ed_load(target, diagnostics: int) -> int

@safe extern fun kc_ed_check(packages, diagnostics, notes, temps: int)

@safe extern fun kc_ed_copies(target, copies: int)

@safe extern fun kc_ed_new_log() -> int

@safe extern fun kc_ed_diag(log, index, field: int) -> int

@safe extern fun kc_ed_library()

@safe extern fun kc_ir_source_count() -> int

@safe extern fun kc_ed_dependencies() -> int

@safe extern fun kc_cli_send(output: int, errors: bool) -> bool

@safe extern fun kc_cli_input(limit: int) -> int

@safe extern fun kc_jv_signed(value: int) -> int

struct EdOptions {
    file, mode, line, column: int
    hints, copies, worker, debug, warn, incremental, stats: bool
}

struct EdSnapshot {
    target, packages, diagnostics, copies, notes, temps: int
    checked, emitted: bool
    paths: list[string]
    files: map[string, int]
}

fun ed_separator(text: &string, byte: u8) -> int {
    for i in 0..text.len {
        if text[i] == byte {
            return i
        }
    }
    return -1
}

fun ed_coordinate(text: &string) -> int {
    i := 0
    for i < text.len && sh_space(text[i]) {
        i += 1
    }
    negative := i < text.len && text[i] == '-'
    if negative || (i < text.len && text[i] == '+') {
        i += 1
    }
    value := 0
    for i < text.len && digit(text[i]) {
        value = value * 10 + int(text[i]) - 48
        if value > 2147483647 {
            return 0
        }
        i += 1
    }
    return negative ? -value : value
}

fun ed_options(args, first: int) -> EdOptions {
    opt: EdOptions
    count := kc_native_word(args, -1)
    i := first
    for i < count {
        word := kc_native_word(args, i)
        arg := tr_text(word)
        i += 1
        if arg == "--debug" || arg == "--asan" || arg == "--tsan" || arg == "--dev" {
            opt.debug = true
        } else if arg == "--incremental" {
            opt.incremental = true
        } else if arg == "--cache-info" {
            opt.stats = true
        } else if arg == "--lsp-worker" {
            opt.worker = true
        } else if arg == "--hints" {
            opt.hints = true
        } else if arg == "--copies" {
            opt.copies = true
        } else if arg == "--warn-discarded-errors" {
            opt.warn = true
        } else if opt.worker && arg == "--lsp-overlay" && i + 1 < count {
            kc_ed_overlay(kc_path_full(kc_native_word(args, i)), kc_native_word(args, i + 1))
            i += 2
        } else if arg == "--overlay" && i < count {
            pair := tr_text(kc_native_word(args, i))
            i += 1
            split := ed_separator(&pair, '=')
            if split >= 0 {
                kc_ed_overlay(kc_path_full(tc_native_text(pair[..split])), tc_native_text(pair[split + 1..]))
            }
        } else if (arg == "--at" || arg == "--complete" || arg == "--names") && i < count {
            opt.mode = int(arg[2])
            position := tr_text(kc_native_word(args, i))
            i += 1
            split := ed_separator(&position, ':')
            opt.line = ed_coordinate(&position)
            opt.column = split < 0 ? 0 : ed_coordinate(position[split + 1..])
        } else {
            opt.file = word
        }
    }
    if opt.file == 0 {
        opt.file = tc_native_text(".")
    }
    return opt
}

fun ed_count(log: int) -> int = kc_ed_diag(log, -1, 0)

fun ed_position(log, index: int) -> int = kc_ed_diag(log, index, 0)

fun ed_message(log, index: int) -> string = tr_text(kc_ed_diag(log, index, 1))

fun ed_warning(log, index: int) -> bool = kc_ed_diag(log, index, 2) != 0

fun ed_flush(output: int, errors: bool = false) -> bool {
    sent := kc_cli_send(output, errors)
    kc_cp_release(output)
    return sent
}

// Suppress one missing-entry diagnostic when checking a library. The
// incremental cache and the process status must see the same error count.
fun ed_diagnostics(snapshot: &EdSnapshot, log: int, human: bool) {
    output := snapshot.diagnostics
    if !human {
        cp_put(output, "{{\"diagnostics\":[")
    }
    first, probed := true, false
    for i in 0..ed_count(log) {
        message := ed_message(log, i)
        if !probed && tc_instance_starts(&message, (kc_english() ? "missing main function" : "нет процедуры main")) {
            probed = true
            if !kc_editor_program(snapshot.target) {
                kc_ed_library()
                continue
            }
        }
        pos := ed_position(log, i)
        file := kc_vs_read(4, pos, 0)
        if file < 0 || file >= kc_ir_source_count() {
            continue
        }
        line, column := kc_vs_read(4, pos, 1), kc_vs_read(4, pos, 2)
        warning := ed_warning(log, i)
        if human {
            path := tr_text(kc_call_source(file, 3))
            level := warning ? (kc_english() ? "warning" : "предупреждение") : (kc_english() ? "error" : "ошибка")
            cp_put(output, "{path}:{line}:{column}: {level}: {message}\n")
            continue
        }
        if !first {
            cp_put(output, ",")
        }
        first = false
        path := jv_quote(snapshot.paths[file], false)
        cp_put(output, "{{\"file\":{path},\"line\":{line},\"col\":{column},\"msg\":")
        cp_put(output, jv_quote(&message, false))
        if warning {
            cp_put(output, ",\"severity\":2")
        }
        cp_put(output, "}}")
    }
    if !human {
        cp_put(output, "]")
    }
}

fun ed_snapshot(opt: &EdOptions) -> EdSnapshot {
    kc_ed_flags(opt.debug, opt.warn, opt.worker)
    target := kc_editor_target(opt.file)
    kc_ed_project(kc_path_kind(target) == 2 ? target : kc_path_parent(kc_path_full(target)))
    cached := opt.incremental && !opt.worker && !opt.hints && !opt.copies && opt.mode == 0
    if cached {
        when build.os != "web" {
            check_open(target)
        }
    }
    log := kc_ed_new_log()
    packages := kc_ed_load(target, log)
    snapshot := EdSnapshot{target: target, packages: packages, diagnostics: kc_cp_buffer()}
    if kc_gg_errors() == 0 {
        if opt.hints || opt.worker {
            snapshot.notes = kc_ed_new_log()
            snapshot.temps = kc_ed_new_log()
        }
        kc_ed_check(packages, log, snapshot.notes, snapshot.temps)
        snapshot.checked = true
    }
    human := opt.copies && !opt.worker
    if !human {
        for file in 0..kc_ir_source_count() {
            path := tr_text(kc_path_full(kc_call_source(file, 3)))
            // A provisional scan of the containing folder can precede the
            // actual file module. Its last occurrence owns the checked AST.
            snapshot.files[path] = file
            snapshot.paths.push(path)
        }
    }
    ed_diagnostics(&snapshot, log, human)
    if cached {
        when build.os != "web" {
            check_finish(kc_gg_errors() == 0, opt.stats)
        }
    }
    return snapshot
}

fun ed_collect_copies(snapshot: *EdSnapshot) {
    if !snapshot.emitted && kc_gg_errors() == 0 {
        snapshot.copies = kc_ed_new_log()
        kc_ed_copies(snapshot.target, snapshot.copies)
        snapshot.emitted = true
    }
}

struct EdCopyLink {
    index, next: int
}

struct EdCopyLines {
    heads, last: map[int, int]
    links: list[EdCopyLink]
}

// Index the log in reverse so each line keeps the original order of copies.
// Read each affected source once, ending at its last reported line.
fun ed_copy_lines(log: int) -> EdCopyLines {
    rows: EdCopyLines
    count := ed_count(log)
    for offset in 0..count {
        index := count - 1 - offset
        pos := ed_position(log, index)
        file, line := kc_vs_read(4, pos, 0), kc_vs_read(4, pos, 1)
        if file < 0 || line <= 0 {
            continue
        }
        key := ed_key(file, line)
        previous := rows.heads.get(key) or -1
        rows.heads[key] = rows.links.len
        rows.links.push({index: index, next: previous})
        last := rows.last.get(file) or 0
        if line > last {
            rows.last[file] = line
        }
    }
    return rows
}

fun ed_copy_file(output, file, log: int, rows: &EdCopyLines) -> int {
    last := rows.last.get(file) or return 0
    path := tr_text(kc_call_source(file, 3))
    text := tr_text(kc_call_source(file, 5))
    start, count := 0, 0
    for line in 1..last + 1 {
        end := start
        for end < text.len && text[end] != '\n' {
            end += 1
        }
        slot := rows.heads.get(ed_key(file, line)) or -1
        if slot >= 0 {
            source := sh_trim(text[start..end])
            for slot >= 0 {
                link := rows.links[slot]
                message := ed_message(log, link.index)
                cp_put(output, (kc_english() ? "{path}:{line}: copy — {message}\n    {source}\n" : "{path}:{line}: копия — {message}\n    {source}\n"))
                count += 1
                slot = link.next
            }
        }
        if end < text.len {
            end += 1
        }
        start = end
    }
    return count
}

fun ed_print_copies(snapshot: &EdSnapshot) -> int {
    if !ed_flush(snapshot.diagnostics, true) || kc_gg_errors() != 0 {
        return 1
    }
    output := kc_cp_buffer()
    count := 0
    rows := ed_copy_lines(snapshot.copies)
    for i in 0..kc_ed_package(snapshot.packages, -1) {
        owner := kc_ed_package(snapshot.packages, i)
        if kc_sp_package(owner, 0) != 0 || kc_sp_package(owner, 1) != 0 {
            continue
        }
        for j in 0..kc_sp_count(1, owner) {
            file := kc_sp_file(kc_sp_item(1, owner, j))
            count += ed_copy_file(output, file, snapshot.copies, &rows)
            if kc_cp_length(output) >= 65536 && !ed_flush(output) {
                return 1
            }
        }
    }
    if count == 0 {
        cp_put(output, (kc_english() ? "no implicit copies\n" : "автоматических копий значений нет\n"))
    } else {
        cp_put(output, (kc_english() ? "implicit copies: {count}\n" : "автоматических копий значений: {count}\n"))
    }
    return ed_flush(output) ? 0 : 1
}

enum EdHint {
    Copy
    Note
    Temporary
}

struct EdHintOutput {
    buffer, first, last: int
    lsp, comma: bool
    source: LsText
}

// Render check --hints and LSP inlay hints from the same log. LSP positions
// are converted here, while this worker still has the matching source.
fun ed_hints(snapshot: &EdSnapshot, dest: *EdHintOutput, path: &string, kind: EdHint) {
    log := kind == EdHint.Note ? snapshot.notes : kind == EdHint.Copy ? snapshot.copies : snapshot.temps
    output := dest.buffer
    cursor := EdCursor{line: 1, column: 1}
    for i in 0..ed_count(log) {
        pos := ed_position(log, i)
        file := kc_vs_read(4, pos, 0)
        if file < 0 || file >= snapshot.paths.len || snapshot.paths[file] != path {
            continue
        }
        line, column := kc_vs_read(4, pos, 1), kc_vs_read(4, pos, 2)
        row := line - 1
        if dest.lsp && (row < dest.first || row > dest.last) {
            continue
        }
        if dest.comma {
            cp_put(output, ",")
        }
        dest.comma = true
        if dest.lsp {
            // A declaration can be visited after one of its children. Never
            // rescan the entire prefix for an earlier node or a distant line.
            if line < cursor.line || (line == cursor.line && column < cursor.column) || line - cursor.line >= 16 {
                start := ls_start(dest.source, row)
                cursor = EdCursor{line: line, column: 1, offset: start < 0 ? dest.source.text.len : start}
            }
            units := ed_advance(*cursor, dest.source.text, line, column)
            cp_put(output, "{{\"position\":{{\"line\":{row},\"character\":{units}}},")
        } else {
            cp_put(output, "{{\"line\":{line},\"col\":{column},")
        }
        message := ed_message(log, i)
        start := 0
        if kind == EdHint.Note {
            tab := ed_separator(&message, '\t')
            label := jv_quote(message[..(tab < 0 ? message.len : tab)], false)
            cp_put(output, "\"label\":{label},")
            start = tab + 1
        } else if dest.lsp {
            cp_put(output, kind == EdHint.Copy ? (kc_english() ? "\"label\":\"copy\"," : "\"label\":\"копия\",") : "\"label\":\"temp\",")
        }
        if dest.lsp {
            cp_put(output, kind == EdHint.Note ? "\"paddingLeft\":false,\"tooltip\":" : "\"paddingLeft\":true,\"tooltip\":")
        } else {
            cp_put(output, "\"msg\":")
        }
        cp_put(output, jv_quote(message[start..], false))
        cp_put(output, "}}")
    }
}

struct EdDependencies {
    output: int
    seen: map[string, bool]
}

fun ed_dependency(deps: *EdDependencies, path: &string) {
    if deps.seen.has(path) {
        return
    }
    if deps.seen.len != 0 {
        cp_put(deps.output, ",")
    }
    deps.seen[path] = true
    cp_put(deps.output, jv_quote(path, false))
}

fun ed_ready(snapshot: &EdSnapshot, output: int) {
    cp_put(output, ",\"ready\":true,\"checked\":{snapshot.checked},\"sources\":[")
    deps := EdDependencies{output: output}
    for path in &snapshot.paths {
        ed_dependency(*deps, path)
    }
    for i in 0..kc_ed_package(snapshot.packages, -1) {
        owner := kc_ed_package(snapshot.packages, i)
        for j in 0..kc_cp_header(owner, -1) {
            path := kc_path_full(kc_cp_header(owner, j))
            if kc_path_kind(path) == 1 {
                ed_dependency(*deps, tr_text(path))
            }
        }
    }
    watched := kc_ed_dependencies()
    for i in 0..kc_native_word(watched, -1) {
        ed_dependency(*deps, tr_text(kc_native_word(watched, i)))
    }
    cp_put(output, "]")
}

fun ed_reply(snapshot: *EdSnapshot, output: int, opt: &EdOptions, ready: bool) {
    if opt.hints {
        ed_collect_copies(*snapshot)
    }
    path := tr_text(kc_path_full(opt.file))
    file := snapshot.files.get(&path) or -1
    kc_cp_copy(output, snapshot.diagnostics)
    if opt.mode == 's' {
        cp_put(output, ",\"semanticTokens\":")
        kc_editor_tokens(output, snapshot.packages, file)
    }
    if opt.hints {
        dest := EdHintOutput{buffer: output}
        cp_put(output, ",\"copies\":[")
        ed_hints(&snapshot, *dest, &path, EdHint.Copy)
        cp_put(output, "],\"notes\":[")
        dest.comma = false
        ed_hints(&snapshot, *dest, &path, EdHint.Note)
        cp_put(output, "],\"temps\":[")
        dest.comma = false
        ed_hints(&snapshot, *dest, &path, EdHint.Temporary)
        cp_put(output, "]")
    }
    if opt.mode == 'n' || (opt.mode != 0 && opt.mode != 's' && snapshot.checked) {
        kc_editor_query(output, snapshot.packages, snapshot.checked ? file : -1, opt.line, opt.column, opt.mode)
    }
    if ready {
        ed_ready(&snapshot, output)
    }
    cp_put(output, "}}")
}

fun ed_request(command, file: int) -> EdOptions {
    opt := EdOptions{file: file}
    path := kc_jv_text(jv_get(command, "file"))
    if tr_text(path).len != 0 {
        opt.file = path
    }
    mode := jv_text(command, "mode")
    if mode == "at" || mode == "complete" || mode == "names" || mode == "semantic" {
        opt.mode = int(mode[0])
    }
    if mode == "lsp-tokens" || mode == "lsp-hints" {
        opt.mode = mode == "lsp-tokens" ? int('S') : int('H')
        opt.line = jv_int(command, "first")
        opt.column = jv_int(command, "last", 2147483647)
        return opt
    }
    opt.hints = mode == "hints"
    opt.line = kc_jv_signed(jv_get(command, "line"))
    opt.column = kc_jv_signed(jv_get(command, "col"))
    return opt
}

// Only the server's private requests use LSP-shaped payloads. The ordinary
// worker protocol remains available to tools consuming compiler coordinates.
fun ed_direct(snapshot: *EdSnapshot, output: int, opt: &EdOptions) {
    path := tr_text(kc_path_full(opt.file))
    file := snapshot.files.get(&path) or -1
    if opt.mode == 'S' {
        cp_put(output, "{{\"data\":")
        kc_editor_tokens(output, snapshot.packages, file)
        cp_put(output, "}}")
        return
    }
    cp_put(output, "[")
    if file >= 0 {
        ed_collect_copies(*snapshot)
        source := ls_index(tr_text(kc_call_source(file, 5)))
        dest := EdHintOutput{buffer: output, lsp: true, first: opt.line, last: opt.column, source: source}
        ed_hints(&snapshot, *dest, &path, EdHint.Temporary)
        ed_hints(&snapshot, *dest, &path, EdHint.Copy)
        ed_hints(&snapshot, *dest, &path, EdHint.Note)
    }
    cp_put(output, "]")
}

fun ed_reply_prefix(id: int) -> string = "{{\"id\":{id},\"result\":"

// Keep the worker's arena bounded. Invalid input must not leave a partial
// result on stdout, where the transport could mistake it for the next job.
fun ed_worker(snapshot: *EdSnapshot, file: int) -> int {
    output := kc_cp_buffer()
    ed_reply(*snapshot, output, EdOptions{file: file}, true)
    cp_put(output, "\n")
    if !ed_flush(output) {
        return 1
    }
    for _ in 0..256 {
        input := kc_cli_input(65536)
        if input == 0 {
            break
        }
        if input == -1 {
            return 1
        }
        command := kc_jv_parse(input)
        if command == 0 {
            return 1
        }
        id := kc_jv_signed(jv_get(command, "id"))
        cp_put(output, ed_reply_prefix(id))
        opt := ed_request(command, file)
        if opt.mode == 'S' || opt.mode == 'H' {
            ed_direct(*snapshot, output, &opt)
        } else {
            ed_reply(*snapshot, output, &opt, false)
        }
        cp_put(output, "}}\n")
        if !ed_flush(output) {
            return 1
        }
    }
    return kc_gg_errors() == 0 ? 0 : 1
}

export fun kc_editor_check(args, first: int) -> int {
    opt := ed_options(args, first)
    snapshot := ed_snapshot(&opt)
    if opt.worker {
        return ed_worker(*snapshot, opt.file)
    }
    if opt.copies {
        ed_collect_copies(*snapshot)
        return ed_print_copies(&snapshot)
    }
    output := kc_cp_buffer()
    ed_reply(*snapshot, output, &opt, false)
    cp_put(output, "\n")
    return ed_flush(output) && kc_gg_errors() == 0 ? 0 : 1
}
