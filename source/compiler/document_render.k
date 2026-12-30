when build.os != "web" {
    fun doc_flush(out, paragraph: *string) {
        if paragraph.len != 0 {
            out.push("<p>{doc_inline(&paragraph)}</p>\n")
            paragraph.clear()
        }
    }

    fun doc_render(builder: *DocBuilder, lines: &list[string], first, end, depth: int) -> string {
        out, paragraph: string
        section: string = (kc_english() ? "top" : "начало")
        i := first
        for i < end {
            line := &lines[i]
            trimmed := doc_trim(line)
            if trimmed.len == 0 {
                doc_flush(*out, *paragraph)
                i += 1
                continue
            }
            block: string
            if sh_starts(trimmed, "```") {
                fence := doc_fence(lines, i, &builder.source)
                if fence.language == "kontur" {
                    fence.language = "k"
                }
                block = doc_example(*builder, &fence, "{fence.source}:{fence.line} ({section})")
                i = fence.end
            } else if sh_starts(line, ":::") {
                group := doc_group(*builder, lines, i, end, depth)
                block = group.html.take()
                i = group.next - 1
            } else if sh_starts(line, "> ") {
                block = "<p class=\"lead\">{doc_inline(line[2..])}</p>"
            } else if sh_starts(line, "@group ") {
                block = doc_group_marker(doc_trim(line[7..]))
            } else if trimmed == "@methods" {
                block = doc_diagram(*builder)
            } else if trimmed == "@errors" || trimmed == "@panics" {
                block = doc_catalog(*builder, trimmed == "@errors")
            } else if doc_item(line) != 0 {
                items := doc_list(lines, i, end)
                block = items.html.take()
                i = items.next - 1
            } else if sh_starts(line, "|") {
                table := doc_table(lines, i, end)
                block = table.html.take()
                i = table.next - 1
            } else {
                heading := doc_heading(line)
                if heading.level == 0 {
                    if paragraph.len > 0 {
                        paragraph.push(" ")
                    }
                    paragraph.push(trimmed)
                    i += 1
                    continue
                }
                if heading.level == 1 {
                    block = "<h1>{doc_inline(&heading.title)}</h1>"
                } else {
                    section = heading.title.take()
                    block = "<h{heading.level} id=\"{heading.id}\">{doc_inline(&section)}</h{heading.level}>"
                }
            }
            doc_flush(*out, *paragraph)
            out.push(&block)
            out.push("\n")
            i += 1
        }
        doc_flush(*out, *paragraph)
        return doc_newlines(&out).clone()
    }
}
