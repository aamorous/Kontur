when build.os != "web" {
    struct ExampleDiagnostic {
        line, message: string
    }

    fun doc_count(line: &string) -> bool {
        marker := (kc_english() ? ".k: errors: " : ".k: ошибок: ")
        i := text_find(line, &marker, 0)
        if i < 1 || i + marker.len == line.len {
            return false
        }
        for j in 0..i {
            if sh_space(line[j]) {
                return false
            }
        }
        return toc_digits(line, i + marker.len) == line.len
    }

    fun doc_diagnostics(input: &string) -> string {
        keep: list[string]
        for line in sh_lines(doc_newlines(input)) {
            if !doc_count(&line) {
                keep.push(line)
            }
        }
        result := cg_join(&keep, "\n")
        return doc_newlines(&result).clone()
    }

    fun doc_error(line: &string) -> ExampleDiagnostic {
        marker := (kc_english() ? ": error: " : ": ошибка: ")
        for at in 0..line.len {
            if sh_space(line[at]) {
                break
            }
            if line[at] != ':' || at == 0 {
                continue
            }
            row := toc_digits(line, at + 1)
            if row == at + 1 || row == line.len || line[row] != ':' {
                continue
            }
            col := toc_digits(line, row + 1)
            if col > row + 1 && kf_prefix(line, col, &marker) {
                return ExampleDiagnostic{line: line[at + 1..row].clone(), message: line[col + marker.len..].clone()}
            }
        }
        return {}
    }

    fun doc_summary(text: &string, errors: bool) -> string {
        line := text_find(text, "\n", 0)
        first := &text[..line < 0 ? text.len : line]
        if errors {
            error := doc_error(first)
            if error.line.len != 0 {
                return error.message.take()
            }
        }
        if sh_starts(first, "panic: ") {
            colon := text_find(first, ":", 7)
            if colon > 7 {
                row := toc_digits(first, colon + 1)
                if row > colon + 1 && row < first.len && first[row] == ':' {
                    col := toc_digits(first, row + 1)
                    if col > row + 1 && kf_prefix(first, col, ": ") {
                        return first[col + 2..].clone()
                    }
                }
                if kf_prefix(first, colon, ": ") {
                    return first[colon + 2..].clone()
                }
            }
        }
        return first.clone()
    }
}
