// Incremental, bounded JSON SAX reader. Call next until NeedInput, then feed
// one chunk; call finish after the last chunk and drain through End. Number
// text is the exact JSON lexeme, without a lossy conversion through f64.
package jsonstream

pub enum Kind {
    NeedInput,
    End,
    ObjectStart,
    ObjectEnd,
    ArrayStart,
    ArrayEnd,
    Key,
    String,
    Number,
    Bool,
    Null
}

pub struct Event {
    pub kind: Kind
    pub text: string
    pub boolean: bool
}

struct Frame {
    object: bool
    phase: int
}

pub struct Reader {
    input: string
    at: int
    finished: bool
    failed: string
    max_depth: int
    max_token: int
    max_chunk: int
    stack: list[Frame]
    root_done: bool
    mode: int
    token: string
    key: bool
    escape: int
    digits: int
    unicode: int
    high: int
    utf8_left: int
    utf8_low: int
    utf8_high: int
    number: int
    literal: string
    literal_kind: Kind
}

// Limits must be positive; max_depth is capped to keep resource use explicit.
// feed retains at most max_chunk input bytes; next retains one max_token token.
pub fun create(max_depth: int = 128, max_token: int = 1048576, max_chunk: int = 65536) -> Reader or string {
    if max_depth <= 0 || max_depth > 4096 || max_token <= 0 || max_chunk <= 0 {
        return fail "jsonstream: invalid limits"
    }
    return ok Reader{max_depth: max_depth, max_token: max_token, max_chunk: max_chunk}
}

pub fun feed(reader: *Reader, chunk: &string) -> void or string {
    if reader.failed.len > 0 {
        return fail reader.failed.clone()
    }
    if reader.finished {
        return fail "jsonstream: feed after finish"
    }
    if reader.at < reader.input.len {
        return fail "jsonstream: drain next before feeding another chunk"
    }
    if chunk.len > reader.max_chunk {
        return fail "jsonstream: chunk exceeds max_chunk"
    }
    // The previous chunk is fully consumed. Keep its allocation for the
    // next read, keeping the same independent copy of the caller's view.
    reader.input.clear()
    reader.input.push(chunk)
    reader.at = 0
    return ok
}

pub fun finish(reader: *Reader) -> void or string {
    if reader.failed.len > 0 {
        return fail reader.failed.clone()
    }
    reader.finished = true
    return ok
}

pub fun buffered_bytes(reader: &Reader) -> int {
    return reader.input.len - reader.at + reader.token.len
}

pub fun depth(reader: &Reader) -> int {
    return reader.stack.len
}

fun space(byte: u8) -> bool {
    return byte == ' ' || byte == '\t' || byte == '\n' || byte == '\r'
}

fun delimiter(byte: u8) -> bool {
    return space(byte) || byte == ',' || byte == ']' || byte == '}'
}

fun digit(byte: u8) -> bool {
    return byte >= '0' && byte <= '9'
}

fun hex(byte: u8) -> int {
    if byte >= '0' && byte <= '9' {
        return int(byte - '0')
    }
    if byte >= 'a' && byte <= 'f' {
        return int(byte - 'a') + 10
    }
    if byte >= 'A' && byte <= 'F' {
        return int(byte - 'A') + 10
    }
    return -1
}

fun append(reader: *Reader, byte: u8) -> void or string {
    if reader.token.len >= reader.max_token {
        return fail "jsonstream: token exceeds max_token"
    }
    reader.token.push(byte)
    return ok
}

fun append_unicode(reader: *Reader, point: int) -> void or string {
    width := point < 0x80 ? 1 : (point < 0x800 ? 2 : (point < 0x10000 ? 3 : 4))
    if width > reader.max_token - reader.token.len {
        return fail "jsonstream: token exceeds max_token"
    }
    reader.token.push(rune(point))
    return ok
}

