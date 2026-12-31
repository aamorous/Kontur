// Safe HTML renderer for a documented CommonMark-style subset, not a full
// CommonMark/GFM implementation. Supports ATX/setext headings, paragraphs,
// hard/soft breaks, fenced/indented code, emphasis/strong, inline code,
// inline links/images with optional titles, nested lists, block quotes and
// thematic breaks. Raw HTML is always escaped. Reference links, entities,
// autolinks, tables and the full CommonMark delimiter algorithm are omitted.
package markdown

import "std:strings"

struct Limits {
    output: int
    depth: int
    work: int
}

struct Marker {
    valid: bool
    ordered: bool
    number: int
    indent: int
    content: int
}

struct Item {
    lines: list[string]
}

struct Fence {
    valid: bool
    byte: u8
    width: int
    indent: int
    info: string
}

struct Link {
    valid: bool
    label_end: int
    end: int
    destination: string
    title: string
}

fun put(out: *string, text: &string, bounds: &Limits) -> void or string {
    if text.len > bounds.output - out.len {
        return fail "markdown: max_output exceeded"
    }
    out.push(text)
    return ok
}

fun byte(out: *string, value: u8, bounds: &Limits) -> void or string {
    if out.len >= bounds.output {
        return fail "markdown: max_output exceeded"
    }
    out.push(value)
    return ok
}

fun tick(bounds: *Limits) -> void or string {
    if bounds.work <= 0 {
        return fail "markdown: parsing work limit exceeded"
    }
    bounds.work -= 1
    return ok
}

fun escaped_byte(out: *string, value: u8, bounds: &Limits) -> void or string {
    switch value {
    case '&':
        put(*out, "&amp;", bounds)?
    case '<':
        put(*out, "&lt;", bounds)?
    case '>':
        put(*out, "&gt;", bounds)?
    case '"':
        put(*out, "&quot;", bounds)?
    case '\'':
        put(*out, "&#39;", bounds)?
    case '\0':
        put(*out, "�", bounds)?
    default:
        byte(*out, value, bounds)?
    }
    return ok
}

fun escaped(out: *string, text: &string, bounds: &Limits) -> void or string {
    for i in 0..text.len {
        escaped_byte(*out, text[i], bounds)?
    }
    return ok
}

fun punctuation(value: u8) -> bool {
    return (value >= 33 && value <= 47) || (value >= 58 && value <= 64) || (value >= 91 && value <= 96) || (value >= 123 && value <= 126)
}

fun run(text: &string, at, end: int, value: u8) -> int {
    cursor := at
    for cursor < end && text[cursor] == value {
        cursor += 1
    }
    return cursor - at
}

// Delimiter searches can revisit a long run for many unmatched openers.
// Charge every byte scanned, rather than one tick for the whole run. A run
// itself is at most the input length, including the final rejected scan.
fun scanned_run(text: &string, at, end: int, value: u8, bounds: *Limits) -> int or string {
    count := run(text, at, end, value)
    if count > bounds.work {
        return fail "markdown: parsing work limit exceeded"
    }
    bounds.work -= count
    return ok count
}

fun code_end(text: &string, at, end, width: int, bounds: *Limits) -> int or string {
    cursor := at
    for cursor < end {
        tick(*bounds)?
        if text[cursor] == '`' {
            count := scanned_run(text, cursor, end, u8('`'), *bounds)?
            if count == width {
                return ok cursor
            }
            cursor += count
        } else {
            cursor += 1
        }
    }
    return ok -1
}

