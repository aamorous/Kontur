when build.os != "web" {
    struct DocNavigation {
        nav, controls, styles, sections: string
    }

    fun doc_chapter(page: *DocNavigation, id, title: &string, level: int, top: bool) {
        checked := top ? " checked" : ""
        if !top {
            page.sections.push("\n</section>\n")
        }
        page.sections.push("<section class=\"doc-section\" id=\"section-{id}\">\n")
        page.controls.push("<input class=\"section-switch\" type=\"radio\" name=\"section\" id=\"chapter-{id}\" aria-labelledby=\"native-{id}\"{checked}>\n")
        page.nav.push("<a class=\"nav-link l{level}\" href=\"#{id}\">{title}</a>")
        page.nav.push("<label class=\"native-link l{level}\" id=\"native-{id}\" for=\"chapter-{id}\">{title}</label>\n")
        page.styles.push("#chapter-{id}:checked ~ main #section-{id} {{display:block}}\n")
        if !top {
            page.styles.push("#chapter-{id}:checked ~ .side label[for=\"chapter-{id}\"] {{background:var(--accent-soft);color:var(--accent);font-weight:600}}\n")
        }
    }

    // The book and the mobile guide share the same link for the preface.
    fun doc_intro() -> DocHeading {
        return DocHeading{title: (kc_english() ? "Introduction" : "Введение"), id: "top", level: 2}
    }

    // Section controls are part of the HTML and work without scripts.
    fun doc_layout(template, body: &string) -> string {
        page: DocNavigation
        intro := doc_intro()
        doc_chapter(*page, &intro.id, &intro.title, intro.level, true)
        group := "<div class=\"group-mark\" data-title=\""
        heading := "<h2 id=\""
        first, i := 0, 0
        for i < body.len {
            at := text_find(body, "<", i)
            if at < 0 {
                break
            }
            i = at + 1
            if kf_prefix(body, at, &group) {
                start := at + group.len
                end := text_find(body, "\"", start)
                if end >= 0 {
                    page.nav.push("<div class=\"group\">{body[start..end]}</div>\n")
                }
                continue
            }
            if !kf_prefix(body, at, &heading) && !kf_prefix(body, at, "<h3 id=\"") {
                continue
            }
            start := at + heading.len
            level := int(body[at + 2]) - '0'
            end := text_find(body, "\"", start)
            title := text_find(body, ">", start)
            close := text_find(body, "</h{level}>", start)
            if end < 0 || title <= end || close <= title {
                cli_fatal("invalid documentation heading")
            }
            page.sections.push(body[first..at])
            first = at
            doc_chapter(*page, body[start..end], body[title + 1..close], level, false)
        }
        page.sections.push(body[first..])
        page.sections.push("\n</section>")
        html := text_replace(template, "<!-- НАВИГАЦИЯ -->", &page.nav)
        html = text_replace(&html, "<!-- ПЕРЕКЛЮЧАТЕЛИ -->", &page.controls)
        html = text_replace(&html, "/* SECTION_STYLES */", &page.styles)
        return text_replace(&html, "<!-- СОДЕРЖАНИЕ -->", &page.sections)
    }

    struct DocPage {
        group, source: string
    }

    // This is also the human-readable table of contents on GitHub. Only
    // guide/<section>/<chapter>.md entries are inputs. No recursive includes.
    fun doc_book(root: int) -> list[DocPage] {
        index := asset_text(development_path(root, "docs/doc.md"))
        if !sh_starts(&index, "<!-- kontur:book -->") {
            return {{source: "docs/doc.md"}}
        }
        pages: list[DocPage]
        seen: map[string, bool]
        group: string
        for row, raw in &sh_lines(&index) {
            line := doc_trim(raw)
            if line.len == 0 || row == 0 || sh_starts(line, "# ") || sh_starts(line, "> ") {
                continue
            }
            if sh_starts(line, "## ") {
                group = doc_trim(line[3..]).clone()
                continue
            }
            at := text_find(line, "](", 0)
            if !sh_starts(line, "- [") || at < 4 || !path_suffix(line, ")") {
                cli_fatal((kc_english() ? "docs/doc.md:{row + 1}: expected a chapter link" : "docs/doc.md:{row + 1}: нужна ссылка на главу"))
            }
            path := &line[at + 2..line.len - 1]
            if !sh_starts(path, "guide/") || !path_suffix(path, ".md") || !web_asset_relative(path) || seen.has(path) {
                cli_fatal((kc_english() ? "docs/doc.md:{row + 1}: invalid or duplicate chapter {path}" : "docs/doc.md:{row + 1}: недопустимая или повторная глава {path}"))
            }
            slash := text_find(path, "/", 6)
            if slash < 7 || slash + 4 >= path.len || text_find(path, "/", slash + 1) >= 0 {
                cli_fatal((kc_english() ? "docs/doc.md:{row + 1}: expected guide/section/chapter.md" : "docs/doc.md:{row + 1}: ожидается guide/раздел/глава.md"))
            }
            seen[path.clone()] = true
            pages.push({group: group.clone(), source: "docs/{path}"})
        }
        if pages.len == 0 {
            cli_fatal((kc_english() ? "docs/doc.md: no chapters" : "docs/doc.md: нет глав"))
        }
        return pages
    }

    fun doc_group_marker(group: &string) -> string {
        title := text_replace(html_escape(group), "\"", "&quot;")
        return "<div class=\"group-mark\" data-title=\"{title}\"></div>"
    }

    fun doc_body(builder: *DocBuilder) -> string {
        out, group: string
        for page in &doc_book(builder.root) {
            if page.group != group {
                group = page.group.clone()
                out.push(doc_group_marker(&group))
                out.push("\n")
            }
            builder.source = page.source.clone()
            lines := sh_lines(asset_text(development_path(builder.root, page.source)))
            html := doc_render(*builder, &lines, 0, lines.len, 0)
            if page.source != "docs/doc.md" {
                // Anchors are local to the single generated HTML page. Other
                // relative links in the Markdown are two directories deeper.
                html = text_replace(&html, "href=\"../../index.html#", "href=\"#")
                html = text_replace(&html, "href=\"../../", "href=\"")
            }
            out.push(&html)
        }
        return out
    }

    fun self_docs(root: int) -> bool {
        dir := development_path(root, "docs")
        template := asset_text(package_child(dir, "template.html"))
        builder := DocBuilder{root: root, work: developer_work()}
        defer kc_cli_remove_tree(builder.work)
        body := doc_body(*builder)
        cli_write((kc_english() ? "docs/index.html: checked {builder.count} examples\n" : "docs/index.html: примеров собрано {builder.count}\n"))
        if builder.failed.len > 0 {
            cli_write((kc_english() ? "\nExample checks failed:\n" : "\nне так, как написано:\n"), true)
            for failure in &builder.failed {
                cli_write("— {failure}\n", true)
            }
            return false
        }
        page := doc_layout(&template, &body)
        if !cli_save(package_child(dir, "index.html"), &page) {
            cli_fatal((kc_english() ? "cannot write docs/index.html" : "не записать docs/index.html"))
        }
        return true
    }
}
