when build.os != "web" {
    // Migrate a directory in two passes. Resolve local names and explicit file
    // modules before deciding whether an apparent return is actually a call.
    struct ReturnMigration {
        check, edits, changed, failed: bool
        visited: map[string, bool]
    }

    @safe extern fun kc_migration_mode(debug, hot: bool)

    @safe extern fun kc_source_bind(file, owner: int)

    fun migration_error(mode: *ReturnMigration, message: &string) {
        cli_write("kontur migrate-returns: {message}\n", true)
        mode.failed = true
    }

    // Check top-level shadowing without loading dependencies or C headers.
    fun migration_shadow(node, owner, source: int) {
        if DeclKind(kc_sp_decl(node, 0)) == DeclKind.Import {
            return
        }
        d := gd_header(node, owner)
        name := tr_text(d.name)
        if name != "ok" && name != "fail" && name != "panic" {
            return
        }
        symbol := gd_symbol(d, TcSymbolKind.Variable)
        if d.local {
            kc_gd_private(source, d.name, symbol)
        } else {
            kc_sp_scope_put(kc_tc_package_scope(owner), d.name, symbol)
        }
    }

    // Apply insertions in source order. Refuse to write a partial file if a return
    // position no longer matches its spelling in this snapshot.
    fun migration_changes(output, node, owner: int, edits, check: bool) -> int {
        source := kc_sp_file(node)
        file := EdFile{owner: owner, node: node}
        marks := ed_mark_returns(&file, source, true)
        if marks.len == 0 || check && !edits {
            return marks.len
        }
        text := tr_text(kc_call_source(source, 5))
        path := jv_quote(tr_text(kc_call_source(source, 3)), false)
        cursor := EdCursor{line: 1, column: 1}
        start := 0
        found := 0
        for i in 0..kc_ed_token(node, -1, 0) {
            if kc_ed_token(node, i, 3) == 0 {
                continue
            }
            line := kc_ed_token(node, i, 1)
            column := kc_ed_token(node, i, 2)
            mark := marks.get(ed_key(line, column)) or continue
            if edits {
                kind := mark.syntax == ScReturnSyntax.LegacyResult ? "result" : "tail"
                cp_put(output, "{{\"path\":{path},\"line\":{line},\"col\":{column},\"kind\":\"{kind}\"}}\n")
            } else {
                _ = ed_advance(*cursor, &text, line, column)
                if cursor.line != line || cursor.column != column {
                    return -1
                }
                cp_put(output, text[start..cursor.offset])
                cp_put(output, "return ")
                start = cursor.offset
            }
            found += 1
        }
        if found != marks.len {
            return -1
        }
        if !edits {
            cp_put(output, text[start..])
        }
        return found
    }

    fun migration_file(mode: *ReturnMigration, file: &EdFile) {
        path := package_input_path(file.node)
        output := kc_cp_buffer()
        defer kc_cp_release(output)
        count := migration_changes(output, file.node, file.owner, mode.edits, mode.check)
        if count < 0 {
            migration_error(*mode, (kc_english() ? "cannot match positions in {tr_text(path)}" : "не удалось сопоставить позиции в {tr_text(path)}"))
            return
        }
        if count == 0 {
            return
        }
        mode.changed = true
        if mode.edits {
            if !kc_cli_send(output, false) {
                migration_error(*mode, (kc_english() ? "cannot report edits for {tr_text(path)}" : "не удалось вывести изменения для {tr_text(path)}"))
            }
            return
        }
        if !mode.check && !kc_fmt_save(path, kc_source_info(file.node, 1), kc_ir_buffer_text(output)) {
            migration_error(*mode, (kc_english() ? "cannot update {tr_text(path)}" : "не удалось обновить {tr_text(path)}"))
            return
        }
        cli_write("{tr_text(path)}\n")
    }

    fun migration_package(mode: *ReturnMigration, paths: &list[int]) {
        if paths.len == 0 {
            return
        }
        files: list[EdFile]
        modules: map[string, bool]
        packages: map[string, int]
        for path in &paths {
            read := cli_text(path)
            if read.data == 0 || read.nul {
                if read.nul {
                    at := cli_end(tr_text(read.data))
                    migration_error(*mode, (kc_english() ? "{tr_text(path)}:{at.line}:{at.column}: null byte in source" : "{tr_text(path)}:{at.line}:{at.column}: нулевой байт в исходнике"))
                } else {
                    migration_error(*mode, (kc_english() ? "cannot read {tr_text(path)}" : "не читается {tr_text(path)}"))
                }
                // A missing declaration could change which names are shadowed.
                if !mode.edits {
                    return
                }
                continue
            }
            before := kc_error_count()
            node := kc_source_append(0, path, read.data, 0)
            if before != kc_error_count() {
                mode.failed = true
                if !mode.edits {
                    return
                }
            } else {
                files.push(EdFile{node: node})
            }
            for index in 0..kc_sp_count(3, node) {
                declaration := kc_sp_item(3, node, index)
                if DeclKind(kc_sp_decl(declaration, 0)) != DeclKind.Import {
                    continue
                }
                raw := kc_sp_decl(declaration, 2)
                name := tr_text(raw)
                if !path_suffix(&name, ".k") || tc_instance_starts(&name, "std:") {
                    continue
                }
                imported := kc_path_absolute(raw) ? raw : kc_path_join(kc_path_parent(path), raw)
                modules[tr_text(kc_path_canonical(imported))] = true
            }
        }
        for file in *files {
            path := package_input_path(file.node)
            key := modules.has(tr_text(path)) ? path : kc_source_info(file.node, 0)
            name := tr_text(key)
            owner := packages.get(&name) or 0
            if owner == 0 {
                owner = kc_virtual_package(key, tc_native_text(""), false)
                kc_sp_package_scope(owner, kc_sp_new_scope())
                packages[name] = owner
            }
            file.owner = owner
            kc_source_bind(file.node, owner)
            for index in 0..kc_sp_count(3, file.node) {
                migration_shadow(kc_sp_item(3, file.node, index), owner, kc_sp_file(file.node))
            }
        }
        for file in &files {
            migration_file(*mode, file)
        }
    }

    fun migration_visit(mode: *ReturnMigration, start: int) {
        pending: list[int]
        pending.push(start)
        for pending.len > 0 {
            raw := pending.pop() or break
            path := kc_path_canonical(raw)
            name := tr_text(path)
            if mode.visited.has(&name) {
                continue
            }
            mode.visited[name] = true
            paths: list[int]
            if kc_path_kind(path) != 2 {
                if !path_suffix(&name, ".k") {
                    migration_error(*mode, (kc_english() ? "expected a .k source or directory, got {name}" : "нужен исходник .k или папка: {name}"))
                    continue
                }
                paths.push(path)
            } else {
                entries := kc_directory(path)
                if entries == 0 {
                    migration_error(*mode, (kc_english() ? "cannot read {name}" : "не читается {name}"))
                    continue
                }
                count := kc_directory_length(entries)
                for i in 0..count {
                    item := kc_directory_entry(entries, i, false)
                    leaf := tr_text(item)
                    if kc_directory_entry(entries, i, true) == 0 && path_suffix(&leaf, ".k") && platform_file(&leaf) {
                        child := kc_path_canonical(kc_path_join(path, item))
                        key := tr_text(child)
                        if !mode.visited.has(&key) {
                            mode.visited[key] = true
                            paths.push(child)
                        }
                    }
                }
                for offset in 0..count {
                    index := count - 1 - offset
                    item := kc_directory_entry(entries, index, false)
                    if kc_directory_entry(entries, index, true) != 0 && !kf_excluded(tr_text(item)) {
                        pending.push(kc_path_join(path, item))
                    }
                }
                kc_directory_close(entries)
            }
            migration_package(*mode, &paths)
        }
    }

    export fun kc_migrate_returns(args: int) -> int {
        mode: ReturnMigration
        paths: list[int]
        debug, hot := false, false
        for i in 2..kc_native_word(args, -1) {
            raw := kc_native_word(args, i)
            arg := tr_text(raw)
            switch arg {
            case "--check":
                mode.check = true
            case "--edits":
                mode.edits = true
            case "--debug":
                debug = true
            case "--hot":
                hot = true
            default:
                if tc_instance_starts(&arg, "-") {
                    kc_cli_fatal(tc_native_text((kc_english() ? "kontur migrate-returns: unknown flag {arg}" : "kontur migrate-returns: неизвестный флаг {arg}")))
                }
                paths.push(raw)
            }
        }
        if paths.len == 0 || mode.check && mode.edits {
            kc_cli_fatal(tc_native_text((kc_english() ? "kontur migrate-returns [--check|--edits] file.k|dir ..." : "kontur migrate-returns [--check|--edits] файл.k|папка ...")))
        }
        migrating_returns = true
        kc_migration_mode(debug, hot)
        for path in &paths {
            migration_visit(*mode, path)
        }
        return mode.failed ? 2 : mode.check && mode.changed ? 1 : 0
    }
}
