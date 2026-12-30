when build.os != "web" {
    // Preprocessed C retains string and character literals. A literal that
    // mentions the entry point or marker must never select a different body.
    fun hot_token(text, needle: &string) -> int {
        i := 0
        for i < text.len {
            if text[i] == '"' || text[i] == '\'' {
                i = hot_quote(text, i)
                continue
            }
            if text[i] == needle[0] && (i == 0 || !hot_word(text[i - 1])) && sh_starts(text[i..], needle) {
                return i
            }
            i += 1
        }
        return -1
    }

    fun hot_include(path: int, line: &string, includes: &list[int]) -> int {
        i := hot_blanks(line, 0)
        if i >= line.len || line[i] != '#' {
            return 0
        }
        i = hot_blanks(line, i + 1)
        if !sh_starts(line[i..], "include") {
            return 0
        }
        i = hot_blanks(line, i + 7)
        if i >= line.len || (line[i] != '"' && line[i] != '<') {
            return 0
        }
        end := hot_until(line, i + 1, line[i] == '"' ? u8('"') : u8('>'))
        if end == line.len {
            return 0
        }
        raw := tc_native_text(line[i + 1..end])
        local := kc_path_join(kc_path_parent(path), raw)
        if kc_path_kind(local) == 1 {
            return local
        }
        for dir in &includes {
            candidate := kc_path_join(dir, raw)
            if kc_path_kind(candidate) == 1 {
                return candidate
            }
        }
        return 0
    }

    // Traverse every preprocessor branch, including inactive backends. Keep
    // depth-first source order without recursing through project headers.
    fun hot_native_files(digest: int, includes: &list[int]) {
        roots: list[int]
        for i in 0..cp_count(CpTable.Packages) {
            files := kc_cc_files(cp_item(CpTable.Packages, i))
            for j in 0..kc_native_word(files, -1) {
                path := kc_native_word(files, j)
                if !sh_starts(tr_text(path), "-") {
                    roots.push(path)
                }
            }
        }
        seen: map[string, bool]
        pending: list[int]
        for root in &roots {
            pending.push(root)
            for {
                next := pending.pop() or break
                file := kc_path_full(next)
                key := tr_text(file)
                if seen.has(&key) {
                    continue
                }
                seen[key.clone()] = true
                input := kc_sh_fs(4, file, 0)
                pointer := sh_read(input, 6, 0)
                if pointer == 0 {
                    cli_fatal((kc_english() ? "hot reload: cannot read {key}" : "hotreload: не прочитать {key}"))
                }
                kc_ir_hash_text(digest, file)
                kc_cache_raw(digest, pointer, sh_read(input, 6, 1))
                text := tr_text(pointer)
                end := text.len
                for end > 0 {
                    start := end
                    for start > 0 && text[start - 1] != '\n' {
                        start -= 1
                    }
                    dep := hot_include(file, text[start..end], includes)
                    if dep != 0 {
                        pending.push(dep)
                    }
                    end = start - 1
                }
            }
        }
    }

    // A borrowed list and an owning list can have the same C layout. Make
    // lifetime contracts and write effects part of the reload boundary too.
    fun hot_contract(digest, procedure: int) {
        kc_ir_hash_text(digest, kc_gi_c_name(procedure))
        ir_key_text(digest, tc_name(kc_tc_proc(procedure, 1)))
        view := kc_ir_proc(procedure, 6, 0)
        from := vf_slot_bits(procedure, -1)
        ir_key_text(digest, "{view}:{from}")
        for i in 0..kc_tc_proc(procedure, 6) {
            mode := kc_tc_parameter(procedure, i, 1)
            variadic := kc_tc_parameter(procedure, i, 2)
            name := tc_name(kc_tc_parameter(procedure, i, 0))
            ir_key_text(digest, "{mode}:{variadic}:{name}")
        }
        for path in &vf_slot_paths(procedure, -1) {
            kc_ir_hash_text(digest, path)
        }
        for i in 0..kc_vc_read(7, procedure, 0) {
            ir_key_text(digest, "result:{i}:{vf_slot_bits(procedure, i)}")
            for path in &vf_slot_paths(procedure, i) {
                kc_ir_hash_text(digest, path)
            }
        }
        writes := ep_effect_paths(procedure)
        for i in 0..kc_ep_read(1, writes, 0) {
            path := kc_ep_item(1, writes, i)
            symbol := kc_ep_read(0, path, 0)
            name := kc_ob_read(3, symbol, 6)
            if name != 0 {
                kc_ir_hash_text(digest, name)
            } else {
                ir_key_text(digest, tc_text(4, symbol))
            }
            ir_key_text(digest, borrow_path_text(path))
        }
    }

    // main has already run. Include its complete startup body so changes
    // to window configuration or initialization restart the host.
    fun hot_startup(digest: int, body: &string, procedure: int) {
        target := "{tr_text(kc_gi_c_name(procedure))}__hot_impl("
        start := hot_token(body, &target)
        if start < 0 {
            cli_fatal("hotreload: missing startup procedure")
        }
        at := hot_until(body, start, '{')
        if at == body.len {
            cli_fatal("hotreload: missing startup body")
        }
        depth := 0
        for at < body.len {
            ch := body[at]
            if ch == '\'' || ch == '"' {
                at = hot_quote(body, at)
                continue
            }
            at += 1
            if ch == '{' {
                depth += 1
            } else if ch == '}' {
                depth -= 1
                if depth == 0 {
                    break
                }
            }
        }
        if depth != 0 {
            cli_fatal("hotreload: incomplete startup body")
        }
        startup := hot_flatten(body[start..at])
        ir_key_text(digest, startup.text)
    }

    fun hot_schema(shared, body: &string, labels, command, flags: int, includes: &list[int]) -> string {
        digest := kc_ir_digest()
        ir_key_text(digest, "kontur-engine-hot-v2")
        native := kc_path_environment(tc_native_text("KONTUR_TCC_NATIVE_CC"))
        ir_key_text(digest, native == 0 ? "cc" : tr_text(native))
        for i in 0..flags {
            kc_ir_hash_text(digest, kc_native_word(command, i))
        }
        ir_key_text(digest, shared)
        for i in 0..kc_native_word(labels, -1) {
            kc_ir_hash_text(digest, kc_native_word(labels, i))
        }
        startup := 0
        for i in 0..cp_count(CpTable.Procedures) {
            pr := cp_item(CpTable.Procedures, i)
            hot_contract(digest, pr)
            if kc_sp_package(kc_tc_proc(pr, 4), 2) != 0 && tr_text(kc_call_proc(pr, 3, 0)) == "main" {
                startup = pr
            }
        }
        hot_native_files(digest, includes)
        if startup != 0 {
            hot_startup(digest, body, startup)
        }
        return tr_text(kc_ir_finish(digest))
    }
}
