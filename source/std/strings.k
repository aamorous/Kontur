// std:strings searches, splits, joins, changes case and parses numbers.
// trim borrows a slice of its input. index returns an optional byte offset.
// split, replace and to_upper can allocate owned results.
//   for word in strings.fields(&line) { ... }
//   n := strings.parse_int(strings.trim(&text))?
// When the loop leaves s unchanged, for x in strings.lines(&s) can borrow each piece directly.
// The same optimization applies to fields and split. Assigning the result to a variable builds a list.
package strings

// Check UTF-8 and allow embedded NUL bytes. Reject truncated characters,
// overlong sequences, surrogates and code points above U+10FFFF.
pub fun valid_utf8(text: &string) -> bool {
    at := 0
    for at < text.len {
        first := text[at]
        if first < 0x80 {
            at = text.len - at >= 16 ? k_strings_ascii_end(text, at) : at + 1
            continue
        }
        count := first >= 0xc2 && first <= 0xdf ? 2 : (first >= 0xe0 && first <= 0xef ? 3 : (first >= 0xf0 && first <= 0xf4 ? 4 : 0))
        if count == 0 || text.len - at < count {
            return false
        }
        second := text[at + 1]
        if (first == 0xe0 && second < 0xa0) || (first == 0xed && second >= 0xa0) || (first == 0xf0 && second < 0x90) || (first == 0xf4 && second >= 0x90) {
            return false
        }
        for i in 1..count {
            byte := text[at + i]
            if byte < 0x80 || byte > 0xbf {
                return false
            }
        }
        at += count
    }
    return true
}

@safe extern fun k_strings_ascii_end(text: &string, at: int) -> int

// Searching

// Byte index of the first occurrence of sub in s, or none.
pub fun index(s: &string, sub: &string) -> int? {
    found := k_str_find(s, 0, sub)
    if found >= 0 {
        return found
    }
    return none
}

// Byte index of the last occurrence of sub in s.
pub fun last_index(s: &string, sub: &string) -> int? {
    found := k_str_rfind(s, sub)
    if found >= 0 {
        return found
    }
    return none
}

pub fun contains(s: &string, sub: &string) -> bool {
    if i := index(s, sub) {
        return true
    }
    return false
}

pub fun starts(s: &string, prefix: &string) -> bool {
    return s.len >= prefix.len && s[0..prefix.len] == prefix
}

pub fun ends(s: &string, suffix: &string) -> bool {
    return s.len >= suffix.len && s[s.len - suffix.len..s.len] == suffix
}

// Count nonoverlapping occurrences of sub in s.
pub fun count(s: &string, sub: &string) -> int {
    if sub.len == 0 {
        return 0
    }
    n := 0
    i := 0
    for {
        at := k_str_find(s, i, sub)
        if at < 0 {
            return n
        }
        n += 1
        i = at + sub.len
    }
}

// Splitting and trimming

