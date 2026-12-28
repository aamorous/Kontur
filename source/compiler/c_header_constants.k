// The zero width denotes an unsupported constant. Values keep their bit
// pattern in a Kontur int. Conversions use the C target widths.
struct CbNumber {
    value, bits: int
    unsigned: bool
}

fun cb_convert(number: CbNumber, bits: int, unsigned: bool) -> CbNumber {
    if number.bits == 0 {
        return CbNumber{}
    }
    value := number.value as u64
    if bits < 64 {
        mask := (u64(1) << bits) -% u64(1)
        value &= mask
        if !unsigned && (value & (u64(1) << (bits - 1))) != 0 {
            value |= ~mask
        }
    }
    return CbNumber{value: value as int, bits: bits, unsigned: unsigned}
}

fun cb_promote(number: CbNumber) -> CbNumber {
    if number.bits != 0 && number.bits < 32 {
        return cb_convert(number, 32, false)
    }
    return number
}

fun cb_number(s: &string, long64: bool) -> CbNumber {
    base := u64(10)
    i := 0
    if s.len > 1 && s[0] == '0' {
        if s[1] == 'x' || s[1] == 'X' {
            base = 16
            i = 2
        } else if s[1] == 'b' || s[1] == 'B' {
            base = 2
            i = 2
        } else {
            base = 8
        }
    }
    value := u64(0)
    first := i
    for i < s.len {
        digit := hex_digit(s[i])
        if digit < 0 || u64(digit) >= base {
            break
        }
        if value > (~u64(0) - u64(digit)) / base {
            return CbNumber{}
        }
        value = value * base + u64(digit)
        i += 1
    }
    if i == first {
        return CbNumber{}
    }
    longs := 0
    unsigned := false
    for i < s.len {
        switch s[i] {
        case 'l', 'L':
            longs += 1
        case 'u', 'U':
            unsigned = true
        default:
            return CbNumber{}
        }
        i += 1
    }
    bits := longs >= 2 || (longs == 1 && long64) ? 64 : 32
    if bits == 32 && (value > u64(0xffffffff) || (!unsigned && base == 10 && value > u64(0x7fffffff))) {
        bits = 64
    }
    if (bits == 32 && value > u64(0x7fffffff)) || value > u64(0x7fffffffffffffff) {
        unsigned = true
    }
    return CbNumber{value: value as int, bits: bits, unsigned: unsigned}
}

struct CbEscape {
    code, end: int
}

fun cb_escape(text: &string, at: int) -> CbEscape {
    if at >= text.len {
        return CbEscape{}
    }
    result := CbEscape{code: int(text[at]), end: at + 1}
    if text[at] != '\\' {
        return result
    }
    if result.end >= text.len {
        return CbEscape{}
    }
    next := text[result.end]
    result.end += 1
    switch next {
    case 'n':
        result.code = 10
    case 'r':
        result.code = 13
    case 't':
        result.code = 9
    case 'a':
        result.code = 7
    case 'b':
        result.code = 8
    case 'f':
        result.code = 12
    case 'v':
        result.code = 11
    case '\\', '\'', '"', '?':
        result.code = int(next)
    case 'x':
        result.code = 0
        for result.end < text.len {
            digit := hex_digit(text[result.end])
            if digit < 0 {
                break
            }
            result.code = (result.code * 16 + digit) & 255
            result.end += 1
        }
        if result.end == at + 2 {
            return CbEscape{}
        }
    default:
        if next < '0' || next > '7' {
            return CbEscape{}
        }
        result.code = int(next) - int('0')
        for result.end < text.len && result.end < at + 4 {
            ch := text[result.end]
            if ch < '0' || ch > '7' {
                break
            }
            result.code = result.code * 8 + int(ch) - int('0')
            result.end += 1
        }
        result.code &= 255
    }
    return result
}

fun cb_character(text: &string) -> CbNumber {
    at := 0
    for at < text.len && text[at] != '\'' {
        at += 1
    }
    decoded := cb_escape(text, at + 1)
    if decoded.end == 0 || decoded.end + 1 != text.len || text[decoded.end] != '\'' {
        return CbNumber{}
    }
    return CbNumber{value: decoded.code, bits: 32}
}

fun cb_rank(op: &string) -> int {
    switch op {
    case "||":
        return 1
    case "&&":
        return 2
    case "|":
        return 3
    case "^":
        return 4
    case "&":
        return 5
    case "==", "!=":
        return 6
    case "<", ">", "<=", ">=":
        return 7
    case "<<", ">>":
        return 8
    case "+", "-":
        return 9
    case "*", "/", "%":
        return 10
    }
    return 0
}

fun cb_join(a, b: CbNumber) -> CbNumber {
    if a.bits > b.bits {
        return a
    }
    if b.bits > a.bits {
        return b
    }
    return CbNumber{bits: a.bits, unsigned: a.unsigned || b.unsigned}
}

fun cb_compare(op: &string, a, b: CbNumber) -> bool {
    left := a.value
    right := b.value
    if a.unsigned {
        left ^= -9223372036854775808
        right ^= -9223372036854775808
    }
    switch op {
    case "&&":
        return a.value != 0 && b.value != 0
    case "||":
        return a.value != 0 || b.value != 0
    case "==":
        return left == right
    case "!=":
        return left != right
    case "<":
        return left < right
    case "<=":
        return left <= right
    case ">":
        return left > right
    }
    return left >= right
}

