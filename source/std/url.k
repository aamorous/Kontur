// Percent encoding operates on bytes, including UTF-8 bytes. It does not
// normalise a path, resolve traversal, or decide which schemes are allowed.
package url

const HEX = "0123456789ABCDEF"

fun unreserved(value: u8) -> bool {
    return (value >= 'a' && value <= 'z') || (value >= 'A' && value <= 'Z') ||
    (value >= '0' && value <= '9') || value == '-' || value == '_' || value == '.' || value == '~'
}

fun encode(text: &string, path: bool) -> string {
    out: string
    out.reserve(text.len)
    for i in 0..text.len {
        byte := text[i]
        if unreserved(byte) || (path && byte == '/') {
            out.push(byte)
        } else {
            out.push('%')
            out.push(HEX[int(byte) >> 4])
            out.push(HEX[int(byte) & 15])
        }
    }
    return out
}

pub fun encode_component(text: &string) -> string {
    return encode(text, false)
}

// Keep / as a path separator. Existing percent escapes are encoded again;
// callers supply the original, unescaped path.
pub fun encode_path(text: &string) -> string {
    return encode(text, true)
}

fun nibble(value: u8) -> int {
    if value >= '0' && value <= '9' {
        return int(value - '0')
    }
    if value >= 'a' && value <= 'f' {
        return int(value - 'a') + 10
    }
    if value >= 'A' && value <= 'F' {
        return int(value - 'A') + 10
    }
    return -1
}

// Decode once and reject incomplete or non-hex escapes. A plus is literal
// unless application/x-www-form-urlencoded behaviour is requested explicitly.
// The result may contain any byte, including NUL; path policy belongs to callers.
pub fun decode_percent(text: &string, plus_as_space: bool = false) -> string or string {
    out: string
    out.reserve(text.len)
    i := 0
    for i < text.len {
        byte := text[i]
        if byte == '%' {
            if text.len - i < 3 {
                return fail "url: incomplete percent escape"
            }
            hi, lo := nibble(text[i + 1]), nibble(text[i + 2])
            if hi < 0 || lo < 0 {
                return fail "url: invalid percent escape"
            }
            out.push(u8(hi * 16 + lo))
            i += 3
        } else {
            out.push(plus_as_space && byte == '+' ? u8(32) : byte)
            i += 1
        }
    }
    return ok out
}

// A URI reference, preserving encoded bytes and delimiter presence. Host omits
// IPv6 brackets. Empty query, fragment, port and userinfo differ from absence.
// This is syntax parsing, not an HTTP allowlist, DNS lookup, path normalizer or
// browser/WHATWG parser. International text remains bytes; IDNA is not inferred.
pub struct Url {
    pub scheme: string
    pub has_authority: bool
    pub userinfo: string
    pub has_userinfo: bool
    pub host: string
    pub ipv6: bool
    pub port: string
    pub has_port: bool
    pub path: string
    pub query: string
    pub has_query: bool
    pub fragment: string
    pub has_fragment: bool
}

fun alpha(byte: u8) -> bool {
    return (byte >= 'a' && byte <= 'z') || (byte >= 'A' && byte <= 'Z')
}

fun sub_delimiter(byte: u8) -> bool {
    return byte == '!' || byte == '$' || byte == '&' || byte == '\'' || byte == '(' || byte == ')' ||
    byte == '*' || byte == '+' || byte == ',' || byte == ';' || byte == '='
}

fun component_byte(byte: u8) -> bool {
    return unreserved(byte) || sub_delimiter(byte) || byte == '%' || byte >= 128
}

fun check_text(text: &string) -> void or string {
    at := 0
    for at < text.len {
        byte := text[at]
        if byte <= 32 || byte == 127 || byte == '\\' {
            return fail "url: whitespace, control byte or backslash at byte {at}"
        }
        if byte == '%' {
            if text.len - at < 3 {
                return fail "url: incomplete percent escape"
            }
            if nibble(text[at + 1]) < 0 || nibble(text[at + 2]) < 0 {
                return fail "url: invalid percent escape"
            }
            at += 3
        } else {
            at += 1
        }
    }
    return ok
}

