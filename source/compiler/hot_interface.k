when build.os != "web" {
    struct HotOrigin {
        offset: int
        generated: bool
    }

    struct HotShared {
        text: string
        origins: list[HotOrigin]
    }

    fun hot_letter(ch: u8) -> bool = ch < 128 && letter(ch)

    fun hot_word(ch: u8) -> bool = hot_letter(ch) || digit(ch)

    fun hot_quote(text: &string, at: int) -> int {
        quote := text[at]
        i := at + 1
        for i < text.len {
            if text[i] == '\\' && i + 1 < text.len {
                i += 2
            } else {
                ch := text[i]
                i += 1
                if ch == quote {
                    break
                }
            }
        }
        return i
    }

    fun hot_until(text: &string, at: int, ch: u8) -> int {
        i := at
        for i < text.len && text[i] != ch {
            i += 1
        }
        return i
    }

    fun hot_blanks(text: &string, at: int) -> int {
        i := at
        for i < text.len && sh_space(text[i]) {
            i += 1
        }
        return i
    }

    // Record only changes of origin. Header declarations must keep their
    // own linkage, even between two regions of compiler-generated code.
    fun hot_flatten(text: &string) -> HotShared {
        shared: HotShared
        shared.text.reserve(text.len)
        generated := false
        start, keep := 0, 0
        for start < text.len {
            end := hot_until(text, start, '\n')
            if text[start] == '#' {
                line := &text[start..end]
                number := hot_blanks(line, 1)
                if number < line.len && digit(line[number]) {
                    shared.text.push(text[keep..start])
                    keep = end
                    quote := hot_until(line, number, '"')
                    if quote < line.len {
                        stop := hot_until(line, quote + 1, '"')
                        name := &line[quote + 1..stop]
                        current := stop < line.len && (name == "KONTUR_HOT_SHARED" ||
                            path_suffix(name, "/KONTUR_HOT_SHARED") || path_suffix(name, "\\KONTUR_HOT_SHARED"))
                        if current != generated {
                            generated = current
                            shared.origins.push({offset: shared.text.len, generated: generated})
                        }
                    }
                }
            }
            start = end + 1
        }
        shared.text.push(text[keep..])
        return shared
    }

    enum HotRewrite {
        Definition,
        Declaration,
        Tiny
    }

    // Use the same token boundaries for storage modifiers and TinyCC's
    // glibc typedefs. Literals and longer identifiers stay byte-for-byte.
    fun hot_rewrite(out: *string, text: &string, mode: HotRewrite) {
        if mode == HotRewrite.Declaration {
            out.push("extern ")
        }
        i, keep := 0, 0
        for i < text.len {
            if text[i] == '"' || text[i] == '\'' {
                i = hot_quote(text, i)
                continue
            }
            if !hot_letter(text[i]) {
                i += 1
                continue
            }
            first := i
            i += 1
            for i < text.len && hot_word(text[i]) {
                i += 1
            }
            word := &text[first..i]
            if mode == HotRewrite.Tiny {
                if word == "_Float32" || word == "_Float64" || word == "_Float32x" || word == "_Float64x" {
                    out.push(text[keep..first])
                    out.push("k_hot_tcc")
                    keep = first
                }
            } else if word == "static" || word == "inline" || word == "__inline__" ||
            (word == "extern" && mode == HotRewrite.Declaration) {
                out.push(text[keep..first])
                keep = i
            }
        }
        out.push(text[keep..])
    }

    struct HotItem {
        end, head, init: int
        type_decl, storage, function: bool
    }

    fun hot_function_name(word: &string) -> bool {
        switch word {
        case "", "__attribute__", "__declspec", "typeof", "__typeof__", "_Atomic", "void":
            return false
        }
        return true
    }

    fun hot_item(text: &string, start: int) -> HotItem {
        item: HotItem
        i, parens, braces, brackets := start, 0, 0, 0
        candidate, named := false, false
        for i < text.len {
            ch := text[i]
            top := parens == 0 && braces == 0 && brackets == 0
            if ch == '"' || ch == '\'' {
                i = hot_quote(text, i)
                candidate = false
                continue
            }
            if hot_letter(ch) {
                first := i
                i += 1
                for i < text.len && hot_word(text[i]) {
                    i += 1
                }
                if top {
                    word := &text[first..i]
                    item.type_decl = item.type_decl || word == "typedef"
                    item.storage = item.storage || word == "static"
                    candidate = hot_function_name(word)
                }
                continue
            }
            switch ch {
            case '(':
                named = named || (top && candidate)
                parens += 1
            case ')':
                parens -= 1
            case '[':
                brackets += 1
            case ']':
                brackets -= 1
            case '=':
                if top && item.init == 0 {
                    item.init = i
                }
            case '{':
                if top && item.init == 0 && !item.type_decl && named {
                    item.function = true
                    item.head = i
                }
                braces += 1
            case '}':
                braces -= 1
                if item.function && braces == 0 {
                    item.end = i + 1
                    break
                }
            case ';':
                if top {
                    item.end = i + 1
                    break
                }
            }
            if !sh_space(ch) {
                candidate = false
            }
            i += 1
        }
        return item
    }

    fun hot_interface(out: *string, shared: &HotShared, declarations: bool) {
        s := &shared.text
        start, source := 0, 0
        generated := false
        mode := declarations ? HotRewrite.Declaration : HotRewrite.Definition
        for start < s.len {
            if sh_space(s[start]) {
                out.push(s[start])
                start += 1
                continue
            }
            if s[start] == '#' {
                end := hot_until(s, start, '\n')
                out.push(s[start..end])
                start = end
                continue
            }
            for source < shared.origins.len && shared.origins[source].offset <= start {
                generated = shared.origins[source].generated
                source += 1
            }
            item := hot_item(s, start)
            if item.end == 0 {
                out.push(s[start..])
                break
            }
            if !generated || item.type_decl || (!item.storage && !item.function) {
                out.push(s[start..item.end])
            } else if item.function {
                hot_rewrite(*out, s[start..item.head], mode)
                if declarations {
                    out.push(";\n")
                } else {
                    out.push(s[item.head..item.end])
                }
            } else if declarations {
                end := item.init != 0 ? item.init : item.end - 1
                hot_rewrite(*out, s[start..end], mode)
                out.push(";\n")
            } else {
                hot_rewrite(*out, s[start..item.end], mode)
            }
            start = item.end
        }
    }
}
