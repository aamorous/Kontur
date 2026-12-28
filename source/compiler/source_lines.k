fun text_find(text, needle: &string, start: int) -> int {
    if needle.len == 0 {
        return start
    }
    last := text.len - needle.len
    for i in start..last + 1 {
        if text[i] == needle[0] && text[i..i + needle.len] == needle {
            return i
        }
    }
    return -1
}

// Byte offsets let tools process the archive without a string allocation
// per line. The final line may have no line terminator.
struct SourceLine {
    first, end, next: int
}

fun source_line(text: &string, first: int) -> SourceLine {
    end := first
    for end < text.len && text[end] != '\n' {
        end += 1
    }
    next := end == text.len ? end : end + 1
    if end > first && text[end - 1] == '\r' {
        end -= 1
    }
    return SourceLine{first: first, end: end, next: next}
}

fun source_text(text: &string, line: SourceLine) -> &string = text[line.first..line.end]

fun source_width(text: &string) -> int = kf_width(text, 0, text.len)

fun source_repeat(token: &string, count: int) -> string {
    out: string
    for _ in 0..count {
        out.push(token)
    }
    return out
}

