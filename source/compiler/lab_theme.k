when build.os != "web" {
    fun lab_skip_space(text: &string, start: int) -> int {
        i := start
        for i < text.len && sh_space(text[i]) {
            i += 1
        }
        return i
    }

    fun lab_css(css, selector: &string) -> &string {
        i := 0
        for i < css.len {
            at := text_find(css, selector, i)
            if at < 0 {
                break
            }
            i = at + 1
            body := lab_skip_space(css, at + selector.len)
            if body < css.len && css[body] == '{' {
                end := text_find(css, "}}", body)
                if end > body {
                    return css[at..end + 1]
                }
            }
        }
        cli_fatal((kc_english() ? "kontur self lab: CSS selector {selector} not found in docs/template.html" : "kontur self lab: в docs/template.html не нашлось CSS-правила {selector}"))
        return css[..0]
    }

    fun lab_theme(template: &string) -> string {
        tag := text_find(template, "<style", 0)
        first := tag < 0 ? -1 : text_find(template, ">", tag)
        end := first < 0 ? -1 : text_find(template, "</style>", first)
        if first < 0 || end <= first {
            cli_fatal((kc_english() ? "kontur self lab: theme not found in docs/template.html" : "kontur self lab: в docs/template.html не нашлось темы"))
        }
        css := &template[first + 1..end]
        out: string
        out.push("/* made by kontur self lab from lang/docs/template.html: not to be edited */\n")
        for selector in & {":root", ".kw", ".ty", ".st", ".nu", ".co", ".va", ".pa", ".pr", ".bi", ".de", ".br", ".as", ".op", ".es", ".at", ".fn"} {
            out.push(lab_css(css, selector))
            out.push("\n")
        }
        return out
    }

    // Lab reuses the book's tokenizer. Its limits must stay independent
    // of when the browser creates the editor or what elements it queries.
    fun lab_highlight(template: &string) -> string {
        first := "/* kontur:highlight */"
        last := "/* kontur:end-highlight */"
        start := text_find(template, &first, 0)
        finish := text_find(template, &last, 0)
        if start < 0 || finish < start + first.len ||
        text_find(template, &first, start + first.len) >= 0 ||
        text_find(template, &last, finish + last.len) >= 0 {
            cli_fatal((kc_english() ? "kontur self lab: docs/template.html must contain one kontur:highlight and one kontur:end-highlight marker" : "kontur self lab: в docs/template.html ожидается по одному маркеру kontur:highlight и kontur:end-highlight"))
        }
        code := &template[start + first.len..finish]
        if text_find(code, "function hl(", 0) < 0 {
            cli_fatal((kc_english() ? "kontur self lab: missing hl() in highlighting section" : "kontur self lab: внутри секции подсветки не нашлось hl()"))
        }
        out: string
        out.push("// made by kontur self lab from lang/docs/template.html: not to be edited\n(function () {{\n")
        out.push(code)
        out.push("\nwindow.konturHl = hl;\n}})();\n")
        return out
    }

    fun lab_save(out: int, name, data: &string) {
        if !cli_save(package_child(out, name), data) {
            cli_fatal((kc_english() ? "kontur self lab: cannot write {name}" : "kontur self lab: не записать {name}"))
        }
    }

    fun self_assets(root, out: int) {
        catalog := lab_doc_catalog(root)
        cases := lab_cases()
        sources := lab_sources(root, *catalog, &cases)
        lab_legacy(root, *catalog)
        examples := lab_index(&catalog)
        template := asset_text(development_path(root, "docs/template.html"))
        theme := lab_theme(&template)
        highlight := lab_highlight(&template)
        kc_sh_fs(8, out, 0)
        lab_save(out, "sources.js", &sources)
        lab_save(out, "examples.js", &examples)
        studio := package_child(lab_directory(root), "scripts/studio.k")
        if kc_path_kind(studio) == 1 {
            docs := kc_path_full(development_path(root, "docs/index.html"))
            host_run((kc_english() ? "Kontur Lab help" : "Kontur Lab: справка"), {tr_text(kc_sh_fs(6, 0, 0)), "run", tr_text(studio), "--",
                tr_text(kc_path_full(out)), tr_text(docs)})
        }
        lab_save(out, "theme.css", &theme)
        lab_save(out, "hl.js", &highlight)
        cli_write((kc_english() ? "assets: {catalog.examples.len} examples, {catalog.topics.len} sections, {cases.len} tests\n" : "assets: примеров {catalog.examples.len}, разделов {catalog.topics.len}, тестов {cases.len}\n"))
    }
}