fun string_token(reader: *Reader) -> Event or string {
    for reader.at < reader.input.len {
        byte := reader.input[reader.at]
        reader.at += 1
        if reader.escape == 3 {
            if byte != '\\' {
                return fail "jsonstream: high surrogate requires a low surrogate"
            }
            reader.escape = 4
            continue
        }
        if reader.escape == 4 {
            if byte != 'u' {
                return fail "jsonstream: high surrogate requires a low surrogate"
            }
            reader.escape = 5
            reader.unicode = 0
            reader.digits = 0
            continue
        }
        if reader.escape == 2 || reader.escape == 5 {
            nibble := hex(byte)
            if nibble < 0 {
                return fail "jsonstream: invalid Unicode escape"
            }
            reader.unicode = reader.unicode * 16 + nibble
            reader.digits += 1
            if reader.digits == 4 {
                point := reader.unicode
                if reader.escape == 5 {
                    if point < 0xdc00 || point > 0xdfff {
                        return fail "jsonstream: invalid low surrogate"
                    }
                    point = 0x10000 + (reader.high - 0xd800) * 1024 + point - 0xdc00
                    reader.high = 0
                    reader.escape = 0
                    append_unicode(*reader, point)?
                } else if point >= 0xd800 && point <= 0xdbff {
                    reader.high = point
                    reader.escape = 3
                } else {
                    if point >= 0xdc00 && point <= 0xdfff {
                        return fail "jsonstream: unpaired low surrogate"
                    }
                    reader.escape = 0
                    append_unicode(*reader, point)?
                }
            }
            continue
        }
        if reader.escape == 1 {
            reader.escape = 0
            switch byte {
            case '"', '\\', '/':
                append(*reader, byte)?
            case 'b':
                append(*reader, u8(8))?
            case 'f':
                append(*reader, u8(12))?
            case 'n':
                append(*reader, u8(10))?
            case 'r':
                append(*reader, u8(13))?
            case 't':
                append(*reader, u8(9))?
            case 'u':
                reader.escape = 2
                reader.digits = 0
                reader.unicode = 0
            default:
                return fail "jsonstream: invalid string escape"
            }
            continue
        }
        if reader.utf8_left > 0 {
            if int(byte) < reader.utf8_low || int(byte) > reader.utf8_high {
                return fail "jsonstream: invalid UTF-8 in string"
            }
            append(*reader, byte)?
            reader.utf8_left -= 1
            reader.utf8_low = 0x80
            reader.utf8_high = 0xbf
            continue
        }
        if byte == '"' {
            reader.mode = 0
            if reader.key {
                reader.stack[reader.stack.len - 1].phase = 2
            }
            return ok Event{kind: reader.key ? Kind.Key : Kind.String, text: reader.token.take()}
        }
        if byte == '\\' {
            reader.escape = 1
            continue
        }
        if byte < 0x20 {
            return fail "jsonstream: unescaped control byte in string"
        }
        if byte < 0x80 {
            // Copy a run of plain bytes at once. Stop at the token bound
            // so the next byte still gets the normal grammar/limit check.
            start := reader.at - 1
            remaining := reader.max_token - reader.token.len
            if remaining == 0 {
                return fail "jsonstream: token exceeds max_token"
            }
            end := reader.at
            for end < reader.input.len && end - start < remaining {
                b := reader.input[end]
                if b < 0x20 || b >= 0x80 || b == '"' || b == '\\' {
                    break
                }
                end += 1
            }
            reader.token.push(reader.input[start..end])
            reader.at = end
            continue
        } else {
            reader.utf8_low = 0x80
            reader.utf8_high = 0xbf
            if byte >= 0xc2 && byte <= 0xdf {
                reader.utf8_left = 1
            } else if byte >= 0xe0 && byte <= 0xef {
                reader.utf8_left = 2
                if byte == 0xe0 {
                    reader.utf8_low = 0xa0
                }
                if byte == 0xed {
                    reader.utf8_high = 0x9f
                }
            } else if byte >= 0xf0 && byte <= 0xf4 {
                reader.utf8_left = 3
                if byte == 0xf0 {
                    reader.utf8_low = 0x90
                }
                if byte == 0xf4 {
                    reader.utf8_high = 0x8f
                }
            } else {
                return fail "jsonstream: invalid UTF-8 in string"
            }
        }
        append(*reader, byte)?
    }
    if reader.finished {
        return fail "jsonstream: truncated string"
    }
    return ok Event{kind: Kind.NeedInput}
}

