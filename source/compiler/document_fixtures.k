when build.os != "web" {
    struct DocFixture {
        name, code, description: string
        line: int
        availability, requirements: string
    }

    fun doc_expectation(line: &string) -> bool {
        if !sh_starts(line, "//") {
            return false
        }
        first := 2
        for first < line.len && line[first] == ' ' {
            first += 1
        }
        for tag in & {"ошибка:", "паника:", "Вывод:", "не для:", "нужен:", "нужна:", "error:", "panic:", "output:", "skip:", "requires env:", "requires header:", "requires program:"} {
            if kf_prefix(line, first, tag) {
                return true
            }
        }
        return false
    }

    fun doc_fixture(name, input: &string) -> DocFixture {
        lines := sh_lines(doc_newlines(input))
        fixture := DocFixture{name: name.clone()}
        end := lines.len
        for i in 0..lines.len {
            line := &lines[i]
            if end == lines.len && doc_expectation(line) {
                end = i
            }
            if (sh_starts(line, "// не для:") || sh_starts(line, "// skip:")) && kb_contains(line, "web") {
                fixture.availability = "native"
                fixture.requirements = (kc_english() ? "Requires native execution. The test excludes web targets." : "Нужен нативный запуск: тест помечен «не для: web».").clone()
            }
        }
        for end > 0 && doc_trim(&lines[end - 1]).len == 0 {
            end -= 1
        }
        first := 0
        for first < end && sh_starts(&lines[first], "//") {
            if first != 0 {
                fixture.description.push(" ")
            }
            fixture.description.push(doc_trim(lines[first][2..]))
            first += 1
        }
        for first < end && lines[first].len == 0 {
            first += 1
        }
        fixture.line = first + 1
        for i in first..end {
            if i != first {
                fixture.code.push("\n")
            }
            fixture.code.push(&lines[i])
        }
        if name == "e46_c_needs_unsafe.k" {
            fixture.availability = "native"
            fixture.requirements = (kc_english() ? "Requires the native string.h import to check the unsafe restriction." : "Нужен нативный импорт string.h, чтобы проверить именно ограничение unsafe.").clone()
        } else if name == "p12_tasks_wait_each_other.k" {
            fixture.availability = "native"
            fixture.requirements = (kc_english() ? "Requires the native scheduler to detect a task deadlock. The single-stack sandbox cannot resume these tasks." : "Нужен нативный планировщик для обнаружения взаимного ожидания задач; одностековая песочница не возобновляет эти задачи.").clone()
        }
        return fixture
    }

    // The directory is already sorted lexicographically. Keep that order
    // within each group of fixture numbers of equal width.
    fun doc_fixtures(root: int, prefix: u8) -> list[DocFixture] {
        folder := development_path(root, "tests")
        items := asset_directory(folder, "")
        defer kc_directory_close(items)
        names: list[string]
        lengths: list[int]
        longest := 0
        for i in 0..kc_directory_length(items) {
            if kc_directory_entry(items, i, true) != 0 {
                continue
            }
            name := tr_text(kc_directory_entry(items, i, false))
            if name.len < 5 || name[0] != prefix || !digit(name[1]) || !path_suffix(&name, ".k") {
                continue
            }
            end := toc_digits(&name, 1)
            if name[end] == '_' {
                if end > longest {
                    longest = end
                }
                names.push(name)
                lengths.push(end)
            }
        }
        fixtures: list[DocFixture]
        for n in 2..longest + 1 {
            for i in 0..names.len {
                if lengths[i] == n {
                    source := asset_text(package_child(folder, &names[i]))
                    fixtures.push(doc_fixture(&names[i], &source))
                }
            }
        }
        return fixtures
    }

    fun doc_catalog(builder: *DocBuilder, errors: bool) -> string {
        mode := errors ? "error" : "panic"
        out: string
        out.push("<div class=\"err-list\">\n")
        for fixture in doc_fixtures(builder.root, errors ? u8('e') : u8('p')) {
            example := doc_run(*builder, &fixture.code, &mode, "tests/{fixture.name}")
            msg := doc_summary(&example.shown, errors)
            out.push("<details><summary>{html_escape(&msg)} <span>— {html_escape(&fixture.name)}</span></summary><div class=\"inner\">\n")
            if fixture.description.len != 0 {
                out.push("<p>{doc_inline(&fixture.description)}</p>\n")
            }
            if fixture.availability == "native" {
                out.push(doc_box("note", (kc_english() ? "Native environment" : "Нативная среда"), &fixture.requirements))
                out.push("\n")
            }
            out.push(doc_block("k", &fixture.code))
            out.push("\n")
            out.push(doc_box(errors ? "err" : "panic", errors ? (kc_english() ? "Compile error" : "Ошибка компиляции") : (kc_english() ? "Panic" : "Паника"), &example.shown))
            out.push("\n</div></details>\n")
        }
        out.push("</div>")
        return out
    }
}
