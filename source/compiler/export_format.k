// Only the generated program is reformatted. Header text, preprocessor
// directives, continuations, quoted tokens and comments stay intact.
fun export_break(line: &string, start, i: int) -> bool {
    if i <= start || line[i] != ' ' {
        return false
    }
    ch := line[i - 1]
    return ch == ',' || ch == ';' || (i > start + 1 && (ch == '&' || ch == '|') && line[i - 2] == ch)
}

fun export_line(out: *string, line: &string, indent: int) {
    text_indent(*out, indent)
    start, cut := indent, -1
    columns := indent * 4
    quote: u8
    i := indent
    for i < line.len {
        ch := line[i]
        if (ch & 192) != 128 {
            columns += 1
        }
        if quote != 0 {
            if ch == 92 && i + 1 < line.len {
                i += 1
                columns += 1
            } else if ch == quote {
                quote = 0
            }
        } else if ch == 34 || ch == 39 {
            quote = ch
        } else if ch == '/' && i + 1 < line.len && (line[i + 1] == '/' || line[i + 1] == '*') {
            break
        } else if export_break(line, start, i) {
            cut = i
        }
        if columns > 104 && cut >= 0 {
            out.push(line[start..cut])
            out.push("\n")
            text_indent(*out, indent + 1)
            start = cut + 1
            columns = (indent + 1) * 4 + i - cut
            cut = -1
        }
        i += 1
    }
    out.push(line[start..])
}

fun export_format(source: &string) -> string {
    out: string
    first := 0
    continued := false
    for first < source.len {
        end := first
        for end < source.len && source[end] != '\n' {
            end += 1
        }
        line := &source[first..end]
        indent := 0
        for indent < line.len && line[indent] == '\t' {
            indent += 1
        }
        next := line.len > 0 && line[line.len - 1] == 92
        if continued || next || (indent < line.len && line[indent] == '#') {
            out.push(line)
        } else if indent < line.len {
            export_line(*out, line, indent)
        }
        out.push("\n")
        continued = next
        first = end + 1
    }
    return out
}

