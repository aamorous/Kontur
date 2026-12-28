when build.os != "web" {
    fun toc_rule(text, prefix: &string) -> bool {
        if text.len < prefix.len + 32 || !sh_starts(text, prefix) {
            return false
        }
        symbol := text[prefix.len]
        if symbol != '=' && symbol != '-' {
            return false
        }
        end := prefix.len
        for end < text.len && text[end] == symbol {
            end += 1
        }
        return end - prefix.len >= 32 && (end == text.len || text[end..] == " */")
    }

    fun toc_short(title: &string) -> string {
        limit := title.len
        for separator in & {": ", " — ", " ("} {
            at := text_find(title[..limit], separator, 0)
            if at >= 0 {
                limit = at
            }
        }
        width := 0
        for i in 0..limit {
            if (title[i] & 192) != 128 {
                if width == 50 {
                    return title[..i].clone()
                }
                width += 1
            }
        }
        return title[..limit].clone()
    }

    fun toc_digits(text: &string, first: int) -> int {
        i := first
        for i < text.len && digit(text[i]) {
            i += 1
        }
        return i
    }

    fun toc_part(text: &string) -> string {
        if !sh_starts(text, " * ") {
            return ""
        }
        at := 3
        if kf_prefix(text, at, "Part ") {
            end := toc_digits(text, at + 5)
            if end > at + 5 && kf_prefix(text, end, ") ") {
                at = end + 2
            }
        } else {
            end := toc_digits(text, at)
            if end > at && kf_prefix(text, end, ". ") {
                at = end + 2
            }
        }
        return at < text.len && text[at] != ' ' ? text[at..].clone() : ""
    }

    fun toc_section(text: &string) -> string {
        if !sh_starts(text, "/* ---") {
            return ""
        }
        start := 6
        for start < text.len && text[start] == '-' {
            start += 1
        }
        if start == text.len || text[start] != ' ' {
            return ""
        }
        start += 1
        end := text.len - (path_suffix(text, "*/") ? 2 : 0)
        for end > start && text[end - 1] == ' ' {
            end -= 1
        }
        padding := end
        for padding > start && text[padding - 1] == '-' {
            padding -= 1
        }
        if end - padding >= 3 && padding > start && text[padding - 1] == ' ' {
            end = padding
        }
        if start >= end {
            return ""
        }
        number := toc_digits(text, start)
        if number > start && number + 1 < end && text[number] == '.' && digit(text[number + 1]) {
            index := toc_digits(text, number + 1)
            if index < end && text[index] == ')' {
                index += 1
            }
            if index < end && text[index] == ' ' {
                start = index + 1
            }
        }
        return sh_trim(text[start..end])
    }
}