fun valid_number_end(state: int) -> bool {
    return state == 2 || state == 3 || state == 5 || state == 8
}

fun number_token(reader: *Reader) -> Event or string {
    for reader.at < reader.input.len {
        byte := reader.input[reader.at]
        state := reader.number
        if valid_number_end(state) && delimiter(byte) {
            reader.mode = 0
            return ok Event{kind: Kind.Number, text: reader.token.take()}
        }
        if state == 0 {
            if byte == '-' {
                reader.number = 1
            }
            else if byte == '0' {
                reader.number = 2
            }
            else if byte >= '1' && byte <= '9' {
                reader.number = 3
            }
            else {
                return fail "jsonstream: invalid number"
            }
        } else if state == 1 {
            if byte == '0' {
                reader.number = 2
            }
            else if byte >= '1' && byte <= '9' {
                reader.number = 3
            }
            else {
                return fail "jsonstream: digit required after minus"
            }
        } else if state == 2 || state == 3 {
            if state == 3 && digit(byte) {
                reader.number = 3
            }
            else if byte == '.' {
                reader.number = 4
            }
            else if byte == 'e' || byte == 'E' {
                reader.number = 6
            }
            else {
                return fail "jsonstream: invalid number suffix or leading zero"
            }
        } else if state == 4 || state == 7 {
            if !digit(byte) {
                return fail "jsonstream: digit required in number"
            }
            reader.number = state == 4 ? 5 : 8
        } else if state == 5 {
            if digit(byte) {
                reader.number = 5
            }
            else if byte == 'e' || byte == 'E' {
                reader.number = 6
            }
            else {
                return fail "jsonstream: invalid fraction suffix"
            }
        } else if state == 6 {
            if byte == '+' || byte == '-' {
                reader.number = 7
            }
            else if digit(byte) {
                reader.number = 8
            }
            else {
                return fail "jsonstream: digit required in exponent"
            }
        } else if state == 8 {
            if !digit(byte) {
                return fail "jsonstream: invalid exponent suffix"
            }
        }
        append(*reader, byte)?
        reader.at += 1
    }
    if !reader.finished {
        return ok Event{kind: Kind.NeedInput}
    }
    if !valid_number_end(reader.number) {
        return fail "jsonstream: truncated number"
    }
    reader.mode = 0
    return ok Event{kind: Kind.Number, text: reader.token.take()}
}

fun literal_token(reader: *Reader) -> Event or string {
    for reader.token.len < reader.literal.len && reader.at < reader.input.len {
        byte := reader.input[reader.at]
        if byte != reader.literal[reader.token.len] {
            return fail "jsonstream: invalid literal"
        }
        append(*reader, byte)?
        reader.at += 1
    }
    if reader.token.len < reader.literal.len {
        if reader.finished {
            return fail "jsonstream: truncated literal"
        }
        return ok Event{kind: Kind.NeedInput}
    }
    if reader.at == reader.input.len && !reader.finished {
        return ok Event{kind: Kind.NeedInput}
    }
    if reader.at < reader.input.len && !delimiter(reader.input[reader.at]) {
        return fail "jsonstream: invalid literal suffix"
    }
    reader.mode = 0
    boolean := reader.literal == "true"
    reader.token.clear()
    return ok Event{kind: reader.literal_kind, boolean: boolean}
}

