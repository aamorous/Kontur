when build.os != "web" {
    fun doc_cards(lines: &list[string], first, end: int) -> string {
        out: string
        out.push("<div class=\"cards\">")
        for i in first..end {
            item := &lines[i]
            if !sh_starts(item, "- **") {
                continue
            }
            stop := text_find(item, "**", 5)
            if stop < 0 {
                continue
            }
            next := stop + 2
            if next < item.len && item[next] == ' ' {
                next += 1
            }
            out.push("<div class=\"card\"><b>{doc_inline(item[4..stop])}</b><span>{doc_inline(item[next..])}</span></div>")
        }
        out.push("</div>")
        return out
    }

    fun doc_rule_count(body: &string) -> string {
        rules, i := 0, 0
        for i < body.len {
            at := text_find(body, "<div class=\"rule\">", i)
            if at < 0 {
                break
            }
            rules += 1
            i = at + 1
        }
        if rules == 0 {
            return ""
        }
        tens, units := rules % 100, rules % 10
        label := units == 0 || units >= 5 || (tens >= 11 && tens <= 14) ? (kc_english() ? "rules" : "правил") : units == 1 ? (kc_english() ? "rule" : "правило") : (kc_english() ? "rules" : "правила")
        return "{rules} {label}"
    }

    fun doc_block_end(lines: &list[string], first, limit: int, source: &string) -> int {
        depth := 0
        fence := false
        for i in first + 1..limit {
            line := doc_trim(lines[i])
            if sh_starts(line, "```") {
                fence = !fence
            } else if !fence && line == ":::" {
                if depth == 0 {
                    return i
                }
                depth -= 1
            } else if !fence && sh_starts(line, ":::") {
                depth += 1
            }
        }
        cli_fatal((kc_english() ? "{source}:{first + 1}: unclosed ::: block" : "{source}:{first + 1}: не закрыт блок :::"))
        return limit
    }

    fun doc_group(builder: *DocBuilder, lines: &list[string], first, limit, depth: int) -> DocRows {
        if depth >= 128 {
            cli_fatal((kc_english() ? "{builder.source}:{first + 1}: blocks nested too deeply" : "{builder.source}:{first + 1}: слишком глубокая вложенность блоков"))
        }
        end := doc_block_end(lines, first, limit, &builder.source)
        kind := doc_trim(lines[first][3..])
        if kind == "cards" {
            return DocRows{html: doc_cards(lines, first + 1, end), next: end + 1}
        }
        sp := text_find(kind, " ", 0)
        word := &kind[..sp < 0 ? kind.len : sp]
        title := &kind[sp < 0 ? kind.len : sp + 1..]
        saved := builder.rule
        if word == "rule" {
            builder.rule = true
        }
        body := doc_render(*builder, lines, first + 1, end, depth + 1)
        builder.rule = saved
        result := DocRows{next: end + 1}
        if word == "rule" {
            result.html = "<div class=\"rule\"><div class=\"rule-h\">{doc_inline(title)}</div>{body}</div>"
        } else if word == "examples" {
            result.html.push("<div class=\"ex-scroll\"><div class=\"ex-head\"><b>{doc_inline(title)}</b>")
            result.html.push("<span>{doc_rule_count(&body)}</span></div><div class=\"ex-body\">{body}</div></div>")
        } else {
            key := text_replace(html_escape(kind), "\"", "&quot;")
            result.html = "<div class=\"box {key}\">{body}</div>"
        }
        return result
    }
}