fun ipv4_tail(text: &string) -> bool {
    at := 0
    for part in 0..4 {
        start := at
        value := 0
        for at < text.len && text[at] >= '0' && text[at] <= '9' {
            if at - start >= 3 {
                return false
            }
            value = value * 10 + int(text[at] - '0')
            at += 1
        }
        if at == start || value > 255 || (at - start > 1 && text[start] == '0') {
            return false
        }
        if part < 3 {
            if at >= text.len || text[at] != '.' {
                return false
            }
            at += 1
        }
    }
    return at == text.len
}

fun valid_ipv6(text: &string) -> bool {
    if text.len < 2 || text.len > 45 {
        return false
    }
    at := 0
    groups := 0
    compressed := false
    if text[0] == ':' {
        if text[1] != ':' {
            return false
        }
        compressed = true
        at = 2
    }
    for at < text.len {
        start := at
        for at < text.len && text[at] != ':' {
            at += 1
        }
        length := at - start
        if length == 0 {
            return false
        }
        dotted := false
        for i in start..at {
            if text[i] == '.' {
                dotted = true
            }
        }
        if dotted {
            if at != text.len {
                return false
            }
            unsafe {
                if !ipv4_tail(text[start..at]) {
                    return false
                }
            }
            groups += 2
        } else {
            if length > 4 {
                return false
            }
            for i in start..at {
                if nibble(text[i]) < 0 {
                    return false
                }
            }
            groups += 1
        }
        if groups > 8 {
            return false
        }
        if at < text.len {
            at += 1
            if at < text.len && text[at] == ':' {
                if compressed {
                    return false
                }
                compressed = true
                at += 1
            } else if at == text.len {
                return false
            }
        }
    }
    return compressed ? groups < 8 : groups == 8
}

fun parse_authority(text: &string, out: *Url) -> void or string {
    start := 0
    for i in 0..text.len {
        if text[i] == '@' {
            if out.has_userinfo {
                return fail "url: multiple userinfo delimiters"
            }
            unsafe {
                out.userinfo = (string(text[0..i])).clone()
            }
            out.has_userinfo = true
            start = i + 1
        }
    }
    for i in 0..out.userinfo.len {
        byte := out.userinfo[i]
        if !component_byte(byte) && byte != ':' {
            return fail "url: invalid userinfo"
        }
    }
    host_end := text.len
    if start < text.len && text[start] == '[' {
        end := start + 1
        for end < text.len && text[end] != ']' {
            end += 1
        }
        if end == text.len {
            return fail "url: unterminated IPv6 address"
        }
        unsafe {
            out.host = (string(text[start + 1..end])).clone()
        }
        if !valid_ipv6(out.host) {
            return fail "url: invalid IPv6 address (zone identifiers and IPvFuture are unsupported)"
        }
        out.ipv6 = true
        if end + 1 < text.len {
            if text[end + 1] != ':' {
                return fail "url: bytes after IPv6 address"
            }
            out.has_port = true
            host_end = end + 1
        }
    } else {
        for i in start..text.len {
            if text[i] == ':' {
                if out.has_port {
                    return fail "url: IPv6 address requires brackets"
                }
                out.has_port = true
                host_end = i
            }
        }
        unsafe {
            out.host = (string(text[start..host_end])).clone()
        }
        for i in 0..out.host.len {
            if !component_byte(out.host[i]) {
                return fail "url: invalid host"
            }
        }
    }
    if out.has_port {
        unsafe {
            out.port = (string(text[host_end + 1..text.len])).clone()
        }
        // RFC3986 permits the empty port. Nonempty ports are decimal 0..65535.
        number := 0
        for i in 0..out.port.len {
            byte := out.port[i]
            if byte < '0' || byte > '9' {
                return fail "url: port must be decimal"
            }
            digit := int(byte - '0')
            if number > (65535 - digit) / 10 {
                return fail "url: port outside 0..65535"
            }
            number = number * 10 + digit
        }
    }
    return ok
}

