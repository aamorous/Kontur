when build.os != "web" {
    fun text_replace(s, what, replacement: &string) -> string {
        if what.len == 0 {
            return s.clone()
        }
        out: string
        first := 0
        for first < s.len {
            i := text_find(s, what, first)
            if i < 0 {
                break
            }
            out.push(s[first..i])
            out.push(replacement)
            first = i + what.len
        }
        out.push(s[first..])
        return out
    }

    // Unicode whitespace including non-breaking spaces in pasted Markdown.
    fun doc_space(text: &string, i: int) -> int {
        a := text[i]
        if a == ' ' || (a >= 9 && a <= 13) || (a >= 28 && a <= 31) {
            return 1
        }
        if i + 1 >= text.len || a < 0xc2 {
            return 0
        }
        b := text[i + 1]
        if a == 0xc2 && (b == 0x85 || b == 0xa0) {
            return 2
        }
        if i + 2 >= text.len {
            return 0
        }
        c := text[i + 2]
        if (a == 0xe1 && b == 0x9a && c == 0x80) || (a == 0xe2 && b == 0x81 && c == 0x9f) ||
        (a == 0xe3 && b == 0x80 && c == 0x80) ||
        (a == 0xe2 && b == 0x80 && ((c >= 0x80 && c <= 0x8a) || c == 0xa8 || c == 0xa9 || c == 0xaf)) {
            return 3
        }
        return 0
    }

    fun doc_trim(text: &string) -> &string {
        first, last := 0, text.len
        for first < last {
            n := doc_space(text, first)
            if n == 0 {
                break
            }
            first += n
        }
        for first < last {
            i := last - 1
            for i > first && (text[i] & 192) == 128 {
                i -= 1
            }
            if doc_space(text, i) != last - i {
                break
            }
            last = i
        }
        return text[first..last]
    }

    fun doc_newlines(text: &string, both: bool = false) -> &string {
        first, last := 0, text.len
        for both && first < last && text[first] == '\n' {
            first += 1
        }
        for first < last && text[last - 1] == '\n' {
            last -= 1
        }
        return text[first..last]
    }

    fun html_escape(text: &string) -> string {
        result: string
        start := 0
        for i in 0..text.len {
            byte := text[i]
            if byte == '&' || byte == '<' || byte == '>' {
                result.push(text[start..i])
                result.push(byte == '&' ? "&amp;" : byte == '<' ? "&lt;" : "&gt;")
                start = i + 1
            }
        }
        result.push(text[start..])
        return result
    }

    fun doc_id(name: &string) -> bool {
        for i in 0..name.len {
            if !letter(name[i]) && !digit(name[i]) && name[i] != '-' {
                return false
            }
        }
        return name.len != 0
    }

    fun doc_slug(text: &string) -> string {
        out: string
        dash := false
        i := 0
        for i < text.len {
            if text[i] == '<' {
                end := text_find(text, ">", i + 1)
                if end >= 0 {
                    i = end + 1
                    continue
                }
            }
            code := int(text[i])
            width := code < 128 ? 1 : cp_utf8_width(text, i, code)
            if width == 2 {
                code = ((code & 31) << 6) | (int(text[i + 1]) & 63)
            } else if width != 1 {
                code = 0
            }
            i += width == 0 ? 1 : width
            if (code >= 'A' && code <= 'Z') || (code >= 0x410 && code <= 0x42f) {
                code += 32
            } else if code == 0x401 {
                code = 0x451
            }
            if (code >= 'a' && code <= 'z') || kf_digit(code) || (code >= 0x430 && code <= 0x44f) || code == 0x451 {
                if dash && out.len != 0 {
                    out.push("-")
                }
                dash = false
                if code < 128 {
                    out.push(u8(code))
                } else {
                    out.push(u8(192 | (code >> 6)))
                    out.push(u8(128 | (code & 63)))
                }
            } else {
                dash = true
            }
        }
        return out
    }
}
