// Quote a single invalid byte as exactly three octal digits so adjacent
// digits in the source cannot extend the escape.
fun cp_octal(out: *string, value: int) {
    out.push(u8(92))
    out.push(u8(48 + (value >> 6)))
    out.push(u8(48 + ((value >> 3) & 7)))
    out.push(u8(48 + (value & 7)))
}

fun cp_utf8_width(text: &string, start, first: int) -> int {
    if first < 0xc2 || first > 0xf4 {
        return 0
    }
    n := first < 0xe0 ? 2 : first < 0xf0 ? 3 : 4
    if n > text.len - start {
        return 0
    }
    next := text[start + 1]
    if first == 0xe0 && next < 0xa0 || first == 0xed && next >= 0xa0 ||
    first == 0xf0 && next < 0x90 || first == 0xf4 && next >= 0x90 {
        return 0
    }
    for i in 1..n {
        if (text[start + i] & u8(0xc0)) != u8(0x80) {
            return 0
        }
    }
    return n
}

// Internal literals encode NUL as C0 80 and a literal C0 as C0 C0.
// Keep valid UTF-8 readable and escape lone bytes independently.
fun cp_escape(text: &string) -> string {
    out: string
    out.reserve(text.len)
    i := 0
    for i < text.len {
        ch := int(text[i])
        if ch == 0xc0 && i + 1 < text.len && (text[i + 1] == 0xc0 || text[i + 1] == 0x80) {
            cp_octal(*out, text[i + 1] == 0xc0 ? 0xc0 : 0)
            i += 2
            continue
        }
        if ch == 34 || ch == 92 || ch == 63 {
            out.push(u8(92))
            out.push(u8(ch))
        } else if ch == 10 {
            out.push("\\n")
        } else if ch == 9 {
            out.push("\\t")
        } else if ch < 32 || ch == 127 {
            cp_octal(*out, ch)
        } else if ch < 128 {
            out.push(u8(ch))
        } else {
            n := cp_utf8_width(text, i, ch)
            if n != 0 {
                out.push(text[i..i + n])
                i += n
                continue
            }
            cp_octal(*out, ch)
        }
        i += 1
    }
    return out
}

export fun kc_cp_escape(pointer: int) -> int = tc_native_text(cp_escape(tr_text(pointer)))
