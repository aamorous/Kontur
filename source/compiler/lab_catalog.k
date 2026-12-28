when build.os != "web" {
    // Catalog entries include intentionally invalid programs. Read the same
    // lexemes and decoded literals without publishing parser diagnostics.
    fun lab_lex(text: &string) -> list[Lexeme] {
        unsafe {
            scanner := Scanner{bytes: ptr[u8](text), limit: text.len, at: Location{line: 1, column: 1}, probe: true, keep_literals: true}
            return lex_all(*scanner)
        }
    }

    fun lab_tag_path(tags: *string, name: &string) {
        tags.push(u8(' '))
        for i in 0..name.len {
            ch := name[i]
            if (ch < 128 && letter(ch)) || digit(ch) || ch == ':' || ch == '.' || ch == '/' || ch == '+' || ch == '-' {
                tags.push(ch)
            }
        }
        if sh_starts(name, "std:") {
            tags.push(u8(' '))
            tags.push(name[4..])
        }
    }

    fun lab_tags(text, group, section, topic, source, identity: &string) -> string {
        tags := "{group} {section} {topic} {source} {identity}"
        tokens := lab_lex(text)
        clones, grouped, arrow := false, false, false
        i := 0
        for i + 1 < tokens.len {
            kind := tokens[i].kind
            i += 1
            next := tokens[i]
            if kind == LexKind.Dot && next.kind == LexKind.Ident {
                name := &text[next.begin.offset..next.end.offset]
                if name == "clone" {
                    clones = true
                }
                if i + 1 < tokens.len && tokens[i + 1].kind == LexKind.LParen {
                    tags.push(" .")
                    tags.push(name)
                }
            }
            if kind == LexKind.Ident && next.kind == LexKind.Arrow {
                arrow = true
            }
            path := i - 1
            if kind == LexKind.KwImport {
                path = i
                if next.kind == LexKind.LParen {
                    grouped = true
                    i += 1
                    continue
                }
            } else if kind == LexKind.RParen {
                grouped = false
                continue
            } else if !grouped {
                continue
            }
            if tokens[path].kind == LexKind.Ident && path + 1 < tokens.len && tokens[path + 1].kind == LexKind.String {
                alias := tokens[path]
                tags.push(u8(' '))
                tags.push(text[alias.begin.offset..alias.end.offset])
                path += 1
            }
            if tokens[path].kind == LexKind.String {
                lab_tag_path(*tags, tr_text(tokens[path].code))
                i = path + 1
            }
        }
        if clones {
            tags.push(" clone clone() клонирование")
        }
        if arrow || sh_starts(topic, "lambda-") || topic == "arrow-functions" {
            tags.push(" -> lambda лямбда лямбды стрелка")
        }
        if topic == "methods" || topic == "arrow-functions" || topic == "ufcs-chain" {
            tags.push(" UFCS цепочки через точку")
        }
        if kb_contains(&tags, "reflect") {
            tags.push(" reflection рефлексия")
        }
        return tags
    }
}