fun cb_binary(op: &string, lhs, rhs: CbNumber, active: bool) -> CbNumber {
    left := cb_promote(lhs)
    right := cb_promote(rhs)
    shape := cb_join(left, right)
    if op == "<<" || op == ">>" {
        shift := active ? right.value : 0
        if shift < 0 || shift >= left.bits {
            return CbNumber{}
        }
        if op == "<<" {
            left.value = ((left.value as u64) << shift) as int
        } else if left.unsigned {
            left.value = ((left.value as u64) >> shift) as int
        } else {
            left.value = left.value >> shift
        }
        return cb_convert(left, left.bits, left.unsigned)
    }
    a := cb_convert(left, shape.bits, shape.unsigned)
    b := cb_convert(right, shape.bits, shape.unsigned)
    switch op {
    case "+":
        shape.value = a.value +% b.value
    case "-":
        shape.value = a.value -% b.value
    case "*":
        shape.value = a.value *% b.value
    case "/", "%":
        if !active {
            shape.value = 0
        } else if b.value == 0 {
            return CbNumber{}
        } else if shape.unsigned {
            x, y := a.value as u64, b.value as u64
            shape.value = (op == "/" ? x / y : x % y) as int
        } else if b.value == -1 && (a.value == -9223372036854775808 || (a.bits == 32 && a.value == -2147483648)) {
            return CbNumber{}
        } else {
            shape.value = op == "/" ? a.value / b.value : a.value % b.value
        }
    case "&":
        shape.value = a.value & b.value
    case "|":
        shape.value = a.value | b.value
    case "^":
        shape.value = a.value ^ b.value
    default:
        return CbNumber{value: cb_compare(op, a, b) ? 1 : 0, bits: 32}
    }
    return cb_convert(shape, shape.bits, shape.unsigned)
}

fun cb_cast(value: CbNumber, node: &CbType) -> CbNumber {
    if value.bits == 0 || node.kind == CbKind.Enumeration {
        return value
    }
    if node.kind != CbKind.Base {
        return CbNumber{}
    }
    switch node.base {
    case "bool":
        return CbNumber{value: value.value == 0 ? 0 : 1, bits: 32}
    case "u8", "i8":
        return cb_convert(value, 8, node.base == "u8")
    case "u16", "i16":
        return cb_convert(value, 16, node.base == "u16")
    case "u32", "i32":
        return cb_convert(value, 32, node.base == "u32")
    case "u64", "i64":
        return cb_convert(value, 64, node.base == "u64")
    }
    return CbNumber{}
}

fun cb_unary(p: *CbParser, end: int, active: bool) -> CbNumber {
    if p.at >= end {
        return CbNumber{}
    }
    if cb_accept(*p, "(") {
        if cb_starts_type(p) {
            node := cb_specifiers(*p).node
            pointer := cb_accept(*p, "*")
            if node == 0 || p.at >= end || !cb_accept(*p, ")") {
                return CbNumber{}
            }
            value := cb_expression(*p, end, 11, active)
            if pointer {
                return value
            }
            return cb_cast(value, &p.types[node])
        }
        value := cb_expression(*p, end, 0, active)
        if p.at >= end || !cb_accept(*p, ")") {
            return CbNumber{}
        }
        return value
    }
    at := p.at
    p.at += 1
    switch p.tokens[at].kind {
    case CbTokenKind.Number:
        return cb_number(cb_text(p, at), p.long64)
    case CbTokenKind.Character:
        return cb_character(cb_text(p, at))
    case CbTokenKind.Word:
        if index := p.member_ids.get(cb_text(p, at)) {
            item := &p.members[index]
            return CbNumber{value: item.value, bits: item.large ? 64 : 32}
        }
    case CbTokenKind.Punctuation:
        op := cb_text(p, at)[0]
        if op == '+' || op == '-' || op == '~' || op == '!' {
            value := cb_promote(cb_expression(*p, end, 11, active))
            if value.bits == 0 {
                return CbNumber{}
            }
            if op == '!' {
                return CbNumber{value: value.value == 0 ? 1 : 0, bits: 32}
            }
            if op == '-' {
                value.value = 0 -% value.value
            } else if op == '~' {
                value.value = ~value.value
            }
            return cb_convert(value, value.bits, value.unsigned)
        }
    default:
        return CbNumber{}
    }
    return CbNumber{}
}

// Parse both arms to compute their common type. Arithmetic faults on a
// short-circuited path do not invalidate a C constant expression.
fun cb_expression(p: *CbParser, end, rank: int, active: bool) -> CbNumber {
    if !cb_enter(*p) {
        return CbNumber{}
    }
    defer {
        p.depth -= 1
    }
    left := cb_unary(*p, end, active)
    for left.bits != 0 && p.at < end {
        if rank == 0 && cb_accept(*p, "?") {
            yes := cb_promote(cb_expression(*p, end, 0, active && left.value != 0))
            if yes.bits == 0 || p.at >= end || !cb_accept(*p, ":") {
                return CbNumber{}
            }
            no := cb_promote(cb_expression(*p, end, 0, active && left.value == 0))
            if no.bits == 0 {
                return CbNumber{}
            }
            shape := cb_join(yes, no)
            return cb_convert(left.value != 0 ? yes : no, shape.bits, shape.unsigned)
        }
        at := p.at
        priority := cb_rank(cb_text(p, at))
        if priority <= rank {
            break
        }
        p.at += 1
        evaluate := active && !(priority == 1 && left.value != 0) && !(priority == 2 && left.value == 0)
        right := cb_expression(*p, end, priority, evaluate)
        if right.bits == 0 {
            return CbNumber{}
        }
        left = cb_binary(cb_text(p, at), left, right, active)
    }
    return left
}

fun cb_eval(p: *CbParser, first, last: int) -> CbNumber {
    if first < 0 || first >= last || last > p.tokens.len {
        return CbNumber{}
    }
    saved := p.at
    p.at = first
    number := cb_expression(*p, last, 0, true)
    done := p.at == last
    p.at = saved
    if !done || p.excessive {
        return CbNumber{}
    }
    return number
}
