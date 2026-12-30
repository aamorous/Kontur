when build.os != "web" {
    // @c("include", "table.inc.kxz") makes <table.inc> available to the
    // native compiler. A cache hit needs just the header and destination hash.
    struct PackedInclude {
        path, name, digest, size, offset: int
        missing: bool
    }

    extern fun kc_xz_expand(bytes: ptr[u8], length, size: int) -> int

    fun packed_name(path: int) -> string {
        base := tr_text(kc_cli_base(path))
        if !path_suffix(&base, ".inc.kxz") || base[0] == '.' {
            cli_fatal((kc_english() ? "invalid packed file name {tr_text(path)}" : "недопустимое имя упакованного файла {tr_text(path)}"))
        }
        for i in 0..base.len {
            c := base[i]
            if c >= 128 || (!letter(c) && !digit(c) && c != '.' && c != '-') {
                cli_fatal((kc_english() ? "invalid packed file name {tr_text(path)}" : "недопустимое имя упакованного файла {tr_text(path)}"))
            }
        }
        return base[..base.len - 4].clone()
    }

    fun packed_identifier(name: &string) -> string {
        if !kc_sp_host_windows() {
            return name.clone()
        }
        lower: string
        for i in 0..name.len {
            c := name[i]
            lower.push(c >= 'A' && c <= 'Z' ? u8(int(c) + 32) : c)
        }
        for i in 0..lower.len {
            if lower[i] == '.' {
                device := &lower[..i]
                if device == "con" || device == "nul" || device == "prn" || device == "aux" ||
                (i == 4 && (device[..3] == "com" || device[..3] == "lpt") && digit(device[3])) {
                    cli_fatal((kc_english() ? "invalid packed file name {name}" : "недопустимое имя упакованного файла {name}"))
                }
                break
            }
        }
        return lower
    }

    fun packed_header(path: int) -> string {
        reader := kc_stream_open(path, false)
        if reader == 0 {
            cli_fatal((kc_english() ? "missing packed file {tr_text(path)}" : "нет упакованного файла {tr_text(path)}"))
        }
        buffer: u8[96]
        bytes: CachePart
        unsafe {
            bytes.data = int(addr(buffer[0]))
            bytes.size = kc_stream_read(reader, addr(buffer[0]), buffer.len)
        }
        if !kc_stream_close(reader) || bytes.size <= 0 {
            cli_fatal((kc_english() ? "cannot read packed file {tr_text(path)}" : "не прочитать упакованный файл {tr_text(path)}"))
        }
        return cache_prefix(bytes, buffer.len)
    }

    fun packed_entry(path, name: int) -> PackedInclude {
        header := packed_header(path)
        space := header.len - 65
        if space < 1 || space > 8 || header[space] != ' ' {
            cli_fatal((kc_english() ? "invalid packed file header {tr_text(path)}" : "неверный заголовок упакованного файла {tr_text(path)}"))
        }
        size := 0
        for i in 0..space {
            if !digit(header[i]) {
                cli_fatal((kc_english() ? "invalid packed file header {tr_text(path)}" : "неверный заголовок упакованного файла {tr_text(path)}"))
            }
            size = size * 10 + int(header[i]) - 48
        }
        if size > 64 * 1024 * 1024 {
            cli_fatal((kc_english() ? "packed file too large: {tr_text(path)}" : "слишком большой упакованный файл {tr_text(path)}"))
        }
        for i in space + 1..header.len {
            c := header[i]
            if !digit(c) && (c < 'a' || c > 'f') {
                cli_fatal((kc_english() ? "invalid packed file header {tr_text(path)}" : "неверный заголовок упакованного файла {tr_text(path)}"))
            }
        }
        return PackedInclude{path: path, name: name, digest: tc_native_text(header[space + 1..]), size: size, offset: header.len + 1}
    }

    fun packed_digit(c: u8) -> int {
        if c >= 'A' && c <= 'Z' {
            return int(c) - 65
        }
        if c >= 'a' && c <= 'z' {
            return int(c) - 97 + 26
        }
        if digit(c) {
            return int(c) - 48 + 52
        }
        return c == '+' ? 62 : c == '/' ? 63 : -1
    }

    fun packed_decode(text: &string, source: PackedInclude) -> string {
        compressed: string
        compressed.reserve(text.len / 4 * 3)
        bits, remaining, padding: int
        for i in source.offset..text.len {
            c := text[i]
            if c == '\n' || c == '\r' {
                continue
            }
            if c == '=' && padding < 2 {
                padding += 1
                continue
            }
            value := packed_digit(c)
            if value < 0 || padding != 0 {
                cli_fatal((kc_english() ? "invalid base64 in packed file {tr_text(source.path)}" : "неверный base64 упакованного файла {tr_text(source.path)}"))
            }
            bits = (bits << 6) | value
            remaining += 6
            if remaining >= 8 {
                remaining -= 8
                compressed.push(u8(bits >> remaining))
                bits &= (1 << remaining) - 1
            }
        }
        if compressed.len == 0 || remaining != 2 * padding || bits != 0 {
            cli_fatal((kc_english() ? "invalid base64 in packed file {tr_text(source.path)}" : "неверный base64 упакованного файла {tr_text(source.path)}"))
        }
        return compressed
    }

    fun packed_read(source: PackedInclude) -> string {
        input := cache_open_text(source.path, 96 * 1024 * 1024)
        if input == 0 {
            cli_fatal((kc_english() ? "cannot read packed file {tr_text(source.path)}" : "не прочитать упакованный файл {tr_text(source.path)}"))
        }
        defer kc_drop_input(input)
        unsafe {
            return packed_decode(string(ptr[u8](sh_read(input, 6, 0))), source)
        }
    }

    fun packed_write(path: int, source: PackedInclude) -> bool {
        compressed := packed_read(source)
        plain: int
        unsafe {
            plain = kc_xz_expand(ptr[u8](compressed), compressed.len, source.size)
        }
        if plain == 0 {
            cli_fatal((kc_english() ? "corrupt XZ data in packed file {tr_text(source.path)}" : "повреждён XZ упакованного файла {tr_text(source.path)}"))
        }
        defer kc_cli_drop_binary(plain)
        hash := kc_ir_digest()
        kc_cache_raw(hash, plain, source.size)
        if !kc_bf_text_equal(kc_ir_finish(hash), source.digest) {
            cli_fatal((kc_english() ? "packed file SHA-256 does not match {tr_text(source.digest)}" : "SHA-256 упакованного файла не совпадает с {tr_text(source.digest)}"))
        }
        return kc_cv_text_size(plain) == source.size && kc_sh_fs(9, path, plain) != 0
    }

    fun packed_matches(file, expected: int) -> bool {
        actual := kc_cache_file(file)
        return actual != 0 && kc_bf_text_equal(actual, expected)
    }

    fun packed_folder(paths: int) -> int {
        count := kc_native_word(paths, -1)
        if count == 0 {
            return 0
        }
        sources: list[PackedInclude]
        seen: map[string, bool]
        key := kc_ir_digest()
        for i in 0..count {
            path := kc_native_word(paths, i)
            name := packed_name(path)
            id := packed_identifier(&name)
            if seen.has(&id) {
                cli_fatal((kc_english() ? "duplicate packed file name {name}" : "повторное имя упакованного файла {name}"))
            }
            seen[id] = true
            source := packed_entry(path, tc_native_text(&name))
            kc_ir_hash_text(key, source.name)
            kc_ir_hash_text(key, source.digest)
            sources.push(source)
        }
        folder := kc_path_join(package_child(kc_sh_fs(7, 0, 0), "include-source-v1"), kc_ir_finish(key))
        work := 0
        if kc_sh_fs(14, 0, 0) != 0 {
            complete := true
            for i in 0..sources.len {
                file := kc_path_join(folder, sources[i].name)
                sources[i].missing = !packed_matches(file, sources[i].digest)
                if sources[i].missing {
                    complete = false
                }
            }
            if complete {
                return folder
            }
            work = kc_cli_workdir(folder)
        }
        // Temporary files live through both PGO builds. Retain the original
        // names because the native include directives refer to them verbatim.
        private_dir := work == 0
        if private_dir {
            work = kc_cli_workdir(kc_cli_tmp())
            if work == 0 {
                cli_fatal((kc_english() ? "cannot create a temporary source directory" : "не создать временную папку для исходников"))
            }
        }
        kc_cli_temporary(work, true)
        for source in &sources {
            if !private_dir && !source.missing {
                continue
            }
            pending := kc_path_join(work, source.name)
            kc_cli_temporary(pending, false)
            written := packed_write(pending, source)
            if private_dir {
                if !written {
                    cli_fatal((kc_english() ? "cannot write source {tr_text(source.name)}" : "не записать исходник {tr_text(source.name)}"))
                }
            } else {
                path := kc_path_join(folder, source.name)
                if (!written || !kc_sh_replace(pending, path)) && !packed_matches(path, source.digest) {
                    cli_fatal((kc_english() ? "cannot write source: {tr_text(path)}" : "не записать исходник: {tr_text(path)}"))
                }
            }
        }
        return private_dir ? work : folder
    }
}

