// Each native position is borrowed for the duration of the callback.
// Keep only owned string keys across diagnostics. Speculative and editor
// scratch scopes never suppress messages in later requests.
@safe extern fun kc_diag_record(position, message: int) -> bool

@safe extern fun kc_source_line(file, index: int) -> int

// The lexer counts Unicode scalar values and slices count bytes. Translate
// both ends in one pass over just this row, including its one-past-end column.
struct SourceColumns {
    first, end: int
    complete: bool
}

fun source_columns(text: &string, first, end: int) -> SourceColumns {
    span := SourceColumns{first: text.len, end: text.len}
    column := 1
    for byte in 0..text.len + 1 {
        if byte < text.len && (text[byte] & 192) == 128 {
            continue
        }
        if column == first {
            span.first = byte
        }
        if column == end {
            span.end = byte
            span.complete = first > 0 && first <= end
            break
        }
        column += 1
    }
    return span
}

struct DiagnosticSite {
    file, line, column: int
}

reported_errors: map[string, bool]
reported_lines: map[string, bool]

fun diagnostic_site(position: int) -> DiagnosticSite {
    return DiagnosticSite{
        file: kc_vs_read(4, position, 0),
        line: kc_vs_read(4, position, 1),
        column: kc_vs_read(4, position, 2)
    }
}

// The producer marks recovery diagnostics. Their wording can change with the locale.
fun diagnostic_seen(site: DiagnosticSite, note, text: &string, suppress_followups: bool) -> bool {
    line := "{site.file}:{site.line}:{note}"
    if reported_lines.has(&line) {
        return true
    }
    // A separator can occur in both the specialization note and the error.
    key := "{site.column}:{line.len}:{line}{text}"
    if reported_errors.has(&key) {
        return true
    }
    reported_errors[key] = true
    if suppress_followups {
        reported_lines[line] = true
    }
    return false
}

fun diagnostic_prefix(site: DiagnosticSite) -> string {
    path := site.file >= 0 && site.file < kc_ir_source_count() ? tr_text(kc_call_source(site.file, 3)) : "?"
    return "{path}:{site.line}:{site.column}"
}

fun diagnostic_line(line: &string, column: int) -> string {
    out := "    {line}\n    "
    current := 1
    for i in 0..line.len {
        if current >= column {
            break
        }
        if (line[i] & 192) != 128 {
            out.push(line[i] == '\t' ? u8('\t') : u8(' '))
            current += 1
        }
    }
    out.push("^\n")
    return out
}

fun diagnostic_excerpt(site: DiagnosticSite) -> string {
    raw := kc_source_line(site.file, site.line - 1)
    if raw == 0 {
        return ""
    }
    bytes := tr_text(raw)
    // The native row excludes LF. A CR left by CRLF is not visible text.
    end := bytes.len
    if end > 0 && bytes[end - 1] == '\r' {
        end -= 1
    }
    return diagnostic_line(bytes[..end], site.column)
}

export fun kc_diagnostic(position, message, instance, context: int, transient, suppress_followups: bool) {
    at := diagnostic_site(position)
    text := tr_text(message)
    note := tr_text(context)
    if !transient && diagnostic_seen(at, &note, &text, suppress_followups) {
        return
    }
    // For a generic procedure, show the instantiating call first and then
    // the exact position in the body. Editor records use the call site.
    primary := note.len == 0 ? position : instance
    combined := note.len == 0 ? message : tc_native_text("{note}: {text}")
    if kc_diag_record(primary, combined) {
        return
    }
    site := diagnostic_site(primary)
    output := (kc_english() ? "{diagnostic_prefix(site)}: error: {tr_text(combined)}\n{diagnostic_excerpt(site)}" : "{diagnostic_prefix(site)}: ошибка: {tr_text(combined)}\n{diagnostic_excerpt(site)}").clone()
    if note.len != 0 {
        output.push((kc_english() ? "  see: {diagnostic_prefix(at)}\n{diagnostic_excerpt(at)}" : "  там: {diagnostic_prefix(at)}\n{diagnostic_excerpt(at)}"))
    }
    cli_write(&output, true)
}
