when build.os != "web" {
    struct DocHeading {
        title, id: string
        level: int
    }

    struct DocFence {
        language, mode, id, availability, requirements, code, source: string
        line, end: int
    }

    fun doc_heading(raw: &string) -> DocHeading {
        text := &raw[..raw.len - (path_suffix(raw, "\r") ? 1 : 0)]
        level := 0
        for level < text.len && text[level] == '#' && level < 5 {
            level += 1
        }
        if level < 1 || level > 4 || level + 1 >= text.len || text[level] != ' ' {
            return {}
        }
        start := level + 1
        if text[text.len - 1] == '}' {
            open := text.len - 4
            for open > start {
                if kf_prefix(text, open, " {{#") {
                    id := &text[open + 3..text.len - 1]
                    if doc_id(id) {
                        return DocHeading{title: text[start..open].clone(), id: id.clone(), level: level}
                    }
                    break
                }
                open -= 1
            }
        }
        return DocHeading{title: text[start..].clone(), id: doc_slug(text[start..]), level: level}
    }

    fun doc_next_word(info: &string, at: int) -> int {
        i := at
        for i < info.len && !sh_space(info[i]) {
            i += 1
        }
        return i
    }

    fun doc_attributes(fence: *DocFence, info: &string) {
        first := doc_next_word(info, 0)
        fence.language = first == 0 ? "text" : info[..first].clone()
        if fence.language != "k" && fence.language != "kontur" {
            return
        }
        mode := true
        for first < info.len {
            if sh_space(info[first]) {
                first += 1
                continue
            }
            if kf_prefix(info, first, "requires=") {
                fence.requirements = doc_trim(info[first + 9..]).clone()
                break
            }
            end := doc_next_word(info, first)
            attr := &info[first..end]
            if mode && (attr == "run" || attr == "error" || attr == "panic" || attr == "check") {
                fence.mode = attr.clone()
            } else if attr == "native" || attr == "web" {
                if fence.availability.len != 0 && fence.availability != attr {
                    cli_fatal((kc_english() ? "{fence.source}:{fence.line}: incompatible web/native modes" : "{fence.source}:{fence.line}: несовместимые web/native"))
                }
                fence.availability = attr.clone()
            } else if sh_starts(attr, "id=") && attr.len > 3 {
                if fence.id.len != 0 {
                    cli_fatal((kc_english() ? "{fence.source}:{fence.line}: duplicate example id" : "{fence.source}:{fence.line}: повторный id примера"))
                }
                if !doc_id(attr[3..]) {
                    cli_fatal((kc_english() ? "{fence.source}:{fence.line}: example ids may contain letters, digits, _ and -" : "{fence.source}:{fence.line}: id примера — буквы, цифры, _ и -"))
                }
                fence.id = attr[3..].clone()
            } else {
                cli_fatal((kc_english() ? "{fence.source}:{fence.line}: unknown example label {attr}" : "{fence.source}:{fence.line}: неизвестная метка примера {attr}"))
            }
            mode = false
            first = end
        }
    }

    // A single reader serves the documentation and the offline catalog.
    // Keep source bytes intact even when the example only runs natively.
    fun doc_fence(lines: &list[string], at: int, source: &string) -> DocFence {
        line := doc_trim(lines[at])
        if !sh_starts(line, "```") {
            return {}
        }
        fence := DocFence{line: at + 1, source: source.clone()}
        doc_attributes(*fence, doc_trim(line[3..]))
        for i in at + 1..lines.len {
            if sh_starts(doc_trim(lines[i]), "```") {
                fence.end = i
                return fence
            }
            if i > at + 1 {
                fence.code.push("\n")
            }
            fence.code.push(lines[i])
        }
        cli_fatal((kc_english() ? "{fence.source}:{fence.line}: unterminated code block" : "{fence.source}:{fence.line}: не закрыт блок кода"))
        return {}
    }

    @safe extern fun kc_jv_key(value, index: int) -> int

    fun doc_methods(root: int) -> int {
        text := asset_text(development_path(root, "docs/methods/examples.json"))
        examples := jv_parse(&text)
        if !kc_jv_object(examples) {
            cli_fatal((kc_english() ? "docs/methods/examples.json: expected an object of examples" : "docs/methods/examples.json: нужен объект примеров"))
        }
        for i in 0..kc_jv_key(examples, -1) {
            if kc_jv_kind(kc_jv_at(examples, i)) != 's' {
                name := tr_text(kc_jv_key(examples, i))
                cli_fatal((kc_english() ? "docs/methods/examples.json: {name} must be a program string" : "docs/methods/examples.json: {name} — не строка программы"))
            }
        }
        return examples
    }
}
