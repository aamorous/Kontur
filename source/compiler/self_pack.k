when build.os != "web" {
    // Only explicit inputs in the template belong in the distribution. In
    // particular, never walk a developer's engine directory or tool caches.
    fun pack_source_file(out: *string, root: int, name: &string) {
        binary := path_suffix(name, ".base64")
        relative := &name[..binary ? name.len - 7 : name.len]
        if relative.len == 0 || relative[0] == '/' || kb_contains(relative, "..") ||
        kb_contains(relative, "\\") || kb_contains(relative, ":") {
            cli_fatal("kontur self pack: invalid input {name}")
        }
        path := package_child(root, relative)
        if kc_path_kind(path) != 1 || (!kc_sp_host_windows() && !path_same(kc_path_full(path), path)) {
            cli_fatal((kc_english() ? "kontur self pack: expected a file at {tr_text(path)}" : "kontur self pack: нужен файл {tr_text(path)}"))
        }
        if binary {
            encoded: string
            asset_base64(asset_bytes(path), *encoded)
            start := 0
            for start < encoded.len {
                end := start + 120 < encoded.len ? start + 120 : encoded.len
                out.push(encoded[start..end])
                out.push(u8(10))
                start = end
            }
            return
        }
        text := tr_text(kc_self_normalize(self_input(path)))
        if sh_starts(&text, "//@end\n") || kb_contains(&text, "\n//@end\n") || kb_contains(&text, "\n//@file ") {
            cli_fatal("kontur self pack: reserved file marker in {name}")
        }
        out.push(&text)
        if !path_suffix(&text, "\n") {
            out.push(u8(10))
        }
    }

    fun pack_source_tree(root: int, minimal: bool) -> string {
        template := asset_text(package_child(root, "kontur.c.in"))
        out: string
        seen: map[string, bool]
        at := 0
        full, engine, native: bool
        for at < template.len {
            range := source_line(&template, at)
            line := source_text(&template, range)
            at = range.next
            if line == "//@full-begin" && !engine {
                engine = true
                full = true
                continue
            }
            if line == "//@full-end" && full {
                full = false
                continue
            }
            if full && minimal {
                continue
            }
            if line == "//@native" && !native {
                native = true
                if minimal {
                    out.push("#define KONTUR_LANGUAGE_ONLY 1\n")
                }
                pack_source_file(*out, root, "compiler/native.c")
                continue
            }
            start := 0
            for start < line.len && (line[start] == ' ' || line[start] == '\t') {
                start += 1
            }
            if !kf_prefix(line, start, "//@include ") {
                out.push(line)
                out.push(u8(10))
                continue
            }
            name := &line[start + 11..]
            if seen.has(name) || sh_trim(source_text(&template, source_line(&template, at))) != "//@end" {
                cli_fatal("kontur self pack: duplicate or incomplete section {name}")
            }
            seen[name.clone()] = true
            out.push("{line[..start]}//@file {name}\n")
            pack_source_file(*out, root, name)
        }
        if full || !engine || !native || !self_section(&out, false).valid || !self_section(&out, true).valid {
            cli_fatal("kontur self pack: invalid source/kontur.c.in")
        }
        return out
    }

    fun pack_seed(compiler: int) -> bool {
        result := cli_capture(host_args({tr_text(compiler), "self", "seed", "--write"}))
        if result.code != 0 {
            cli_write("{result.errors}{result.output}", true)
        }
        return result.code == 0
    }

    // A change to the runtime or the C generator can affect its own seed.
    // Compile the candidate in isolation and require it to reproduce itself
    // before replacing the last working single-file distribution.
    fun pack_reproduce(work, path: int) -> bool {
        compiler := package_child(work, kc_sp_host_windows() ? "seed.exe" : "seed")
        for _ in 0..3 {
            previous := self_input(path)
            command := kc_native_words(cc_driver())
            cli_words(command, "-O0 -DK_READ_SELF -fwrapv -fno-strict-aliasing")
            if !kc_sp_host_windows() {
                cli_word(command, "-pthread")
            }
            kc_cli_push(command, path)
            cli_words(command, "-lm -o")
            kc_cli_push(command, compiler)
            build := cli_capture(command)
            if build.code != 0 {
                cli_write("{build.errors}{build.output}", true)
                return false
            }
            if !pack_seed(compiler) {
                return false
            }
            if kc_bf_text_equal(previous, self_input(path)) {
                return true
            }
        }
        cli_write("kontur self pack: bootstrap did not reproduce itself\n", true)
        return false
    }

    fun self_pack(args: int) -> int {
        check, minimal: bool
        for i in 3..kc_native_word(args, -1) {
            arg := driver_arg(args, i)
            if !check && arg == "--check" {
                check = true
            } else if !minimal && arg == "--minimal" {
                minimal = true
            } else {
                cli_fatal("kontur self pack [--check] [--minimal]")
            }
        }
        if self_foreign() || kc_self_dirty() || kc_native_word(kc_cli_target_list(int(CliInputs.Define)), -1) != 0 {
            cli_fatal("kontur self pack: use a standard host build")
        }
        root := kc_path_full(tc_native_text("."))
        source := package_child(root, "source")
        if kc_path_kind(package_child(source, "kontur.c.in")) != 1 {
            cli_fatal((kc_english() ? "kontur self pack: run at the repository root containing source/kontur.c.in" : "kontur self pack: запустите в корне репозитория с source/kontur.c.in"))
        }
        folder := minimal ? package_child(root, ".build/minimal") : root
        dest := package_child(folder, "kontur.c")
        tag := "KONTUR SOURCE"
        marker := tc_native_text("#if 0 /* {tag} BEGIN */\n")
        if !kc_export_available(dest, marker) {
            cli_fatal("kontur self pack: refusing to replace {tr_text(dest)}")
        }
        original := kc_path_kind(dest) == 1 ? self_input(dest) : 0
        contents := pack_source_tree(source, minimal)
        work := check ? developer_work() : kc_cli_workdir(folder)
        if work == 0 {
            cli_fatal("kontur self pack: cannot create staging directory")
        }
        defer kc_cli_remove_tree(work)
        path := package_child(work, "kontur.c")
        if !cli_save(path, &contents) {
            cli_write("kontur self pack: cannot write {tr_text(path)}\n", true)
            return 1
        }
        _ = self_toc(path)
        kc_cli_environment(tc_native_text("KONTUR_ROOT"), work)
        if !pack_seed(kc_sh_fs(6, 0, 0)) {
            return 1
        }
        if original != 0 && kc_bf_text_equal(original, self_input(path)) {
            cli_write("kontur self pack: {tr_text(dest)} OK\n")
            return 0
        }
        if check {
            cli_write((kc_english() ? "kontur self pack: {tr_text(dest)} is out of date\n" : "kontur self pack: {tr_text(dest)} устарел\n"), true)
            return 1
        }
        if !pack_reproduce(work, path) {
            return 1
        }
        if !kc_export_available(dest, marker) || (original == 0 ? kc_path_kind(dest) != 0 :
            kc_path_kind(dest) != 1 || !kc_bf_text_equal(original, self_input(dest))) || !kc_sh_replace(path, dest) {
            cli_write("kontur self pack: file changed or cannot be replaced: {tr_text(dest)}\n", true)
            return 1
        }
        cli_write("kontur self pack: {tr_text(dest)}\n")
        return 0
    }
}