fun consumed_value(reader: *Reader) {
    if reader.stack.len == 0 {
        reader.root_done = true
    }
    else {
        reader.stack[reader.stack.len - 1].phase = reader.stack[reader.stack.len - 1].object ? 4 : 2
    }
}

fun scan(reader: *Reader) -> Event or string {
    for {
        if reader.mode == 1 {
            return string_token(*reader)
        }
        if reader.mode == 2 {
            return number_token(*reader)
        }
        if reader.mode == 3 {
            return literal_token(*reader)
        }
        for reader.at < reader.input.len && space(reader.input[reader.at]) {
            reader.at += 1
        }
        if reader.at == reader.input.len {
            if !reader.finished {
                return ok Event{kind: Kind.NeedInput}
            }
            if reader.stack.len > 0 || !reader.root_done {
                return fail "jsonstream: truncated document"
            }
            return ok Event{kind: Kind.End}
        }
        byte := reader.input[reader.at]
        if reader.stack.len > 0 {
            last := reader.stack.len - 1
            object := reader.stack[last].object
            phase := reader.stack[last].phase
            if (object && (phase == 0 || phase == 4) && byte == '}') || (!object && (phase == 0 || phase == 2) && byte == ']') {
                reader.stack.pop()
                reader.at += 1
                return ok Event{kind: object ? Kind.ObjectEnd : Kind.ArrayEnd}
            }
            if (object && phase == 4) || (!object && phase == 2) {
                if byte != ',' {
                    return fail "jsonstream: comma or container end required"
                }
                reader.stack[last].phase = 1
                reader.at += 1
                continue
            }
            if object && phase == 2 {
                if byte != ':' {
                    return fail "jsonstream: colon required after key"
                }
                reader.stack[last].phase = 3
                reader.at += 1
                continue
            }
            if object && (phase == 0 || phase == 1) {
                if byte != '"' {
                    return fail "jsonstream: object key must be a string"
                }
                reader.key = true
                reader.escape = 0
                reader.utf8_left = 0
                reader.mode = 1
                reader.at += 1
                reader.token.clear()
                continue
            }
        } else if reader.root_done {
            return fail "jsonstream: trailing data after document"
        }
        if byte == '[' || byte == '{' {
            if reader.stack.len >= reader.max_depth {
                return fail "jsonstream: maximum depth exceeded"
            }
            consumed_value(*reader)
            reader.stack.push(Frame{object: byte == '{'})
            reader.at += 1
            return ok Event{kind: byte == '{' ? Kind.ObjectStart : Kind.ArrayStart}
        }
        if byte == '"' {
            consumed_value(*reader)
            reader.key = false
            reader.escape = 0
            reader.utf8_left = 0
            reader.mode = 1
            reader.at += 1
            reader.token.clear()
            continue
        }
        if byte == '-' || digit(byte) {
            consumed_value(*reader)
            reader.mode = 2
            reader.number = 0
            reader.token.clear()
            continue
        }
        if byte == 't' || byte == 'f' || byte == 'n' {
            consumed_value(*reader)
            reader.mode = 3
            reader.literal = byte == 't' ? "true" : (byte == 'f' ? "false" : "null")
            reader.literal_kind = byte == 'n' ? Kind.Null : Kind.Bool
            reader.token.clear()
            continue
        }
        return fail "jsonstream: JSON value required"
    }
}

// Errors are sticky. End is returned only after finish and a complete single
// document; NeedInput means another feed or finish is needed. Drain to End to
// validate the whole document, even when a caller ignores later SAX events.
pub fun next(reader: *Reader) -> Event or string {
    if reader.failed.len > 0 {
        return fail reader.failed.clone()
    }
    switch result_value in scan(*reader) {
    case ok:
        event := result_value
        return ok event
    case fail:
        message := result_value
        reader.failed = message.clone()
        return fail message
    }
}
