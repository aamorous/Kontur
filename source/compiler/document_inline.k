when build.os != "web" {
    fun doc_hide_code(input: &string, codes: *list[string], double: bool) -> string {
        open := double ? "`` " : "`"
        close := double ? " ``" : "`"
        out: string
        at := 0
        for at < input.len {
            if kf_prefix(input, at, &open) {
                first := at + open.len
                end := text_find(input, &close, first + (double ? 1 : 0))
                if end > first && !kb_contains(input[first..end], "\x01") {
                    code := &input[first..end]
                    wrap := source_width(code) > 24 ? " class=\"wrap\"" : ""
                    out.push("\x01{codes.len}\x01")
                    codes.push("<code{wrap}>{html_escape(code)}</code>")
                    at = end + close.len
                    continue
                }
            }
            out.push(input[at])
            at += 1
        }
        return out
    }

    fun doc_bold(input: &string) -> string {
        out: string
        at := 0
        for at < input.len {
            if kf_prefix(input, at, "**") {
                end := text_find(input, "**", at + 3)
                if end >= 0 {
                    out.push("<b>{input[at + 2..end]}</b>")
                    at = end + 2
                    continue
                }
            }
            out.push(input[at])
            at += 1
        }
        return out
    }

    fun doc_links(input: &string) -> string {
        out: string
        at := 0
        for at < input.len {
            if input[at] == '[' {
                close := text_find(input, "]", at + 1)
                if close > at + 1 && close + 1 < input.len && input[close + 1] == '(' {
                    end := text_find(input, ")", close + 2)
                    if end > close + 2 {
                        href := text_replace(input[close + 2..end], "\"", "&quot;")
                        out.push("<a href=\"{href}\">{input[at + 1..close]}</a>")
                        at = end + 1
                        continue
                    }
                }
            }
            out.push(input[at])
            at += 1
        }
        return out
    }

    fun doc_inline(input: &string) -> string {
        codes: list[string]
        clean := text_replace(input, "\x01", "�")
        wide := doc_hide_code(&clean, *codes, true)
        plain := doc_hide_code(&wide, *codes, false)
        text := doc_links(doc_bold(html_escape(&plain)))
        if codes.len == 0 {
            return text
        }
        out: string
        at := 0
        for at < text.len {
            if text[at] == 1 {
                end, index := at + 1, 0
                for end < text.len && digit(text[end]) && index < codes.len {
                    index = index * 10 + int(text[end]) - '0'
                    end += 1
                }
                if end > at + 1 && end < text.len && text[end] == 1 && index < codes.len {
                    out.push(&codes[index])
                    at = end + 1
                    continue
                }
            }
            out.push(text[at])
            at += 1
        }
        return out
    }
}
