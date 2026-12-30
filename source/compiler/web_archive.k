when build.os != "web" {
    @safe extern fun kc_self_web_loader() -> int

    // Metadata lives in the refresh artifact only. Even the single-file
    // gzip export omits the decoder, and XZ exports need no WCC checkout.
    const web_decoder_marker = "// kontur:xz-wasm "

    // A self-contained host can export its own browser compiler even when
    // the language sources and the XCC toolchain are unavailable.
    fun web_embed(root, work: int) {
        loader := asset_text(development_path(root, "docs/kontur-web.js"))
        if !sh_starts(&loader, web_decoder_marker) || !kb_contains(&loader, "var KONTUR_WEB_DATA = ") || !kb_contains(&loader, "window.KonturWeb = ") {
            cli_fatal((kc_english() ? "kontur self build --with-web: rebuild the bundle with kontur self web --refresh" : "kontur self build --with-web: пересоберите пакет через kontur self web --refresh"))
        }
        out: string = "static const char kontur_web_loader[] =\n"
        at := 0
        for at < loader.len {
            range := source_line(&loader, at)
            self_quote_line(*out, source_text(&loader, range))
            at = range.next
        }
        out.push("\t\"\";\n")
        if !cli_save(package_child(work, "kontur_web.h"), &out) {
            cli_fatal((kc_english() ? "kontur self build --with-web: cannot write header" : "kontur self build --with-web: не записать заголовок"))
        }
    }

    struct WebArchive {
        index, data: string
    }

    fun web_add(archive: *WebArchive, name: &string, path: int) {
        contents := asset_bytes(path)
        if archive.index.len != 0 {
            archive.index.push(", ")
        }
        archive.index.push("[{jv_quote(name)}, {contents.len}]")
        archive.data.push(&contents)
    }

    fun web_pack(work, module: int) -> WebArchive {
        archive: WebArchive
        web_add(*archive, "kontur.wasm", module)
        web_add(*archive, "cc.wasm", web_cc_module(work))
        for folder in & {"include", "lib"} {
            root := package_child(work, folder)
            for path in asset_paths(root) {
                web_add(*archive, "/usr/{folder}/{path}", package_child(root, &path))
            }
        }
        return archive
    }

    fun web_compress(data: &string) -> string {
        directory := developer_work()
        defer kc_cli_remove_tree(directory)
        source := package_child(directory, "kontur-web.bin")
        if !cli_save(source, data) {
            cli_fatal((kc_english() ? "cannot write {tr_text(source)}" : "не записать {tr_text(source)}"))
        }
        if host_probe({"gzip", "--version"}) {
            host_run("gzip", {"gzip", "-9", "-n", tr_text(source)})
        } else {
            host_run("kontur pack", {tr_text(kc_sh_fs(6, 0, 0)), "pack", tr_text(source), "-o", "{tr_text(source)}.gz"})
        }
        return asset_bytes(package_child(directory, "kontur-web.bin.gz"))
    }

    fun web_loader(here: int, index, gzip: &string) -> string {
        worker := asset_text(package_child(here, "worker.js"))
        loader := asset_text(package_child(here, "loader.js"))
        out: string
        out.push("// made by kontur self web --refresh: not to be edited.\n")
        out.push("// Inside: Kontur's compiler built to wasm, and xcc's wcc (C to wasm) with its headers and libc —\n")
        out.push("// xcc, MIT license, (c) tyfkda: https://github.com/tyfkda/xcc\n")
        out.push("var KONTUR_WEB_INDEX = [{index}];\n")
        out.push("var KONTUR_WEB_DATA = \"")
        asset_base64(gzip, *out)
        out.push("\";\nvar KONTUR_WEB_WORKER = ")
        out.push(jv_quote(&worker))
        out.push(";\n")
        out.push(&loader)
        return out
    }

    fun web_rebuild(root: int) -> string {
        dir := developer_work()
        defer kc_cli_remove_tree(dir)
        work := package_child(dir, "xcc")
        here := kc_path_full(development_path(root, "web"))
        module := web_compiler(work, here, package_child(root, "kontur.c"), kc_sh_fs(6, 0, 0))
        archive := web_pack(work, module)
        gzip := web_compress(&archive.data)
        decoder := web_compile_decoder(dir, work)
        loader := "{web_decoder_marker}{decoder}\n"
        loader.push(web_loader(here, &archive.index, &gzip))
        return loader
    }

    // Decode only the generated, bounded Base64 literal. No JS execution or
    // external utilities are needed to publish a prebuilt compiler.
    fun web_digit(c: u8) -> int {
        if c >= 'A' && c <= 'Z' {
            return int(c) - 'A'
        }
        if c >= 'a' && c <= 'z' {
            return int(c) - 'a' + 26
        }
        if c >= '0' && c <= '9' {
            return int(c) - '0' + 52
        }
        return c == '+' ? 62 : c == '/' ? 63 : -1
    }

    fun web_decode(encoded: &string, wasm: bool = false) -> string {
        invalid := (kc_english() ? "kontur self web: corrupt archive. Run kontur self web --refresh" : "kontur self web: повреждён архив, пересоберите через kontur self web --refresh")
        if encoded.len < 4 || encoded.len > 32 * 1024 * 1024 || encoded.len % 4 != 0 {
            cli_fatal(&invalid)
        }
        result: string
        result.reserve(encoded.len / 4 * 3)
        i := 0
        for i < encoded.len {
            last := i + 4 == encoded.len
            pad2 := last && encoded[i + 2] == '='
            pad1 := last && encoded[i + 3] == '='
            a := web_digit(encoded[i])
            b := web_digit(encoded[i + 1])
            c := pad2 ? 0 : web_digit(encoded[i + 2])
            d := pad1 ? 0 : web_digit(encoded[i + 3])
            if a < 0 || b < 0 || c < 0 || d < 0 || (pad2 && (!pad1 || (b & 15) != 0)) || (pad1 && (c & 3) != 0) {
                cli_fatal(&invalid)
            }
            result.push(u8((a << 2) | (b >> 4)))
            if !pad2 {
                result.push(u8(((b & 15) << 4) | (c >> 2)))
            }
            if !pad1 {
                result.push(u8(((c & 3) << 6) | d))
            }
            i += 4
        }
        if wasm {
            if result.len < 8 || result[0] != 0 || result[1..4] != "asm" || result[4] != 1 || result[5] != 0 || result[6] != 0 || result[7] != 0 {
                cli_fatal(&invalid)
            }
        } else if result.len < 18 || result[0] != 31 || result[1] != 139 || result[2] != 8 {
            cli_fatal(&invalid)
        }
        return result
    }

    // This is an explicit size/speed tradeoff. The default export and the
    // Android editors keep the browser's fast, native gzip decoder.
    fun web_xz(gzip: &string) -> string {
        if kc_self_language_only() {
            cli_fatal((kc_english() ? "--xz conversion requires the full compiler with the pack command" : "для перекодировки --xz нужен полный компилятор с командой pack"))
        }
        dir := developer_work()
        defer kc_cli_remove_tree(dir)
        stage := tr_text(dir)
        command := tr_text(kc_sh_fs(6, 0, 0))
        input := "{stage}/compiler"
        if !cli_save(tc_native_text("{input}.gz"), gzip) {
            cli_fatal((kc_english() ? "cannot save compressed Kontur Web source" : "не сохранить сжатый код Kontur Web"))
        }
        host_run("kontur unpack", {command.clone(), "unpack", "{input}.gz", "-o", input.clone()})
        host_run("kontur pack", {command.clone(), "pack", input.clone(), "-o", "{input}.xz"})
        return asset_bytes(tc_native_text("{input}.xz"))
    }

    fun web_compile_decoder(dir, work: int) -> string {
        stage := tr_text(dir)
        command := tr_text(kc_sh_fs(6, 0, 0))
        source := "{stage}/xz.c"
        host_run((kc_english() ? "Kontur XZ decoder" : "контурный декодер XZ"), {command, "self", "file", "vendor/xz/decoder.c"}, &source)
        binary := "{stage}/xz.wasm"
        host_run("wcc xz.c", {"{tr_text(work)}/wcc", "--stack-size=65536", "--entry-point=", "-e", "malloc", "-e",
            "kontur_xz_decode_exact", "-nostdlib", source, "{tr_text(work)}/lib/wlibc.a", "-o", binary.clone()})
        if host_probe({"wasm-opt", "--version"}) {
            compact := "{stage}/xz-small.wasm"
            host_run("wasm-opt", {"wasm-opt", "--enable-bulk-memory", "--enable-sign-ext", "-Oz", "--strip-debug", binary.clone(), "-o", compact.clone()})
            binary = compact
        }
        if host_probe({"wasm-validate", "--version"}) {
            host_run("validate xz.wasm", {"wasm-validate", binary.clone()})
        }
        decoder: string
        asset_base64(asset_bytes(tc_native_text(&binary)), *decoder)
        return decoder
    }

    // The binary is immutable. Publishing it before the loader means an
    // interrupted export cannot pair a previous loader with a new index.
    fun web_publish(folder: int, loader: &string, single: bool, decoder: &string = "") -> int {
        begin := "var KONTUR_WEB_DATA = \""
        start := text_find(loader, &begin, 0)
        finish := text_find(loader, "\";\nvar KONTUR_WEB_WORKER = ", start + begin.len)
        if start < 0 || finish <= start + begin.len {
            cli_fatal((kc_english() ? "kontur self web: update docs/kontur-web.js with kontur self web --refresh" : "kontur self web: нужен актуальный docs/kontur-web.js, выполните kontur self web --refresh"))
        }
        packed := web_decode(loader[start + begin.len..finish])
        script: string
        xz := decoder.len != 0
        if xz {
            if decoder.len > 256 * 1024 {
                cli_fatal((kc_english() ? "kontur self web: XZ decoder too large" : "kontur self web: слишком большой декодер XZ"))
            }
            _ = web_decode(decoder, true)
            packed = web_xz(&packed)
        }
        name := "kontur-web-{hot_hash_unit(&packed)}.bin"
        if !single || xz {
            script.push(loader[..start])
            if xz {
                script.push("var KONTUR_WEB_XZ = \"{decoder}\";\nvar KONTUR_WEB_BYTES = {packed.len};\n")
            }
            if single {
                script.push("var KONTUR_WEB_DATA = \"")
                asset_base64(&packed, *script)
            } else {
                script.push("var KONTUR_WEB_FILE = \"{name}")
            }
            script.push(loader[finish..])
        }
        kc_sh_fs(8, folder, 0)
        temp := kc_cli_workdir(kc_path_full(folder))
        if temp == 0 {
            cli_fatal((kc_english() ? "kontur self web: cannot access {tr_text(folder)}" : "kontur self web: нет доступа к {tr_text(folder)}"))
        }
        defer kc_cli_remove_tree(temp)
        stage := package_child(temp, "kontur-web.js")
        dest := package_child(folder, "kontur-web.js")
        if !((single && !xz) ? cli_save(stage, loader) : cli_save(stage, &script)) {
            cli_fatal((kc_english() ? "cannot write {tr_text(stage)}" : "не записать {tr_text(stage)}"))
        }
        if !single {
            asset := package_child(temp, &name)
            if !cli_save(asset, &packed) || !cc_replace(asset, package_child(folder, &name)) {
                cli_fatal((kc_english() ? "cannot write {name}" : "не записать {name}"))
            }
        }
        if !cc_replace(stage, dest) {
            return 1
        }
        bytes := single && !xz ? loader.len : script.len
        cli_write((kc_english() ? "{tr_text(dest)} — {bytes} bytes, engine excluded\n" : "{tr_text(dest)} — {bytes} байт, без движка\n"))
        if !single {
            cli_write((kc_english() ? "{tr_text(package_child(folder, &name))} — {packed.len} bytes on first use\n" : "{tr_text(package_child(folder, &name))} — {packed.len} байт при первом обращении\n"))
        }
        return 0
    }

    fun self_web(root, args: int) -> int {
        usage := (kc_english() ? "kontur self web [-o dir] [--single] [--xz] | kontur self web --refresh" : "kontur self web [-o папка] [--single] [--xz] | kontur self web --refresh")
        count := kc_native_word(args, -1)
        folder := 0
        single := false
        refresh, xz: bool
        i := 3
        for i < count {
            arg := driver_arg(args, i)
            if arg == "--refresh" && count == 4 {
                refresh = true
            } else if arg == "--xz" && !xz {
                xz = true
            } else if arg == "--single" && !single {
                single = true
            } else if arg == "-o" && folder == 0 && i + 1 < count && !sh_starts(driver_arg(args, i + 1), "-") && driver_arg(args, i + 1).len != 0 {
                i += 1
                folder = kc_native_word(args, i)
            } else {
                cli_fatal(&usage)
            }
            i += 1
        }
        bundle := kc_self_web_loader()
        if root == 0 && (refresh || bundle == 0) {
            cli_fatal((kc_english() ? "kontur self web: offline export without --refresh requires lang/ sources or a --with-web build" : "kontur self web: нужны исходники lang/ или сборка --with-web для автономного экспорта без --refresh"))
        }
        docs := root == 0 ? 0 : development_path(root, "docs")
        if refresh {
            loader := web_rebuild(root)
            return web_publish(docs, &loader, true)
        }
        if folder == 0 {
            folder = tc_native_text("kontur-web")
        }
        if kc_path_kind(folder) == 1 || (docs != 0 && path_same(kc_path_full(folder), kc_path_full(docs))) {
            cli_fatal((kc_english() ? "kontur self web: use a separate directory for the compiler" : "kontur self web: укажите отдельную папку для компилятора"))
        }
        loader := bundle != 0 ? tr_text(bundle) : asset_text(package_child(docs, "kontur-web.js"))
        if sh_starts(&loader, web_decoder_marker) {
            end := text_find(&loader, "\n", 0)
            if end <= web_decoder_marker.len {
                cli_fatal((kc_english() ? "kontur self web: XZ decoder missing" : "kontur self web: нет декодера XZ"))
            }
            if xz {
                return web_publish(folder, loader[end + 1..], single, loader[web_decoder_marker.len..end])
            }
            return web_publish(folder, loader[end + 1..], single)
        }
        if xz {
            cli_fatal((kc_english() ? "kontur self web: update the XZ decoder with kontur self web --refresh" : "kontur self web: обновите декодер XZ через kontur self web --refresh"))
        }
        return web_publish(folder, &loader, single)
    }
}
