// Proleptic Gregorian calendar, years 0001..9999, fixed UTC offsets.
// No locale, leap-second table, IANA zone database or daylight-saving guesses.
package datetime

pub struct DateTime {
    pub year: int
    pub month: int
    pub day: int
    pub hour: int
    pub minute: int
    pub second: int
    pub nanosecond: int
    pub offset_minutes: int
    pub has_offset: bool
    pub offset_unknown: bool // RFC3339 -00:00: UTC time is known, local offset is unknown.
}

pub fun leap_year(year: int) -> bool {
    return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
}

pub fun days_in_month(year: int, month: int) -> int {
    if month < 1 || month > 12 {
        return 0
    }
    if month == 2 {
        return leap_year(year) ? 29 : 28
    }
    if month == 4 || month == 6 || month == 9 || month == 11 {
        return 30
    }
    return 31
}

pub fun validate(value: &DateTime) -> void or string {
    if value.year < 1 || value.year > 9999 {
        return fail "datetime: year outside 0001..9999"
    }
    if value.month < 1 || value.month > 12 || value.day < 1 || value.day > days_in_month(value.year, value.month) {
        return fail "datetime: invalid calendar date"
    }
    if value.hour < 0 || value.hour > 23 || value.minute < 0 || value.minute > 59 || value.second < 0 || value.second > 59 {
        return fail "datetime: invalid time (24:00 and leap seconds are unsupported)"
    }
    if value.nanosecond < 0 || value.nanosecond >= 1000000000 {
        return fail "datetime: nanosecond outside 0..999999999"
    }
    if value.offset_minutes < -1439 || value.offset_minutes > 1439 {
        return fail "datetime: invalid UTC offset"
    }
    if !value.has_offset && (value.offset_minutes != 0 || value.offset_unknown) {
        return fail "datetime: offset without has_offset"
    }
    if value.offset_unknown && value.offset_minutes != 0 {
        return fail "datetime: unknown offset must be -00:00"
    }
    return ok
}

fun digits(text: &string, at: int, count: int) -> int or string {
    if at < 0 || at > text.len || count > text.len - at {
        return fail "datetime: truncated number at byte {at}"
    }
    out := 0
    for i in 0..count {
        byte := text[at + i]
        if byte < '0' || byte > '9' {
            return fail "datetime: expected decimal digit at byte {at + i}"
        }
        out = out * 10 + int(byte - '0')
    }
    return ok out
}

fun parse(text: &string, rfc: bool) -> DateTime or string {
    // Bound both runtime and fraction accumulation before inspecting any fields.
    if text.len < 10 || text.len > 35 {
        return fail "datetime: invalid timestamp length"
    }
    if text[4] != '-' || text[7] != '-' {
        return fail "datetime: expected YYYY-MM-DD"
    }
    out: DateTime = {year: digits(text, 0, 4)?, month: digits(text, 5, 2)?, day: digits(text, 8, 2)?}
    if text.len == 10 && !rfc {
        validate(out)?
        return ok out
    }
    if text.len < 16 {
        return fail "datetime: truncated time"
    }
    if text[10] != 'T' && text[10] != 't' && (rfc || text[10] != ' ') {
        return fail "datetime: expected date/time separator"
    }
    if text[13] != ':' {
        return fail "datetime: expected HH:MM"
    }
    out.hour = digits(text, 11, 2)?
    out.minute = digits(text, 14, 2)?
    at := 16
    seconds := false
    if at < text.len && text[at] == ':' {
        out.second = digits(text, at + 1, 2)?
        at += 3
        seconds = true
    }
    if rfc && !seconds {
        return fail "datetime: RFC3339 requires seconds"
    }
    if at < text.len && (text[at] == '.' || (!rfc && text[at] == ',')) {
        if !seconds {
            return fail "datetime: fraction requires seconds"
        }
        at += 1
        count := 0
        for at < text.len && text[at] >= '0' && text[at] <= '9' {
            if count >= 9 {
                return fail "datetime: more than nine fractional digits"
            }
            out.nanosecond = out.nanosecond * 10 + int(text[at] - '0')
            count += 1
            at += 1
        }
        if count == 0 {
            return fail "datetime: empty fractional seconds"
        }
        for count < 9 {
            out.nanosecond *= 10
            count += 1
        }
    }
    if at < text.len {
        sign := text[at]
        if sign == 'Z' || sign == 'z' {
            out.has_offset = true
            at += 1
        } else if sign == '+' || sign == '-' {
            at += 1
            hours := digits(text, at, 2)?
            at += 2
            minutes := 0
            if at < text.len && text[at] == ':' {
                minutes = digits(text, at + 1, 2)?
                at += 3
            } else if !rfc && text.len - at == 2 {
                minutes = digits(text, at, 2)?
                at += 2
            } else if rfc {
                return fail "datetime: RFC3339 offset requires HH:MM"
            }
            if hours > 23 || minutes > 59 {
                return fail "datetime: invalid UTC offset"
            }
            out.offset_minutes = (hours * 60 + minutes) * (sign == '-' ? -1 : 1)
            out.has_offset = true
            out.offset_unknown = sign == '-' && hours == 0 && minutes == 0
        } else {
            return fail "datetime: invalid UTC offset at byte {at}"
        }
    }
    if at != text.len {
        return fail "datetime: trailing bytes at byte {at}"
    }
    if rfc && !out.has_offset {
        return fail "datetime: RFC3339 requires an offset"
    }
    validate(out)?
    return ok out
}