pub fun is_space(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

// Remove surrounding whitespace, including tabs and line breaks.
pub fun trim(s: &string) -> &string {
    return trim_right(trim_left(s))
}

pub fun trim_left(s: &string) -> &string {
    a := 0
    for a < s.len && is_space(s[a]) {
        a += 1
    }
    return s[a..s.len]
}

pub fun trim_right(s: &string) -> &string {
    b := s.len
    for b > 0 && is_space(s[b - 1]) {
        b -= 1
    }
    return s[0..b]
}

// Remove a matching prefix.
pub fun trim_prefix(s: &string, prefix: &string) -> &string {
    if starts(s, prefix) {
        return s[prefix.len..s.len]
    }
    return s
}

pub fun trim_suffix(s: &string, suffix: &string) -> &string {
    if ends(s, suffix) {
        return s[0..s.len - suffix.len]
    }
    return s
}

// Split at each separator. split("a,b,,c", ",") produces "a", "b", "" and "c".
pub fun split(s: &string, sep: &string) -> list[string] {
    parts: list[string]
    for part in &each_split(s, sep) {
        parts.push(part.clone())
    }
    return parts
}

// Split on runs of whitespace and skip empty fields.
pub fun fields(s: &string) -> list[string] {
    words: list[string]
    for word in &each_field(s) {
        words.push(word.clone())
    }
    return words
}

// Return lines without trailing "\n" or "\r".
pub fun lines(s: &string) -> list[string] {
    out: list[string]
    for row in &each_line(s) {
        out.push(row.clone())
    }
    return out
}

// Iterating without a list
// for line in strings.each_line(&s) borrows one line at a time. The compiler prevents
// changes to s during iteration. The loop manages its own Lines cursor. To resume,
// use it := strings.empty_lines() and strings.each_line(&s, *it). This also applies to each_field and
// each_split.

// Borrow each line without trailing "\n" or "\r", as in lines.
pub struct Lines {
    at: int
}

// Create a cursor for explicit line iteration.
pub fun empty_lines() -> Lines {
    return Lines{}
}

pub fun each_line(s: &string, it: *Lines) -> &string? {
    if it.at >= s.len {
        return none
    }
    a := it.at
    nl := k_str_find_byte(s, a, 10)
    end := nl < 0 ? s.len : nl
    it.at = nl < 0 ? s.len : nl + 1
    if end > a && s[end - 1] == '\r' {
        end -= 1
    }
    return s[a..end]
}

// Borrow each field between spaces, tabs and line breaks, as in fields.
pub struct Fields {
    at: int
}

// Create a cursor for explicit field iteration.
pub fun empty_fields() -> Fields {
    return Fields{}
}

pub fun each_field(s: &string, it: *Fields) -> &string? {
    i := it.at
    for i < s.len && is_space(s[i]) {
        i += 1
    }
    if i >= s.len {
        it.at = i
        return none
    }
    a := i
    for i < s.len && !is_space(s[i]) {
        i += 1
    }
    it.at = i
    return s[a..i]
}

// Borrow each piece between separators, as in split.
pub struct Splits {
    at: int
    done: bool
}

// Create a cursor for explicit iteration over split pieces.
pub fun empty_splits() -> Splits {
    return Splits{}
}

pub fun each_split(s: &string, sep: &string, it: *Splits) -> &string? {
    if it.done {
        return none
    }
    a := it.at
    if sep.len > 0 {
        i := k_str_find(s, a, sep)
        if i >= 0 {
            it.at = i + sep.len
            return s[a..i]
        }
    }
    it.done = true
    return s[a..s.len]
}

@safe extern fun k_str_find_byte(s: &string, from: int, b: int) -> int

@safe extern fun k_str_find(s: &string, from: int, sub: &string) -> int

@safe extern fun k_str_rfind(s: &string, sub: &string) -> int

// Building strings

// Join the pieces with sep. Joining "a" and "b" with ", " yields "a, b".
pub fun join(parts: &list[string], sep: &string) -> string {
    out: string
    for i, p in &parts {
        if i > 0 {
            out.push(sep)
        }
        out.push(p)
    }
    return out
}

// Replace each occurrence of old with the replacement string.
pub fun replace(s: &string, old: &string, with: &string) -> string {
    out: string
    if old.len == 0 {
        out.push(s)
        return out
    }
    start := 0
    for {
        at := k_str_find(s, start, old)
        if at < 0 {
            break
        }
        out.push(s[start..at])
        out.push(with)
        start = at + old.len
    }
    out.push(s[start..s.len])
    return out
}

pub fun repeat(s: &string, n: int) -> string {
    out: string
    for i in 0..n {
        out.push(s)
    }
    return out
}

// Convert to uppercase. Both case conversions handle ASCII and Latin pairs in U+00C0..U+017E
// and Cyrillic pairs in U+0400..U+052F with equal UTF-8 lengths. They use no locale,
// multi-character substitutions or normalization. For example, ß and İ stay unchanged.
pub fun to_upper(s: &string) -> string {
    return k_strings_case(s, true)
}

// Convert to lowercase using the same pairs as to_upper.
pub fun to_lower(s: &string) -> string {
    return k_strings_case(s, false)
}

@safe extern fun k_strings_case(s: &string, upper: bool) -> string

// Compare the same pairs without allocating a string. Preserve the original range boundaries.
pub fun lower_rune(c: rune) -> rune = rune(k_case_pair(u32(c), false))

pub fun upper_rune(c: rune) -> rune = rune(k_case_pair(u32(c), true))

@safe extern fun k_case_pair(c: u32, upper: bool) -> u32

// Parsing numbers

enum IntParseError {
    Empty
    Invalid
    Overflow
}

@safe extern fun k_strings_digits(s: &string) -> int

fun scan_int(s: &string) -> int or IntParseError {
    if s.len == 0 {
        return fail IntParseError.Empty
    }
    i := 0
    neg := false
    if s[0] == '-' || s[0] == '+' {
        neg = s[0] == '-'
        i = 1
    }
    if i == s.len {
        return fail IntParseError.Invalid
    }
    // Accumulate negatively: the magnitude of MIN does not fit a positive int.
    last_digit := neg ? 8 : 7
    n := 0
    for i < s.len {
        b := s[i]
        if b < '0' || b > '9' {
            return fail IntParseError.Invalid
        }
        d := int(b - '0')
        if n < -922337203685477580 || (n == -922337203685477580 && d > last_digit) {
            return fail IntParseError.Overflow
        }
        n = n * 10 - d
        i += 1
    }
    if neg {
        return ok n
    }
    return ok -n
}

fun int_parse_message(s: &string, error_kind: IntParseError) -> string {
    if error_kind == IntParseError.Empty {
        return "пустая строка — не число"
    }
    if error_kind == IntParseError.Overflow {
        return "«{s}» — слишком большое число"
    }
    return "«{s}» — не число"
}

// Parse "42", "-7" or "+3". Use trim first to allow surrounding whitespace.
pub fun parse_int(s: &string) -> int or string {
    // A plain field of up to 18 digits always fits. Preserve the full parser
    // and its exact diagnostics for signs, long inputs and malformed bytes.
    short := k_strings_digits(s)
    if short >= 0 {
        return ok short
    }
    switch value in scan_int(s) {
    case ok:
        return ok value
    case fail:
        return fail int_parse_message(s, value)
    }
}

// Russian alphabetical order with ё after е. Ignore case for the Russian
// alphabet and the Latin pairs handled by to_lower. Other characters keep
// their code-point order. Ordinary operators compare bytes.
pub fun compare_ru(a, b: &string) -> int {
    return k_strings_compare_ru(a, b)
}

@safe extern fun k_strings_compare_ru(a, b: &string) -> int

// Parse floating-point input such as "3.14", "-2" or "1e-3".
pub fun parse_float(s: &string) -> f64 or string {
    x := 0.0
    result := k_strings_parse_float(s, *x)
    if result == 2 {
        return fail "«{s}» — слишком большое число для f64"
    }
    if result == 0 {
        return fail "«{s}» — не число"
    }
    return ok x
}

@safe extern fun k_strings_parse_float(s: &string, out: *f64) -> int