fun emphasis_end(text: &string, begin, end, width: int, mark: u8, bounds: *Limits) -> int or string {
    cursor := begin
    for cursor < end {
        tick(*bounds)?
        if text[cursor] == '\\' && cursor + 1 < end {
            cursor += 2
            continue
        }
        if text[cursor] == '`' {
            count := scanned_run(text, cursor, end, u8('`'), *bounds)?
            close := code_end(text, cursor + count, end, count, *bounds)?
            if close >= 0 {
                cursor = close + count
                continue
            }
            cursor += count
            continue
        }
        if text[cursor] == mark {
            count := scanned_run(text, cursor, end, mark, *bounds)?
            if count >= width && cursor > begin && !strings.is_space(text[cursor - 1]) {
                // A final run of three may close an inner single/double span
                // before closing this outer span (e.g. **bold *italic***).
                offset := count == 3 && width < 3 ? 3 - width : 0
                if mark != '_' || cursor + count == end || !word(text[cursor + count]) {
                    return ok cursor + offset
                }
            }
            cursor += count
        } else {
            cursor += 1
        }
    }
    return ok -1
}

fun word(value: u8) -> bool {
    return (value >= 'a' && value <= 'z') || (value >= 'A' && value <= 'Z') || (value >= '0' && value <= '9') || value >= 128
}

fun unescape(text: &string) -> string {
    out: string
    at := 0
    for at < text.len {
        if text[at] == '\\' && at + 1 < text.len && punctuation(text[at + 1]) {
            at += 1
        }
        out.push(text[at])
        at += 1
    }
    return out
}

// Schemes are checked after Markdown unescaping, before HTML attribute
// escaping. Controls and whitespace are rejected; relative URLs are allowed.
fun safe_url(text: &string, image: bool) -> bool {
    for value in &text {
        if value <= 32 || value == 127 {
            return false
        }
    }
    for i in 0..text.len {
        value := text[i]
        if value == '/' || value == '?' || value == '#' {
            return true
        }
        if value == ':' {
            scheme := strings.to_lower(text[0..i])
            return scheme == "http" || scheme == "https" || (!image && scheme == "mailto")
        }
    }
    return true
}

fun link(text: &string, open, end: int, bounds: *Limits) -> Link or string {
    cursor := open + 1
    nesting := 1
    for cursor < end {
        tick(*bounds)?
        if text[cursor] == '\\' && cursor + 1 < end {
            cursor += 2
            continue
        }
        if text[cursor] == '`' {
            width := scanned_run(text, cursor, end, u8('`'), *bounds)?
            close := code_end(text, cursor + width, end, width, *bounds)?
            if close >= 0 {
                cursor = close + width
                continue
            }
            cursor += width
            continue
        }
        if text[cursor] == '[' {
            nesting += 1
        }
        if text[cursor] == ']' {
            nesting -= 1
            if nesting == 0 {
                break
            }
        }
        if nesting > bounds.depth {
            return fail "markdown: max_depth exceeded"
        }
        cursor += 1
    }
    if cursor + 1 >= end || text[cursor] != ']' || text[cursor + 1] != '(' {
        return ok Link{}
    }
    label_end := cursor
    cursor += 2
    for cursor < end && strings.is_space(text[cursor]) {
        cursor += 1
    }
    start := cursor
    destination: string
    if cursor < end && text[cursor] == '<' {
        cursor += 1
        start = cursor
        for cursor < end && text[cursor] != '>' {
            tick(*bounds)?
            if text[cursor] == '\n' || text[cursor] == '<' {
                return ok Link{}
            }
            if text[cursor] == '\\' && cursor + 1 < end {
                cursor += 1
            }
            cursor += 1
        }
        if cursor >= end {
            return ok Link{}
        }
        destination = unescape(text[start..cursor])
        cursor += 1
    } else {
        nesting = 0
        for cursor < end {
            tick(*bounds)?
            value := text[cursor]
            if value == '\\' && cursor + 1 < end {
                cursor += 2
                continue
            }
            if value == '(' {
                nesting += 1
            }
            if value == ')' {
                if nesting == 0 {
                    break
                }
                nesting -= 1
            }
            if strings.is_space(value) {
                break
            }
            if nesting > bounds.depth {
                return fail "markdown: max_depth exceeded"
            }
            cursor += 1
        }
        if nesting != 0 {
            return ok Link{}
        }
        destination = unescape(text[start..cursor])
    }
    before := cursor
    for cursor < end && strings.is_space(text[cursor]) {
        cursor += 1
    }
    title: string
    if cursor > before && cursor < end && (text[cursor] == '"' || text[cursor] == '\'' || text[cursor] == '(') {
        close := text[cursor] == '(' ? u8(')') : text[cursor]
        cursor += 1
        start = cursor
        for cursor < end && text[cursor] != close {
            tick(*bounds)?
            if text[cursor] == '\\' && cursor + 1 < end {
                cursor += 1
            }
            cursor += 1
        }
        if cursor >= end {
            return ok Link{}
        }
        title = unescape(text[start..cursor])
        cursor += 1
        for cursor < end && strings.is_space(text[cursor]) {
            cursor += 1
        }
    }
    if cursor >= end || text[cursor] != ')' {
        return ok Link{}
    }
    return ok Link{valid: true, label_end: label_end, end: cursor + 1, destination: destination, title: title}
}

