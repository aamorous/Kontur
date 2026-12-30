when build.os != "web" {
    struct ContentsRow {
        heading: string
        line: int
    }

    struct ContentsEdit {
        line: SourceLine
        text: string
    }

    struct Contents {
        part, section: int
        rows: list[ContentsRow]
        edits: list[ContentsEdit]
    }

    fun toc_static(plan: *Contents, text: &string) {
        plan.rows.push({heading: text.clone()})
    }

    fun toc_entry(plan: *Contents, title: &string, at: int) {
        if plan.section == 0 {
            if plan.part > 1 {
                toc_static(*plan, " *")
            }
            group := plan.part == 1 ? "Language implementation" :
            plan.part == 10 ? "Editor and command-line tools" :
            plan.part == 16 ? "Embedded files and generated code" : ""
            if group.len != 0 {
                toc_static(*plan, " * {group}")
                toc_static(*plan, " *")
            }
            label := info_pad("{plan.part}", 3)
            plan.rows.push({heading: " * {label}{title} ", line: at})
        } else {
            label := info_pad("{plan.part}.{plan.section}", 5)
            plan.rows.push({heading: " *   {label}  {title} ", line: at})
        }
    }

    fun toc_edit(plan: *Contents, raw: &string, line: SourceLine, replacement: &string) {
        if source_text(raw, line) != replacement {
            plan.edits.push({line: line, text: replacement.clone()})
        }
    }

    fun toc_collect(plan: *Contents, raw: &string, first, number: int, rule: &string) {
        upper := "/* {rule}"
        lower := " * {rule}"
        closed := " * {rule[..rule.len - 3]} */"
        at, row := first, number
        for at < raw.len {
            line := source_line(raw, at)
            text := source_text(raw, line)
            at = line.next
            row += 1
            if sh_starts(text, "/* Generated project CLI.") || sh_starts(text, "/* Generated from KONTUR SOURCE") {
                break
            }
            if sh_starts(text, "//@file ") {
                plan.section += 1
                toc_entry(*plan, text[8..], row)
                // Ignore comments in embedded files, even if they resemble
                // numbered headings. The following section starts after @end.
                for at < raw.len {
                    item := source_line(raw, at)
                    at = item.next
                    row += 1
                    if source_text(raw, item) == "//@end" {
                        break
                    }
                }
                continue
            }
            if !sh_starts(text, "/* ") {
                continue
            }
            if toc_rule(text, "/* ") {
                middle := source_line(raw, at)
                end := source_line(raw, middle.next)
                title := toc_part(source_text(raw, middle))
                if title.len != 0 && toc_rule(source_text(raw, end), " * ") {
                    plan.part += 1
                    plan.section = 0
                    toc_entry(*plan, toc_short(&title), row)
                    toc_edit(*plan, raw, line, &upper)
                    toc_edit(*plan, raw, middle, " * Part {plan.part}) {title}")
                    toc_edit(*plan, raw, end, path_suffix(source_text(raw, end), " */") ? closed.clone() : lower.clone())
                    at = end.next
                    row += 2
                    continue
                }
            }
            name := toc_section(text)
            if name.len != 0 {
                plan.section += 1
                head := "/* -------- {plan.part}.{plan.section}) {name}"
                tail := path_suffix(text, "*/") ? " */" : ""
                extra := 111 - source_width(&head) - tail.len
                dash := source_repeat("-", extra < 3 ? 3 : extra)
                toc_edit(*plan, raw, line, "{head} {dash}{tail}")
                toc_entry(*plan, toc_short(&name), row)
            }
        }
    }

    fun toc_body(plan: &Contents, previous: int, newline: &string) -> string {
        shift := plan.rows.len - previous
        out: string
        for entry in &plan.rows {
            out.push(entry.heading)
            if entry.line != 0 {
                digits := "{entry.line + shift}"
                dots := 65 - source_width(entry.heading)
                out.push(source_repeat(".", dots < 3 ? 3 : dots))
                out.push(source_repeat(" ", digits.len < 5 ? 6 - digits.len : 1))
                out.push(&digits)
            }
            out.push(newline)
        }
        return out
    }

    // Rewrite only the span from the first changed line to the last.
    // Raw bytes between edits survive unchanged, including CRLF endings.
    fun toc_apply(plan: &Contents, raw: &string, path, input: int) -> bool {
        if plan.edits.len == 0 {
            return false
        }
        first := plan.edits[0].line.first
        at := first
        next: string
        for edit in &plan.edits {
            next.push(raw[at..edit.line.first])
            next.push(edit.text)
            at = edit.line.end
        }
        kc_self_rewrite(path, input, raw.len, first, at, tc_native_text(&next), false)
        return true
    }

    fun toc_plan(path, input: int, raw: &string) -> bool {
        plan: Contents
        at, row := 0, 0
        previous: SourceLine
        for at < raw.len {
            header := source_line(raw, at)
            at = header.next
            row += 1
            if !sh_starts(source_text(raw, header), " * Contents: ") {
                previous = header
                continue
            }
            rule := source_repeat("=", 109)
            inner := " * {rule}"
            if toc_rule(source_text(raw, previous), " * ") {
                toc_edit(*plan, raw, previous, &inner)
            }
            start := row
            for at < raw.len {
                bottom := source_line(raw, at)
                at = bottom.next
                row += 1
                if !toc_rule(source_text(raw, bottom), " * ") {
                    continue
                }
                headings: Contents
                toc_static(*headings, " *")
                toc_collect(*headings, raw, at, row, &rule)
                toc_static(*headings, " *")
                body := toc_body(&headings, row - start - 1, raw[header.end..header.next])
                region := SourceLine{first: header.next, end: bottom.end, next: bottom.next}
                toc_edit(*plan, raw, region, "{body}{inner}")
                for edit in &headings.edits {
                    plan.edits.push(edit.clone())
                }
                return toc_apply(&plan, raw, path, input)
            }
            cli_fatal((kc_english() ? "{tr_text(path)}: missing divider after contents" : "{tr_text(path)}: после оглавления нет черты"))
        }
        cli_fatal((kc_english() ? "{tr_text(path)}: missing \" * Contents: \" line" : "{tr_text(path)}: нет строки \" * Contents: \""))
        return false
    }

    fun self_toc(path: int) -> bool {
        source := self_input(path)
        unsafe {
            return toc_plan(path, source, string(ptr[u8](source)))
        }
    }
}
