when build.os != "web" {
    struct DocRows {
        html: string
        next: int
    }

    fun doc_item(line: &string) -> int {
        if sh_starts(line, "- ") {
            return 2
        }
        end := toc_digits(line, 0)
        return end > 0 && kf_prefix(line, end, ". ") ? end + 2 : 0
    }

    fun doc_list(lines: &list[string], first, end: int) -> DocRows {
        tag := sh_starts(lines[first], "- ") ? "ul" : "ol"
        rows := DocRows{html: "<{tag}>", next: first}
        for rows.next < end {
            start := doc_item(lines[rows.next])
            if start == 0 {
                break
            }
            item := lines[rows.next][start..].clone()
            rows.next += 1
            sub: list[string]
            for rows.next < end {
                line := &lines[rows.next]
                if !sh_starts(line, "  ") {
                    break
                }
                rest := doc_item(line[2..])
                if rest != 0 {
                    sub.push(line[rest + 2..].clone())
                } else if doc_trim(line).len == 0 && !(sub.len != 0 && sh_starts(line, "    ")) {
                    break
                } else if sub.len != 0 {
                    last := sub.len - 1
                    sub[last].push(" ")
                    sub[last].push(doc_trim(line))
                } else {
                    item.push(" ")
                    item.push(doc_trim(line))
                }
                rows.next += 1
            }
            rows.html.push("\n<li>{doc_inline(&item)}")
            if sub.len != 0 {
                rows.html.push("<ul>")
                for child in &sub {
                    rows.html.push("<li>{doc_inline(child)}</li>")
                }
                rows.html.push("</ul>")
            }
            rows.html.push("</li>")
        }
        rows.html.push("\n</{tag}>")
        return rows
    }

    fun doc_divider(text: &string) -> bool {
        start := sh_starts(text, ":") ? 1 : 0
        i := start
        for i < text.len && text[i] == '-' {
            i += 1
        }
        return i > start && (i == text.len || text[i..] == ":")
    }

    fun doc_table(lines: &list[string], first, end: int) -> DocRows {
        rows := DocRows{html: "<table>", next: first}
        for rows.next < end && sh_starts(lines[rows.next], "|") {
            line := doc_trim(lines[rows.next])
            cells: list[string]
            divider := rows.next == first + 1
            from := 1
            for i in 1..line.len {
                if line[i] != '|' || line[i - 1] == '\\' {
                    continue
                }
                cell := text_replace(doc_trim(line[from..i]), "\\|", "|")
                if !doc_divider(&cell) {
                    divider = false
                }
                cells.push(cell)
                from = i + 1
            }
            if !divider {
                tag := rows.next == first ? "th" : "td"
                rows.html.push("\n<tr>")
                for cell in &cells {
                    rows.html.push("<{tag}>{doc_inline(cell)}</{tag}>")
                }
                rows.html.push("</tr>")
            }
            rows.next += 1
        }
        rows.html.push("\n</table>")
        return rows
    }
}