fun inline_text(text: &string, begin, end, level: int, links: bool, out: *string, bounds: *Limits) -> void or string {
    if level > bounds.depth {
        return fail "markdown: max_depth exceeded"
    }
    at := begin
    for at < end {
        tick(*bounds)?
        value := text[at]
        if value == '\\' && at + 1 < end {
            if text[at + 1] == '\n' {
                put(*out, "<br />\n", bounds)?
                at += 2
                continue
            }
            if punctuation(text[at + 1]) {
                escaped(*out, text[at + 1..at + 2], bounds)?
                at += 2
                continue
            }
        }
        if value == ' ' {
            count := scanned_run(text, at, end, u8(' '), *bounds)?
            if at + count < end && text[at + count] == '\n' && count >= 2 {
                put(*out, "<br />\n", bounds)?
                at += count + 1
                continue
            }
            escaped(*out, text[at..at + count], bounds)?
            at += count
            continue
        }
        if value == '`' {
            width := scanned_run(text, at, end, u8('`'), *bounds)?
            close := code_end(text, at + width, end, width, *bounds)?
            if close >= 0 {
                content := strings.replace(text[at + width..close], "\n", " ")
                if content.len >= 2 && content[0] == ' ' && content[content.len - 1] == ' ' && strings.trim(&content).len > 0 {
                    content = content[1..content.len - 1].clone()
                }
                put(*out, "<code>", bounds)?
                escaped(*out, &content, bounds)?
                put(*out, "</code>", bounds)?
                at = close + width
                continue
            }
            escaped(*out, text[at..at + width], bounds)?
            at += width
            continue
        }
        image := value == '!' && at + 1 < end && text[at + 1] == '['
        if (links && value == '[') || image {
            open := image ? at + 1 : at
            found := link(text, open, end, *bounds)?
            if found.valid {
                if safe_url(found.destination, image) {
                    put(*out, image ? "<img src=\"" : "<a href=\"", bounds)?
                    escaped(*out, found.destination, bounds)?
                    put(*out, "\"", bounds)?
                    if image {
                        put(*out, " alt=\"", bounds)?
                        alt := unescape(text[open + 1..found.label_end])
                        escaped(*out, &alt, bounds)?
                        put(*out, "\"", bounds)?
                    }
                    if found.title.len > 0 {
                        put(*out, " title=\"", bounds)?
                        escaped(*out, found.title, bounds)?
                        put(*out, "\"", bounds)?
                    }
                    put(*out, image ? " />" : ">", bounds)?
                    if !image {
                        inline_text(text, open + 1, found.label_end, level + 1, false, *out, *bounds)?
                        put(*out, "</a>", bounds)?
                    }
                } else {
                    inline_text(text, open + 1, found.label_end, level + 1, false, *out, *bounds)?
                }
                at = found.end
                continue
            }
        }
        if value == '*' || value == '_' {
            count := scanned_run(text, at, end, value, *bounds)?
            width := count >= 3 ? 3 : count
            can_open := at + count < end && !strings.is_space(text[at + count]) && (value != '_' || at == begin || !word(text[at - 1]))
            if can_open {
                close := emphasis_end(text, at + width, end, width, value, *bounds)?
                if close >= 0 {
                    put(*out, width == 3 ? "<em><strong>" : (width == 2 ? "<strong>" : "<em>"), bounds)?
                    inline_text(text, at + width, close, level + 1, links, *out, *bounds)?
                    put(*out, width == 3 ? "</strong></em>" : (width == 2 ? "</strong>" : "</em>"), bounds)?
                    at = close + width
                    continue
                }
            }
            escaped(*out, text[at..at + count], bounds)?
            at += count
            continue
        }
        escaped_byte(*out, value, bounds)?
        at += 1
    }
    return ok
}