// Parse absolute URLs and relative references. Percent escapes are validated
// without decoding. Raw spaces, controls and backslashes are rejected; no
// scheme-specific host requirement or encoded-path security policy is applied.
pub fun parse(text: &string, max_input: int = 1048576) -> Url or string {
    if max_input <= 0 {
        return fail "url: input limit must be positive"
    }
    if text.len > max_input {
        return fail "url: input limit exceeded"
    }
    check_text(text)?
    out: Url
    at := 0
    end := 0
    for end < text.len && text[end] != ':' && text[end] != '/' && text[end] != '?' && text[end] != '#' {
        end += 1
    }
    if end < text.len && text[end] == ':' {
        if end == 0 || !alpha(text[0]) {
            return fail "url: invalid scheme"
        }
        for i in 1..end {
            byte := text[i]
            if !alpha(byte) && !(byte >= '0' && byte <= '9') && byte != '+' && byte != '-' && byte != '.' {
                return fail "url: invalid scheme"
            }
        }
        unsafe {
            out.scheme = (string(text[0..end])).clone()
        }
        at = end + 1
    }
    if text.len - at >= 2 && text[at] == '/' && text[at + 1] == '/' {
        out.has_authority = true
        at += 2
        end = at
        for end < text.len && text[end] != '/' && text[end] != '?' && text[end] != '#' {
            end += 1
        }
        unsafe {
            parse_authority(text[at..end], *out)?
        }
        at = end
    }
    end = at
    for end < text.len && text[end] != '?' && text[end] != '#' {
        end += 1
    }
    unsafe {
        out.path = (string(text[at..end])).clone()
    }
    for i in 0..out.path.len {
        byte := out.path[i]
        if !component_byte(byte) && byte != ':' && byte != '@' && byte != '/' {
            return fail "url: invalid path"
        }
    }
    at = end
    if at < text.len && text[at] == '?' {
        out.has_query = true
        at += 1
        end = at
        for end < text.len && text[end] != '#' {
            end += 1
        }
        unsafe {
            out.query = (string(text[at..end])).clone()
        }
        at = end
    }
    if at < text.len && text[at] == '#' {
        out.has_fragment = true
        unsafe {
            out.fragment = (string(text[at + 1..text.len])).clone()
        }
    }
    for component in &list[string] {
        out.query.clone(), out.fragment.clone()
    } {
        for i in 0..component.len {
            byte := component[i]
            if !component_byte(byte) && byte != ':' && byte != '@' && byte != '/' && byte != '?' {
                return fail "url: invalid query or fragment"
            }
        }
    }
    return ok out
}

fun append_bounded(out: *string, text: &string, limit: int) -> void or string {
    if text.len > limit - out.len {
        return fail "url: output limit exceeded"
    }
    out.push(text)
    return ok
}