// YYYY-MM-DD[Tt]HH:MM:SS[.1..9 digits]([Zz]|+HH:MM|-HH:MM).
// Leap seconds and fractions needing rounding are rejected, never truncated.
pub fun parse_rfc3339(text: &string) -> DateTime or string {
    return parse(text, true)
}

// Extended calendar dates, optionally T/t/space plus HH:MM[:SS[.fraction]],
// optionally Z/z or +/-HH, +/-HHMM, +/-HH:MM. Decimal comma is also accepted.
// Missing offsets remain missing; conversion to an instant then returns error.
// Week/ordinal/basic dates, reduced years, 24:00 and named zones are unsupported.
pub fun parse_iso8601(text: &string) -> DateTime or string {
    return parse(text, false)
}

fun append_digits(out: *string, value: int, width: int) {
    place := 1
    for i in 1..width {
        place *= 10
    }
    for place > 0 {
        out.push(u8(48 + (value / place) % 10))
        place /= 10
    }
}

pub fun format_date(value: &DateTime) -> string or string {
    validate(value)?
    out: string
    append_digits(*out, value.year, 4)
    out.push('-')
    append_digits(*out, value.month, 2)
    out.push('-')
    append_digits(*out, value.day, 2)
    return ok out
}

// Canonical ISO output uses T, seconds, a minimally long fractional part, and
// colon offsets. Date-only input formats as midnight without an offset.
pub fun format_iso8601(value: &DateTime) -> string or string {
    out := format_date(value)?
    out.push('T')
    append_digits(*out, value.hour, 2)
    out.push(':')
    append_digits(*out, value.minute, 2)
    out.push(':')
    append_digits(*out, value.second, 2)
    if value.nanosecond > 0 {
        out.push('.')
        width := 9
        fraction := value.nanosecond
        for fraction % 10 == 0 {
            fraction /= 10
            width -= 1
        }
        append_digits(*out, fraction, width)
    }
    if value.has_offset {
        if value.offset_unknown {
            out.push("-00:00")
        }
        else if value.offset_minutes == 0 {
            out.push('Z')
        }
        else {
            minutes := value.offset_minutes
            out.push(minutes < 0 ? u8('-') : u8('+'))
            if minutes < 0 {
                minutes = -minutes
            }
            append_digits(*out, minutes / 60, 2)
            out.push(':')
            append_digits(*out, minutes % 60, 2)
        }
    }
    return ok out
}

pub fun format_rfc3339(value: &DateTime) -> string or string {
    if !value.has_offset {
        return fail "datetime: RFC3339 requires an offset"
    }
    return format_iso8601(value)
}

fun days_before_year(year: int) -> int {
    y := year - 1
    return y * 365 + y / 4 - y / 100 + y / 400
}

// Whole Unix seconds, with nanosecond left in DateTime. Negative fractions use
// floor seconds: 1969-12-31T23:59:59.5Z has seconds -1 and nanosecond 500000000.
pub fun unix_seconds(value: &DateTime) -> int or string {
    validate(value)?
    if !value.has_offset {
        return fail "datetime: a UTC offset is required"
    }
    days := days_before_year(value.year) - 719162
    for month in 1..value.month {
        days += days_in_month(value.year, month)
    }
    days += value.day - 1
    return ok days * 86400 + value.hour * 3600 + value.minute * 60 + value.second - value.offset_minutes * 60
}

pub fun from_unix(seconds: int, nanosecond: int = 0, offset_minutes: int = 0) -> DateTime or string {
    if nanosecond < 0 || nanosecond >= 1000000000 {
        return fail "datetime: invalid nanosecond"
    }
    if offset_minutes < -1439 || offset_minutes > 1439 {
        return fail "datetime: invalid UTC offset"
    }
    // Guard before adding the offset, including MIN/MAX machine integers.
    if seconds < -62135683200 || seconds > 253402387199 {
        return fail "datetime: Unix time outside supported calendar"
    }
    local := seconds + offset_minutes * 60
    if local < -62135596800 || local > 253402300799 {
        return fail "datetime: Unix time outside supported calendar"
    }
    days := local / 86400
    remainder := local % 86400
    if remainder < 0 {
        days -= 1
        remainder += 86400
    }
    ordinal := days + 719162
    // Binary search avoids walking thousands of years for every conversion.
    low, high := 1, 10000
    for low + 1 < high {
        middle := low + (high - low) / 2
        if days_before_year(middle) <= ordinal {
            low = middle
        } else {
            high = middle
        }
    }
    ordinal -= days_before_year(low)
    month := 1
    for ordinal >= days_in_month(low, month) {
        ordinal -= days_in_month(low, month)
        month += 1
    }
    out: DateTime = {year: low, month: month, day: ordinal + 1,
        hour: remainder / 3600, minute: (remainder % 3600) / 60, second: remainder % 60,
        nanosecond: nanosecond, offset_minutes: offset_minutes, has_offset: true}
    return ok out
}