fun indent(text: &string) -> int {
    at := 0
    for at < text.len && text[at] == ' ' {
        at += 1
    }
    return at
}

// A leading tab reaches the next four-column stop. Return the number of
// bytes to strip, preserving tabs and spaces inside the code itself.
fun code_indent(text: &string) -> int {
    for i in 0..4 {
        if i >= text.len {
            return 0
        }
        if text[i] == '\t' {
            return i + 1
        }
        if text[i] != ' ' {
            return 0
        }
    }
    return 4
}

fun marker(text: &string) -> Marker {
    at := indent(text)
    if at > 3 || at == text.len {
        return Marker{}
    }
    start := at
    value := text[at]
    ordered := value >= '0' && value <= '9'
    number := 0
    if ordered {
        for at < text.len && text[at] >= '0' && text[at] <= '9' && at - start < 9 {
            number = number * 10 + int(text[at] - '0')
            at += 1
        }
        if at == text.len || (text[at] != '.' && text[at] != ')') {
            return Marker{}
        }
    } else if value != '-' && value != '+' && value != '*' {
        return Marker{}
    }
    at += 1
    if at < text.len && text[at] != ' ' && text[at] != '\t' {
        return Marker{}
    }
    spaces := 0
    for at < text.len && text[at] == ' ' && spaces < 4 {
        at += 1
        spaces += 1
    }
    if at < text.len && text[at] == '\t' {
        at += 1
    }
    return Marker{valid: true, ordered: ordered, number: number, indent: start, content: at}
}

fun heading(text: &string) -> int {
    at := indent(text)
    if at > 3 {
        return 0
    }
    count := run(text, at, text.len, u8('#'))
    if count == 0 || count > 6 {
        return 0
    }
    if at + count < text.len && !strings.is_space(text[at + count]) {
        return 0
    }
    return count
}

fun fence(text: &string) -> Fence {
    at := indent(text)
    if at > 3 || at >= text.len || (text[at] != '`' && text[at] != '~') {
        return Fence{}
    }
    width := run(text, at, text.len, text[at])
    if width < 3 {
        return Fence{}
    }
    info := &strings.trim(text[at + width..])
    if text[at] == '`' && strings.contains(info, "`") {
        return Fence{}
    }
    return Fence{valid: true, byte: text[at], width: width, indent: at, info: info.clone()}
}

fun thematic(text: &string) -> bool {
    trimmed := &strings.trim(text)
    if trimmed.len == 0 {
        return false
    }
    mark := trimmed[0]
    if mark != '-' && mark != '*' && mark != '_' {
        return false
    }
    count := 0
    for i in 0..trimmed.len {
        value := trimmed[i]
        if value == mark {
            count += 1
        }
        else if value != ' ' && value != '\t' {
            return false
        }
    }
    return count >= 3
}

fun setext(text: &string) -> int {
    if indent(text) > 3 {
        return 0
    }
    trimmed := &strings.trim(text)
    if trimmed.len == 0 || (trimmed[0] != '=' && trimmed[0] != '-') {
        return 0
    }
    for i in 0..trimmed.len {
        if trimmed[i] != trimmed[0] {
            return 0
        }
    }
    return trimmed[0] == '=' ? 1 : 2
}

fun quote(text: &string) -> int {
    at := indent(text)
    if at > 3 || at == text.len || text[at] != '>' {
        return -1
    }
    at += 1
    if at < text.len && text[at] == ' ' {
        at += 1
    }
    return at
}