pub fun compose(value: &Url, max_output: int = 1048576) -> string or string {
    if max_output <= 0 {
        return fail "url: output limit must be positive"
    }
    out: string
    if value.scheme.len > 0 {
        append_bounded(*out, value.scheme, max_output)?
        append_bounded(*out, ":", max_output)?
    }
    if value.has_authority {
        append_bounded(*out, "//", max_output)?
        if value.has_userinfo {
            append_bounded(*out, value.userinfo, max_output)?
            append_bounded(*out, "@", max_output)?
        }
        if value.ipv6 {
            append_bounded(*out, "[", max_output)?
        }
        append_bounded(*out, value.host, max_output)?
        if value.ipv6 {
            append_bounded(*out, "]", max_output)?
        }
        if value.has_port {
            append_bounded(*out, ":", max_output)?
            append_bounded(*out, value.port, max_output)?
        }
    }
    append_bounded(*out, value.path, max_output)?
    if value.has_query {
        append_bounded(*out, "?", max_output)?
        append_bounded(*out, value.query, max_output)?
    }
    if value.has_fragment {
        append_bounded(*out, "#", max_output)?
        append_bounded(*out, value.fragment, max_output)?
    }
    // Reparsing also prevents a component from injecting a delimiter and
    // silently changing the intended structure (for example path "//host").
    parsed := parse(&out, max_input: max_output)?
    if parsed.scheme != value.scheme || parsed.has_authority != value.has_authority ||
    parsed.userinfo != value.userinfo || parsed.has_userinfo != value.has_userinfo ||
    parsed.host != value.host || parsed.ipv6 != value.ipv6 || parsed.port != value.port || parsed.has_port != value.has_port ||
    parsed.path != value.path || parsed.query != value.query || parsed.has_query != value.has_query ||
    parsed.fragment != value.fragment || parsed.has_fragment != value.has_fragment {
        return fail "url: inconsistent components or unescaped delimiter"
    }
    return ok out
}

pub struct Pair {
    pub key: string
    pub value: string
    pub has_equals: bool
}

// Ordered pairs preserve repetitions, empty keys, empty segments and whether
// '=' was present. Empty input is []. Only '&' separates; ';' remains data.
// Decoded data may include arbitrary bytes/NUL. '+' is literal unless form:true.
pub fun query_parse(text: &string, form: bool = false, max_input: int = 1048576,
    max_pairs: int = 10000, max_component: int = 262144) -> list[Pair] or string {
    if max_input <= 0 || max_pairs <= 0 || max_component <= 0 {
        return fail "url: query limits must be positive"
    }
    if text.len > max_input {
        return fail "url: query input limit exceeded"
    }
    out: list[Pair]
    if text.len == 0 {
        return ok out
    }
    start := 0
    for start <= text.len {
        if out.len >= max_pairs {
            return fail "url: query pair limit exceeded"
        }
        end := start
        for end < text.len && text[end] != '&' {
            end += 1
        }
        equals := start
        for equals < end && text[equals] != '=' {
            equals += 1
        }
        pair: Pair = {has_equals: equals < end}
        unsafe {
            pair.key = decode_percent(text[start..equals], plus_as_space: form)?
        }
        if equals < end {
            unsafe {
                pair.value = decode_percent(text[equals + 1..end], plus_as_space: form)?
            }
        }
        if pair.key.len > max_component || pair.value.len > max_component {
            return fail "url: query component limit exceeded"
        }
        out.push(pair)
        if end == text.len {
            break
        }
        start = end + 1
    }
    return ok out
}

fun query_component(out: *string, text: &string, form: bool, limit: int) -> void or string {
    for i in 0..text.len {
        byte := text[i]
        if unreserved(byte) || (form && byte == ' ') {
            if out.len >= limit {
                return fail "url: output limit exceeded"
            }
            out.push(form && byte == ' ' ? u8('+') : byte)
        } else {
            if limit - out.len < 3 {
                return fail "url: output limit exceeded"
            }
            out.push('%')
            out.push(HEX[int(byte) >> 4])
            out.push(HEX[int(byte) & 15])
        }
    }
    return ok
}

pub fun query_encode(pairs: &list[Pair], form: bool = false, max_output: int = 1048576) -> string or string {
    if max_output <= 0 {
        return fail "url: output limit must be positive"
    }
    out: string
    for i, pair in &pairs {
        if !pair.has_equals && pair.value.len != 0 {
            return fail "url: query value without equals"
        }
        if i > 0 {
            append_bounded(*out, "&", max_output)?
        }
        query_component(*out, pair.key, form, max_output)?
        if pair.has_equals {
            append_bounded(*out, "=", max_output)?
            query_component(*out, pair.value, form, max_output)?
        }
    }
    return ok out
}
