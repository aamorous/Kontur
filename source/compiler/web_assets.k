when build.os != "web" {
    // Only the entry project can supply assets. Imports contribute C inputs
    // but never select files for the application's virtual filesystem.
    struct WebAssets {
        root: int
        prefix: string
        embed: bool
        files, folders: map[string, bool]
    }

    @safe extern fun kc_web_path(path: int) -> int

    fun web_asset_root(configured: bool) -> int {
        if !configured {
            for index in 0..cp_count(CpTable.Packages) {
                owner := cp_item(CpTable.Packages, index)
                if kc_sp_package(owner, 2) != 0 {
                    return kc_sp_package(owner, 6)
                }
            }
        }
        return cc_path(tc_native_text("."))
    }

    fun web_asset_relative(name: &string) -> bool {
        first := 0
        for i in 0..name.len + 1 {
            if i == name.len || name[i] == '/' {
                if first == i || name[first..i] == "." || name[first..i] == ".." {
                    return false
                }
                first = i + 1
            } else if name[i] == ':' || name[i] == '\\' || name[i] < 32 || name[i] == 127 {
                return false
            }
        }
        return true
    }

    fun web_asset_add(tx: *WebAssets, command: int, name: &string, depth: int) {
        if depth > 64 {
            cli_fatal((kc_english() ? "assets: directory nesting too deep: {name}" : "assets: слишком много вложенных папок: {name}"))
        }
        if !web_asset_relative(name) {
            cli_fatal((kc_english() ? "assets: expected a relative path within the project without .., got {name}" : "assets: нужен относительный путь внутри проекта без ..: {name}"))
        }
        path := kc_web_path(package_child(tx.root, name))
        if path == 0 {
            cli_fatal((kc_english() ? "assets: file or directory not found: {name}" : "assets: файл или папка не найдены: {name}"))
        }
        canonical := tr_text(path)
        if !sh_starts(&canonical, tx.prefix) {
            cli_fatal((kc_english() ? "assets: file outside the project directory: {name}" : "assets: файл выходит за папку проекта: {name}"))
        }
        if kc_path_kind(path) == 1 {
            if tx.files.has(name) {
                return
            }
            if tx.files.len >= 100000 {
                cli_fatal((kc_english() ? "assets: too many files: {name}" : "assets: слишком много файлов: {name}"))
            }
            tx.files[name.clone()] = true
            cli_word(command, tx.embed ? "--embed-file" : "--preload-file")
            // Emscripten consumes @@ as a literal @ on either side of @/.
            from := text_replace(&canonical, "@", "@@")
            to := text_replace(name, "@", "@@")
            cli_word(command, "{from}@/{to}")
            return
        }
        if kc_path_kind(path) != 2 {
            cli_fatal((kc_english() ? "assets: file or directory not found: {name}" : "assets: файл или папка не найдены: {name}"))
        }
        if tx.folders.has(&canonical) {
            return
        }
        tx.folders[canonical] = true
        items := kc_directory(path)
        if items == 0 {
            cli_fatal((kc_english() ? "assets: cannot read directory {name}" : "assets: папка не читается: {name}"))
        }
        defer kc_directory_close(items)
        for i in 0..kc_directory_length(items) {
            leaf := tr_text(kc_directory_entry(items, i, false))
            web_asset_add(*tx, command, "{name}/{leaf}", depth + 1)
        }
    }

    fun web_asset_external() -> bool {
        flags := cli_env("EMCC_CFLAGS")
        if text_find(&flags, "--preload-file", 0) >= 0 || text_find(&flags, "--embed-file", 0) >= 0 {
            return true
        }
        words := kc_cc_inputs(int(CliInputs.Flag), true)
        for i in 0..kc_native_word(words, -1) {
            arg := driver_arg(words, i)
            if arg == "--preload-file" || arg == "--embed-file" {
                return true
            }
        }
        return false
    }

    fun web_assets(command: int) {
        mode := tr_text(cli_asset_mode)
        items := kc_cli_target_list(int(CliInputs.Asset))
        count := kc_native_word(items, -1)
        if mode == "none" || (count == 0 && mode.len == 0 && web_asset_external()) {
            return
        }
        root := kc_web_path(web_asset_root(count != 0))
        if root == 0 {
            cli_fatal((kc_english() ? "assets: project directory not found" : "assets: не найдена папка проекта"))
        }
        tx := WebAssets{root: root, prefix: tr_text(root), embed: mode == "embed"}
        if !path_suffix(&tx.prefix, "/") {
            tx.prefix.push("/")
        }
        if count == 0 && kc_path_kind(package_child(root, "assets")) == 2 {
            web_asset_add(*tx, command, "assets", 0)
        }
        for i in 0..count {
            web_asset_add(*tx, command, driver_arg(items, i), 0)
        }
    }

    fun web_url(name: &string) -> string {
        digits := "0123456789ABCDEF"
        out: string
        for i in 0..name.len {
            ch := name[i]
            if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || digit(ch) ||
            ch == '-' || ch == '_' || ch == '.' || ch == '~' {
                out.push(name[i..i + 1])
            } else {
                upper := int(ch) / 16
                lower := int(ch) % 16
                out.push("%")
                out.push(digits[upper..upper + 1])
                out.push(digits[lower..lower + 1])
            }
        }
        return out
    }

    fun web_custom_page(page: int, marker: &string) -> bool {
        if kc_path_kind(page) != 1 {
            return false
        }
        old := cli_text(page)
        return old.error != 0 || old.nul || text_find(tr_text(old.data), marker, 0) < 0
    }

    fun web_page_path(output: int) -> string {
        name := tr_text(output)
        if !path_suffix(&name, ".js") {
            return ""
        }
        marker := "<meta name=\"generator\" content=\"Kontur\">"
        page := package_child(kc_path_parent(output), "index.html")
        if web_custom_page(page, &marker) {
            if web_asset_external() {
                return ""
            }
            page = tc_native_text("{name[..name.len - 3]}.html")
            if web_custom_page(page, &marker) {
                cli_fatal((kc_english() ? "web: {tr_text(page)} is already used by a custom page. Choose a different -o" : "web: {tr_text(page)} занят своей страницей, выберите другой -o"))
            }
        }
        return tr_text(page)
    }

    // Publish a shell only after linking. Never truncate a user's page if
    // writing the generated page fails.
    fun web_publish_page(page, executable: &string) -> bool {
        if page.len == 0 {
            return true
        }
        src := web_url(tr_text(kc_cli_base(tc_native_text(executable))))
        text: string
        text.push("<!doctype html>\n")
        text.push("<html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"generator\" content=\"Kontur\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n")
        text.push("<title>Kontur</title><style>html,body{{margin:0;background:#161a20;color:#eee;height:100%}}canvas{{display:block;width:100%;height:100%}}#status{{position:fixed;top:0;left:0;margin:8px}}</style>\n")
        text.push("<canvas id=\"canvas\" width=\"640\" height=\"480\" tabindex=\"0\"></canvas><pre id=\"status\">Loading…</pre>\n")
        text.push("<script>var Module={{canvas:document.getElementById('canvas'),print:function(t){{console.log(t)}},printErr:function(t){{console.error(t)}},onRuntimeInitialized:function(){{document.getElementById('status').hidden=true;this.canvas.focus()}},onAbort:function(e){{var s=document.getElementById('status');s.hidden=false;s.textContent='Could not start the application. '+e}}}};</script>\n")
        text.push("<script async src=\"{src}\" onerror=\"document.getElementById('status').textContent='Could not load the application'\"></script></html>\n")
        dest := tc_native_text(page)
        work := kc_cli_workdir(kc_path_parent(dest))
        if work == 0 {
            return false
        }
        defer kc_cli_remove_tree(work)
        staged := package_child(work, "shell.html")
        return cli_save(staged, &text) && kc_sh_replace(staged, dest)
    }
}
