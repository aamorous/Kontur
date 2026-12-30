when build.os != "web" {
    @safe extern fun kc_self_translate(text: int, lower: bool) -> int

    @safe extern fun kc_self_write_range(path, original, size, first, last, code: int)

    fun kc_self_rewrite(path, original, size, first, last, code: int, crlf: bool) {
        output := code
        if crlf {
            output = tc_native_text(text_replace(tr_text(code), "\n", "\r\n"))
        }
        kc_self_write_range(path, original, size, first, last, output)
    }

    @safe extern fun kc_self_dirty() -> bool

    struct SelfSection {
        first, last: int
        crlf: bool
        valid: bool
    }

    fun self_input(path: int) -> int {
        source := cli_text(path)
        if source.error != 0 || source.nul {
            cli_fatal((kc_english() ? "kontur self: cannot read {tr_text(path)}" : "kontur self: не прочитать {tr_text(path)}"))
        }
        return source.data
    }

    // Keep offsets in the original bytes. Normalize only the editable
    // section so a checkout with CRLF retains every other byte unchanged.
    fun self_section(raw: &string, seed: bool) -> SelfSection {
        tag := seed ? "KONTUR SEED" : "KONTUR SOURCE"
        begin := seed ? "\n/* {tag} BEGIN */" : "#if 0 /* {tag} BEGIN */"
        stop := seed ? "\n/* {tag} END */" : "\n#endif /* {tag} END */"
        start := seed ? text_find(raw, &begin, 0) : 0
        missing: SelfSection
        if start < 0 || !kf_prefix(raw, start, &begin) {
            return missing
        }
        first := start + begin.len
        crlf := kf_prefix(raw, first, "\r\n")
        newline := crlf ? "\r\n" : "\n"
        if !kf_prefix(raw, first, &newline) {
            return missing
        }
        first += newline.len
        end := text_find(raw, &stop, 0)
        if end < 0 || end + 1 < first || (!seed && end + 1 == first) || !kf_prefix(raw, end + stop.len, &newline) {
            return missing
        }
        again := seed ? begin.clone() : "\n{begin}"
        if text_find(raw, &again, first - 1) >= 0 || text_find(raw, &stop, end + 1) >= 0 {
            return missing
        }
        return SelfSection{first: first, last: end + 1, crlf: crlf, valid: true}
    }

    fun self_language(raw: &string, path: int) -> int {
        part := self_section(raw, false)
        if !part.valid {
            cli_fatal((kc_english() ? "kontur self: damaged source markers in {tr_text(path)}" : "kontur self: повреждены границы исходника в {tr_text(path)}"))
        }
        // The first newline keeps compiler diagnostics aligned with kontur.c.
        return kc_self_normalize(tc_native_text(raw[part.first - 1..part.last]))
    }

    fun self_generate(input, path: int) -> int {
        unsafe {
            text := self_language(string(ptr[u8](input)), path)
            return kc_self_translate(text, tc_text(14, 0) != "wasm32")
        }
    }

    fun self_format(path, input: int, raw: &string, check: bool) -> int {
        part := self_section(raw, false)
        if !part.valid {
            cli_fatal((kc_english() ? "kontur self fmt: damaged source markers in {tr_text(path)}" : "kontur self fmt: повреждены границы исходника в {tr_text(path)}"))
        }
        source := tr_text(kc_self_normalize(tc_native_text(raw[part.first..part.last])))
        formatted := kf_format(&source)
        tag := "KONTUR SOURCE"
        if !path_suffix(&formatted, "\n") || text_find(&formatted, "#if 0 /* {tag} BEGIN */", 0) >= 0 ||
        text_find(&formatted, "\n#endif /* {tag} END */", 0) >= 0 || !kf_same_tokens(&source, &formatted) {
            cli_fatal((kc_english() ? "kontur self fmt: could not preserve source tokens" : "kontur self fmt: не удалось сохранить токены исходника"))
        }
        if source == formatted {
            return 0
        }
        if check {
            cli_write((kc_english() ? "{tr_text(path)}: run kontur self fmt to format the source\n" : "{tr_text(path)}: исходник требует форматирования через kontur self fmt\n"), true)
            return 1
        }
        kc_self_rewrite(path, input, raw.len, part.first, part.last, tc_native_text(&formatted), part.crlf)
        cli_write((kc_english() ? "kontur self fmt: formatted source\n" : "kontur self fmt: исходник отформатирован\n"))
        return 0
    }

    fun self_check_seed(path, input, code: int, raw, generated: &string, part: SelfSection, write: bool) -> int {
        tag := "KONTUR SEED"
        if !path_suffix(generated, "\n") || text_find(generated, "\n/* {tag} BEGIN */", 0) >= 0 ||
        text_find(generated, "\n/* {tag} END */", 0) >= 0 {
            cli_fatal((kc_english() ? "kontur self seed: failed to generate the bootstrap section" : "kontur self seed: ошибка генерации загрузочной секции"))
        }
        previous := &raw[part.first..part.last]
        if (part.crlf && kc_bf_text_equal(kc_self_normalize(tc_native_text(previous)), code)) || (!part.crlf && previous == generated) {
            cli_write((kc_english() ? "kontur self seed: bootstrap section matches\n" : "kontur self seed: секция совпадает\n"))
            return 0
        }
        if !write {
            cli_write((kc_english() ? "kontur self seed: stale bootstrap section. Run kontur self seed --write\n" : "kontur self seed: секция устарела, обновите через kontur self seed --write\n"), true)
            return 1
        }
        kc_self_rewrite(path, input, raw.len, part.first, part.last, code, part.crlf)
        cli_write((kc_english() ? "kontur self seed: updated bootstrap section\n" : "kontur self seed: загрузочная секция обновлена\n"))
        return 0
    }

    fun self_seed(path, input: int, raw: &string, write: bool) -> int {
        if self_foreign() || kc_self_dirty() || kc_native_word(kc_cli_target_list(int(CliInputs.Define)), -1) != 0 {
            cli_fatal((kc_english() ? "kontur self seed: use a standard build without target flags" : "kontur self seed: используйте обычную сборку без флагов целевой платформы"))
        }
        part := self_section(raw, true)
        if !part.valid {
            cli_fatal((kc_english() ? "kontur self seed: damaged bootstrap markers" : "kontur self seed: повреждены границы загрузочной секции"))
        }
        code := self_generate(input, path)
        if code == 0 {
            cli_fatal((kc_english() ? "kontur self seed: failed to generate the bootstrap section" : "kontur self seed: ошибка генерации загрузочной секции"))
        }
        unsafe {
            return self_check_seed(path, input, code, raw, string(ptr[u8](code)), part, write)
        }
    }

    export fun kc_self_edit(root: int, seed, flag: bool) -> int {
        path := package_child(root, "kontur.c")
        input := self_input(path)
        unsafe {
            if seed {
                return self_seed(path, input, string(ptr[u8](input)), flag)
            }
            return self_format(path, input, string(ptr[u8](input)), flag)
        }
    }

    export fun kc_self_source(path: int, generate: bool) -> int {
        input := self_input(path)
        if generate {
            return self_generate(input, path)
        }
        unsafe {
            return self_language(string(ptr[u8](input)), path)
        }
    }
}

