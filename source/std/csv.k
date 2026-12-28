// Byte-preserving CSV and TSV. Quoted fields may contain separators, CR/LF,
// and doubled quotes. No whitespace trimming, header inference, or UTF-8 repair.
package csv

fun valid_separator(separator: u8) -> bool {
    return separator != '"' && separator != '\r' && separator != '\n' && separator != 0
}

// Empty input is no records. A blank record is []; a quoted empty field is [""].
// CRLF, LF and CR delimit records; line endings inside quotes are preserved.
// All limits are positive byte/count limits and are checked before appending.
pub fun parse(text: &string, separator: u8 = ',', max_input: int = 16777216,
    max_rows: int = 100000, max_cells: int = 1000000, max_cell: int = 1048576) -> list[list[string]] or string {
    if !valid_separator(separator) {
        return fail "csv: invalid separator"
    }
    if max_input <= 0 || max_rows <= 0 || max_cells <= 0 || max_cell <= 0 {
        return fail "csv: limits must be positive"
    }
    if text.len > max_input {
        return fail "csv: input limit exceeded"
    }
    rows: list[list[string]]
    row: list[string]
    cell: string
    at := 0
    cells := 0
    state := 0 // 0: field start, 1: unquoted, 2: quoted, 3: after closing quote.
    started := false
    for at < text.len {
        byte := text[at]
        if state == 2 {
            if byte == '"' {
                if at + 1 < text.len && text[at + 1] == '"' {
                    if cell.len >= max_cell {
                        return fail "csv: cell limit at byte {at}"
                    }
                    cell.push('"')
                    at += 2
                } else {
                    state = 3
                    at += 1
                }
            } else {
                if cell.len >= max_cell {
                    return fail "csv: cell limit at byte {at}"
                }
                cell.push(byte)
                at += 1
            }
            continue
        }
        if byte == separator || byte == '\r' || byte == '\n' {
            if byte == separator || started {
                if cells >= max_cells {
                    return fail "csv: cell count limit at byte {at}"
                }
                row.push(cell.take())
                cells += 1
            }
            state = 0
            if byte == separator {
                started = true
            } else {
                if rows.len >= max_rows {
                    return fail "csv: row limit at byte {at}"
                }
                rows.push(row.take())
                started = false
                if byte == '\r' && at + 1 < text.len && text[at + 1] == '\n' {
                    at += 1
                }
            }
            at += 1
            continue
        }
        if state == 3 {
            return fail "csv: unexpected byte after closing quote at byte {at}"
        }
        if byte == '"' {
            if state != 0 {
                return fail "csv: quote inside unquoted field at byte {at}"
            }
            state = 2
            started = true
            at += 1
            continue
        }
        if cell.len >= max_cell {
            return fail "csv: cell limit at byte {at}"
        }
        cell.push(byte)
        state = 1
        started = true
        at += 1
    }
    if state == 2 {
        return fail "csv: unterminated quoted field at byte {at}"
    }
    if started {
        if cells >= max_cells {
            return fail "csv: cell count limit at byte {at}"
        }
        row.push(cell.take())
        if rows.len >= max_rows {
            return fail "csv: row limit at byte {at}"
        }
        rows.push(row.take())
    }
    return ok rows
}

fun append(out: *string, value: &string, limit: int) -> void or string {
    if value.len > limit - out.len {
        return fail "csv: output limit exceeded"
    }
    out.push(value)
    return ok
}

fun append_byte(out: *string, value: u8, limit: int) -> void or string {
    if out.len >= limit {
        return fail "csv: output limit exceeded"
    }
    out.push(value)
    return ok
}

// Canonical output uses CRLF and minimal quoting. A single empty field is
// quoted so it remains distinct from a blank record. Use separator: '\t' for TSV.
pub fun encode(rows: &list[list[string]], separator: u8 = ',', max_output: int = 16777216) -> string or string {
    if !valid_separator(separator) {
        return fail "csv: invalid separator"
    }
    if max_output <= 0 {
        return fail "csv: output limit must be positive"
    }
    out: string
    for row in &rows {
        for i, cell in &row {
            if i > 0 {
                append_byte(*out, separator, max_output)?
            }
            quoted := row.len == 1 && cell.len == 0
            for j in 0..cell.len {
                byte := cell[j]
                if byte == separator || byte == '"' || byte == '\r' || byte == '\n' {
                    quoted = true
                }
            }
            if quoted {
                append_byte(*out, '"', max_output)?
            }
            for j in 0..cell.len {
                byte := cell[j]
                if quoted && byte == '"' {
                    append_byte(*out, '"', max_output)?
                }
                append_byte(*out, byte, max_output)?
            }
            if quoted {
                append_byte(*out, '"', max_output)?
            }
        }
        append(*out, "\r\n", max_output)?
    }
    return ok out
}
