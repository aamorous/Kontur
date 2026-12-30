// std:strings — искать, резать, склеивать, менять регистр, читать числа.
// Что смотрит в строку (trim, index) — даёт string (вид на неё же, без копии);
// что делает новую (split, replace, to_upper) — string.
//   for w in strings.fields(line) { ... }
//   n := strings.parse_int(strings.trim(text))?
// for x in strings.lines(s) (fields, split) списка не делает: куски смотрят прямо в s — если
// цикл s не трогает (трогает — список, как у xs := strings.lines(s)).
package strings

// Корректная последовательность Unicode UTF-8. Нулевой байт допустим;
// обрезанные символы, overlong, суррогаты и значения выше U+10FFFF — нет.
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

// --- искать ---

// Где sub в s впервые: индекс байта, none — нет.
pub fun index(s: &string, sub: &string) -> int? {
    found := k_str_find(s, 0, sub)
    if found >= 0 {
        return found
    }
    return none
}

// Где sub в s в последний раз.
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

// Сколько раз sub в s (не перекрываясь).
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

// --- резать ---

pub fun is_space(b: u8) -> bool {
    return b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

// Без пробелов (и табуляций, концов строк) по краям.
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

// Без prefix в начале (если он там есть).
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

// Части между sep: split("a,b,,c", ",") — "a", "b", "", "c".
pub fun split(s: &string, sep: &string) -> list[string] {
    parts: list[string]
    for part in &each_split(s, sep) {
        parts.push(part.clone())
    }
    return parts
}

// Слова: части между пробелами (сколько бы их ни было), пустых нет.
pub fun fields(s: &string) -> list[string] {
    words: list[string]
    for word in &each_field(s) {
        words.push(word.clone())
    }
    return words
}

// Строки текста (без "\n" и "\r" в конце каждой).
pub fun lines(s: &string) -> list[string] {
    out: list[string]
    for row in &each_line(s) {
        out.push(row.clone())
    }
    return out
}

// --- по кусочку, без списка ---
// for l in strings.each_line(s) — строки текста по одной, прямо в s, без списка и копий (пока идёт
// цикл, s не меняют — скажет компилятор). Где остановились — в Lines: for заводит его сам; свой
// (it := strings.empty_lines(), strings.each_line(&s, *it)) — чтобы продолжить с того же места. То же each_field,
// each_split.

// Строки s по одной (без "\n" и "\r" в конце), как lines — но без списка.
pub struct Lines {
    at: int
}

// Начальное состояние для явного продолжения обхода строк.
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

// Слова s по одному (между пробелами, табуляциями, переводами строк), как fields — но без списка.
pub struct Fields {
    at: int
}

// Начальное состояние для явного продолжения обхода слов.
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

// Части s между sep по одной, как split — но без списка.
pub struct Splits {
    at: int
    done: bool
}

// Начальное состояние для явного продолжения обхода частей.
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

// --- новые строки ---

// Части через sep: join(["a", "b"], ", ") — "a, b".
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

// Каждое old — на with.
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

// Верхний регистр. Обе функции меняют ASCII, пары латиницы U+00C0..U+017E
// и кириллицы U+0400..U+052F с одинаковой длиной UTF-8. Без локали,
// замены нескольких букв и нормализации. Например, ß и İ остаются как есть.
pub fun to_upper(s: &string) -> string {
    return k_strings_case(s, true)
}

// Нижний регистр для тех же пар, что и to_upper.
pub fun to_lower(s: &string) -> string {
    return k_strings_case(s, false)
}

@safe extern fun k_strings_case(s: &string, upper: bool) -> string

// Те же пары символов без выделения строки. Границы диапазонов остаются исходными.
pub fun lower_rune(c: rune) -> rune = rune(k_case_pair(u32(c), false))

pub fun upper_rune(c: rune) -> rune = rune(k_case_pair(u32(c), true))

@safe extern fun k_case_pair(c: u32, upper: bool) -> u32

// --- числа из текста ---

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

// Целое: "42", "-7", "+3". Пробелы по краям — ошибка (уберите trim).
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

// Русский алфавит: ё после е, без учёта регистра. Обычные операторы — по байтам.
pub fun compare_ru(a, b: &string) -> int {
    return k_strings_compare_ru(a, b)
}

@safe extern fun k_strings_compare_ru(a, b: &string) -> int

// Дробное: "3.14", "-2", "1e-3".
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