fun starts_block(text: &string) -> bool {
    return heading(text) > 0 || fence(text).valid || thematic(text) || marker(text).valid || quote(text) >= 0
}

fun blocks(lines: &list[string], level: int, paragraph_tags: bool, out: *string, bounds: *Limits) -> void or string {
    if level > bounds.depth {
        return fail "markdown: max_depth exceeded"
    }
    at := 0
    for at < lines.len {
        tick(*bounds)?
        if strings.trim(lines[at]).len == 0 {
            at += 1
            continue
        }
        opened := fence(lines[at])
        if opened.valid {
            put(*out, "<pre><code", bounds)?
            language_end := 0
            for language_end < opened.info.len && !strings.is_space(opened.info[language_end]) {
                language_end += 1
            }
            if language_end > 0 {
                put(*out, " class=\"language-", bounds)?
                escaped(*out, opened.info[0..language_end], bounds)?
                put(*out, "\"", bounds)?
            }
            put(*out, ">", bounds)?
            at += 1
            for at < lines.len {
                padding := indent(lines[at])
                closing_width := padding <= 3 ? run(lines[at], padding, lines[at].len, opened.byte) : 0
                if closing_width >= opened.width && strings.trim(lines[at][padding + closing_width..]).len == 0 {
                    at += 1
                    break
                }
                remove := padding < opened.indent ? padding : opened.indent
                escaped(*out, lines[at][remove..], bounds)?
                put(*out, "\n", bounds)?
                at += 1
            }
            put(*out, "</code></pre>\n", bounds)?
            continue
        }
        if code_indent(lines[at]) != 0 {
            put(*out, "<pre><code>", bounds)?
            // Blank lines belong to the block only if more code follows.
            pending := at
            for at < lines.len {
                if strings.trim(lines[at]).len == 0 {
                    at += 1
                    continue
                }
                if code_indent(lines[at]) == 0 {
                    break
                }
                for row in pending..at + 1 {
                    remove := code_indent(lines[row])
                    if remove != 0 {
                        escaped(*out, lines[row][remove..], bounds)?
                    }
                    put(*out, "\n", bounds)?
                }
                at += 1
                pending = at
            }
            put(*out, "</code></pre>\n", bounds)?
            continue
        }
        size := heading(lines[at])
        if size > 0 {
            begin := indent(lines[at]) + size
            content := &strings.trim(lines[at][begin..])
            end := content.len
            for end > 0 && content[end - 1] == '#' {
                end -= 1
            }
            if end == 0 {
                content = ""
            }
            else if end < content.len && strings.is_space(content[end - 1]) {
                content = strings.trim_right(content[0..end])
            }
            put(*out, "<h{size}>", bounds)?
            inline_text(content, 0, content.len, level, true, *out, *bounds)?
            put(*out, "</h{size}>\n", bounds)?
            at += 1
            continue
        }
        if thematic(lines[at]) {
            put(*out, "<hr />\n", bounds)?
            at += 1
            continue
        }
        quoted := quote(lines[at])
        if quoted >= 0 {
            nested: list[string]
            for at < lines.len {
                begin := quote(lines[at])
                if begin < 0 {
                    break
                }
                nested.push(lines[at][begin..].clone())
                at += 1
            }
            put(*out, "<blockquote>\n", bounds)?
            blocks(&nested, level + 1, true, *out, *bounds)?
            put(*out, "</blockquote>\n", bounds)?
            continue
        }
        first := marker(lines[at])
        if first.valid {
            items: list[Item]
            loose := false
            for at < lines.len {
                current := marker(lines[at])
                if !current.valid || current.indent != first.indent || current.ordered != first.ordered {
                    break
                }
                nested: list[string]
                nested.push(lines[at][current.content..].clone())
                at += 1
                blank := false
                for at < lines.len {
                    next := marker(lines[at])
                    if next.valid && next.indent == first.indent {
                        break
                    }
                    if strings.trim(lines[at]).len == 0 {
                        nested.push("")
                        blank = true
                        at += 1
                        continue
                    }
                    padding := indent(lines[at])
                    if padding >= current.content {
                        nested.push(lines[at][current.content..].clone())
                        at += 1
                        if blank {
                            loose = true
                        }
                        blank = false
                    } else if !blank && !starts_block(lines[at]) {
                        nested.push(lines[at].clone())
                        at += 1
                    } else {
                        break
                    }
                }
                if blank && at < lines.len && marker(lines[at]).valid {
                    loose = true
                }
                for nested.len > 1 && nested[nested.len - 1].len == 0 {
                    nested.pop()
                }
                items.push(Item{lines: nested})
            }
            if first.ordered {
                if first.number == 1 {
                    put(*out, "<ol>\n", bounds)?
                }
                else {
                    put(*out, "<ol start=\"{first.number}\">\n", bounds)?
                }
            } else {
                put(*out, "<ul>\n", bounds)?
            }
            for item in &items {
                put(*out, loose ? "<li>\n" : "<li>", bounds)?
                blocks(item.lines, level + 1, loose, *out, *bounds)?
                put(*out, "</li>\n", bounds)?
            }
            put(*out, first.ordered ? "</ol>\n" : "</ul>\n", bounds)?
            continue
        }
        paragraph: string
        for at < lines.len && strings.trim(lines[at]).len > 0 {
            if paragraph.len > 0 && starts_block(lines[at]) {
                break
            }
            if paragraph.len > 0 {
                paragraph.push('\n')
            }
            paragraph.push(strings.trim_left(lines[at]))
            at += 1
            if at < lines.len && setext(lines[at]) > 0 {
                size = setext(lines[at])
                at += 1
                break
            }
        }
        if size > 0 {
            put(*out, "<h{size}>", bounds)?
        }
        else if paragraph_tags {
            put(*out, "<p>", bounds)?
        }
        inline_text(&paragraph, 0, paragraph.len, level, true, *out, *bounds)?
        if size > 0 {
            put(*out, "</h{size}>\n", bounds)?
        }
        else if paragraph_tags {
            put(*out, "</p>\n", bounds)?
        }
        else if at < lines.len {
            put(*out, "\n", bounds)?
        }
    }
    return ok
}

fun prepare(text: &string, max_input, max_output, max_depth: int) -> Limits or string {
    if max_input <= 0 || max_input > 268435456 || max_output <= 0 || max_depth <= 0 || max_depth > 128 {
        return fail "markdown: invalid limits"
    }
    if text.len > max_input {
        return fail "markdown: max_input exceeded"
    }
    if !strings.valid_utf8(text) {
        return fail "markdown: input is not valid UTF-8"
    }
    return ok Limits{output: max_output, depth: max_depth, work: (text.len + 1) * 64}
}

pub fun render(text: &string, max_input: int = 16777216, max_output: int = 67108864, max_depth: int = 64) -> string or string {
    bounds := prepare(text, max_input, max_output, max_depth)?
    normalized := strings.replace(strings.replace(text, "\r\n", "\n"), "\r", "\n")
    lines: list[string]
    start := 0
    for i in 0..normalized.len {
        if normalized[i] == '\n' {
            lines.push(normalized[start..i].clone())
            start = i + 1
        }
    }
    if start < normalized.len {
        lines.push(normalized[start..].clone())
    }
    out: string
    blocks(&lines, 0, true, *out, *bounds)?
    return ok out
}

pub fun inline(text: &string, max_input: int = 16777216, max_output: int = 67108864, max_depth: int = 64) -> string or string {
    bounds := prepare(text, max_input, max_output, max_depth)?
    out: string
    if strings.contains(text, "\r") {
        normalized := strings.replace(strings.replace(text, "\r\n", "\n"), "\r", "\n")
        inline_text(&normalized, 0, normalized.len, 0, true, *out, *bounds)?
    } else {
        inline_text(text, 0, text.len, 0, true, *out, *bounds)?
    }
    return ok out
}
